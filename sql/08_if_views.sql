-- demo_if：擴充的輸入與輸出整理。之後的文章、小說、畫面只讀這些 view
CREATE VIEW demo_if.v_period AS
SELECT period_start, period_end, (period_end - period_start + 1) AS n_days FROM demo_src.company;

-- 每張報修單的到府時效：正確行事曆（藍鵲）與舊系統結果並列
CREATE VIEW demo_if.v_sla AS
SELECT t.ticket_id, t.region_id, t.customer_id, cu.kind AS customer_kind, coalesce(c.tier, 'H') AS tier, p.response_minutes AS target_minutes,
       t.created_at, v.arrive_at, fv.finish_at AS done_at, t.status,
       lanque_sla_minutes(t.created_at, v.arrive_at, w.work_start, w.work_end, w.lunch_start, w.lunch_end, demo_src.holidays(), '{}'::date[], w.tz) AS response_minutes,
       lanque_sla_breach_minutes(t.created_at, v.arrive_at, p.response_minutes, w.work_start, w.work_end, w.lunch_start, w.lunch_end, demo_src.holidays(), '{}'::date[], w.tz) AS breach_minutes,
       CASE WHEN fv.finish_at IS NOT NULL THEN lanque_sla_minutes(t.created_at, fv.finish_at, w.work_start, w.work_end, w.lunch_start, w.lunch_end, demo_src.holidays(), '{}'::date[], w.tz) END AS resolve_minutes,
       l.legacy_minutes, l.legacy_breach, p.penalty_per_breach
FROM demo_txn.ticket t
JOIN demo_txn.visit v ON v.ticket_id = t.ticket_id AND v.seq = 1
LEFT JOIN demo_txn.visit fv ON fv.ticket_id = t.ticket_id AND fv.outcome = '完工'
JOIN demo_src.customer cu ON cu.customer_id = t.customer_id
LEFT JOIN demo_src.contract c ON c.customer_id = t.customer_id
JOIN demo_src.sla_policy p ON p.tier = coalesce(c.tier, 'H')
JOIN demo_txn.legacy_sla_result l ON l.ticket_id = t.ticket_id
CROSS JOIN demo_src.work_hours w;

-- 每日明細：各站、各指標、每天一個值（之後交給赤腹松鼠對齊）
CREATE VIEW demo_if.v_daily_detail AS
SELECT t.region_id, 'tickets' AS metric, demo_src.local_date(t.entered_at) AS day, 1::numeric AS val FROM demo_txn.ticket t
UNION ALL
SELECT t.region_id, 'visits_done', demo_src.local_date(v.finish_at), 1 FROM demo_txn.visit v JOIN demo_txn.ticket t ON t.ticket_id = v.ticket_id WHERE v.outcome = '完工'
UNION ALL
SELECT t.region_id, 'revenue_gross', demo_src.local_date(v.finish_at), l.amount FROM demo_txn.invoice_line l JOIN demo_txn.visit v ON v.visit_id = l.visit_id JOIN demo_txn.ticket t ON t.ticket_id = v.ticket_id
UNION ALL
SELECT s.region_id, 'h_breach', demo_src.local_date(s.created_at), 1 FROM demo_if.v_sla s WHERE s.tier = 'H' AND s.breach_minutes > 0;

-- 赤腹松鼠：92 格每日對齊陣列（缺日補 0），各站與全公司
CREATE VIEW demo_if.v_daily_arrays AS
SELECT d.region_id, d.metric, cfs_align_agg(d.day, d.val, p.period_start, p.period_end, 0::numeric) AS vals, p.period_start AS start_dt
FROM demo_if.v_daily_detail d CROSS JOIN demo_if.v_period p GROUP BY d.region_id, d.metric, p.period_start, p.period_end
UNION ALL
SELECT 'ALL', d.metric, cfs_align_agg(d.day, d.val, p.period_start, p.period_end, 0::numeric), p.period_start
FROM demo_if.v_daily_detail d CROSS JOIN demo_if.v_period p GROUP BY d.metric, p.period_start, p.period_end;

-- 每日帳單淨額（含合約月結與扣款），R11 用
CREATE VIEW demo_if.v_daily_invoice_array AS
SELECT cfs_align_agg(i.invoice_date, i.net_amount::numeric, p.period_start, p.period_end, 0::numeric) AS vals, p.period_start AS start_dt
FROM demo_txn.invoice i CROSS JOIN demo_if.v_period p GROUP BY p.period_start, p.period_end;

-- 營業日遮罩：營業日為 1，其他為 NULL（藍鵲產生營業日，赤腹松鼠對齊）
CREATE VIEW demo_if.v_bizday_mask AS
SELECT cfs_align_agg(d, 1, p.period_start, p.period_end) AS mask, p.period_start AS start_dt
FROM demo_if.v_period p CROSS JOIN LATERAL lanque_business_days_series(p.period_start, p.period_end, demo_src.holidays(), '{}'::date[]) d
GROUP BY p.period_start, p.period_end;

-- 各站日報的件數陣列，沒交日報的日子是 NULL
CREATE VIEW demo_if.v_report_arrays AS
SELECT r.region_id, cfs_align_agg(dr.report_date, dr.visits_done, p.period_start, p.period_end) AS vals, p.period_start AS start_dt
FROM demo_src.region r CROSS JOIN demo_if.v_period p
LEFT JOIN demo_txn.daily_report dr ON dr.region_id = r.region_id
GROUP BY r.region_id, p.period_start, p.period_end;

-- 營業日序列與每營業日的報修數（依輸入系統的日期）
CREATE VIEW demo_if.v_bizday_tickets AS
SELECT array_agg(b.d ORDER BY b.d) AS days,
       array_agg(coalesce(n.cnt, 0)::numeric ORDER BY b.d) AS tickets
FROM demo_if.v_period p
CROSS JOIN LATERAL lanque_business_days_series(p.period_start, p.period_end, demo_src.holidays(), '{}'::date[]) b(d)
LEFT JOIN (SELECT demo_src.local_date(entered_at) AS day, count(*) AS cnt FROM demo_txn.ticket GROUP BY 1) n ON n.day = b.d;

-- 技師每天的時段（藍鵲合併後的秒數與原始秒數）
CREATE VIEW demo_if.v_tech_day_ranges AS
SELECT v.technician_id, demo_src.local_date(v.arrive_at) AS day, count(*) AS n_visits,
       array_agg(v.slot ORDER BY v.arrive_at) AS slots,
       sum(extract(epoch FROM v.finish_at - v.arrive_at))::numeric AS raw_seconds,
       lanque_range_total_seconds(lanque_range_merge(array_agg(v.slot)))::numeric AS merged_seconds
FROM demo_txn.visit v GROUP BY 1, 2;

-- 技師工時比：完工到府的實際工時 ÷ 標準工時（判定等料的到府不算）
CREATE VIEW demo_if.v_visit_effort AS
SELECT v.visit_id, v.technician_id, e.name AS technician_name, e.region_id, t.service_code,
       extract(epoch FROM v.finish_at - v.arrive_at)::numeric / 60 AS minutes,
       round(extract(epoch FROM v.finish_at - v.arrive_at)::numeric / 60 / s.std_minutes, 4) AS effort_ratio,
       demo_src.local_date(v.arrive_at) AS day
FROM demo_txn.visit v JOIN demo_txn.ticket t ON t.ticket_id = v.ticket_id
JOIN demo_src.service_type s ON s.service_code = t.service_code JOIN demo_src.employee e ON e.employee_id = v.technician_id
WHERE v.outcome = '完工';

-- ===== 擴充輸出整理 =====
-- 石虎：各等級到府分鐘的摘要與 P90
CREATE VIEW demo_if.v_ext_sla_stats AS
SELECT tier, (shihu_summary(arr)).*, shihu_percentile(arr, 0.9) AS p90, shihu_max(arr) AS max_minutes
FROM (SELECT tier, array_agg(response_minutes::numeric ORDER BY ticket_id) AS arr FROM demo_if.v_sla GROUP BY tier) x;

-- 石虎：各站每日完工件數的摘要（赤腹松鼠陣列，只取營業日）
CREATE VIEW demo_if.v_ext_region_daily_stats AS
SELECT a.region_id, a.metric, shihu_sum(a.vals) AS total, shihu_mean(a.vals) AS mean_per_day, shihu_median(a.vals) AS median_per_day, shihu_max(a.vals) AS max_per_day
FROM demo_if.v_daily_arrays a WHERE a.metric IN ('visits_done','tickets','revenue_gross');

-- 台灣黑熊：營業日每日報修數的離群日（修正 z 分數）
CREATE VIEW demo_if.v_ext_ticket_outlier_day AS
SELECT b.days[o.idx] AS day, o.val AS tickets, round(o.mod_zscore::numeric, 2) AS mod_zscore, shihu_median(b.tickets) AS median_tickets
FROM demo_if.v_bizday_tickets b
CROSS JOIN LATERAL heixiong_outliers_mad(b.tickets, (SELECT num_value FROM demo_src.audit_param WHERE param_name = 'mad_threshold')::float8) o;

-- 台灣黑熊：新進技師甘睿哲與市區站另外兩位的工時比（Mann-Whitney 與 Welch）
CREATE VIEW demo_if.v_ext_newbie_effort AS
WITH a AS (SELECT array_agg(effort_ratio ORDER BY visit_id) FILTER (WHERE technician_id = 'T03') AS newbie,
                  array_agg(effort_ratio ORDER BY visit_id) FILTER (WHERE technician_id IN ('T01','T02')) AS others
           FROM demo_if.v_visit_effort)
SELECT m.n1, m.n2, shihu_median(a.newbie) AS newbie_median, shihu_median(a.others) AS others_median,
       round(m.u_stat::numeric, 1) AS u_stat, m.p_value AS mw_p_value, w.t_stat AS welch_t, w.p_value AS welch_p_value,
       m.p_value < (SELECT num_value FROM demo_src.audit_param WHERE param_name = 'newbie_alpha') AS significant
FROM a CROSS JOIN LATERAL heixiong_mann_whitney(a.newbie, a.others) m CROSS JOIN LATERAL heixiong_welch_t(a.newbie, a.others) w;

-- 台灣黑熊：營業日當天的報修數與散客平均到府分鐘（迴歸）
CREATE VIEW demo_if.v_ext_load_response AS
WITH d AS (
  SELECT b.d AS day, coalesce(n.cnt, 0)::numeric AS tickets, r.avg_min
  FROM demo_if.v_period p
  CROSS JOIN LATERAL lanque_business_days_series(p.period_start, p.period_end, demo_src.holidays(), '{}'::date[]) b(d)
  LEFT JOIN (SELECT demo_src.local_date(created_at) AS day, count(*) AS cnt FROM demo_txn.ticket WHERE status <> '未派工' GROUP BY 1) n ON n.day = b.d
  JOIN (SELECT demo_src.local_date(created_at) AS day, avg(response_minutes)::numeric AS avg_min FROM demo_if.v_sla WHERE tier = 'H' GROUP BY 1) r ON r.day = b.d)
SELECT o.n, round(o.slope::numeric, 2) AS slope, round(o.intercept::numeric, 1) AS intercept, round(o.r2::numeric, 3) AS r2,
       round(heixiong_spearman(array_agg(tickets ORDER BY day), array_agg(avg_min ORDER BY day))::numeric, 3) AS spearman
FROM d CROSS JOIN LATERAL (SELECT * FROM heixiong_ols((SELECT array_agg(avg_min ORDER BY day) FROM d), (SELECT array_agg(tickets ORDER BY day) FROM d))) o
GROUP BY o.n, o.slope, o.intercept, o.r2;

-- 赤腹松鼠：日報漏傳的日子（營業日遮罩有值、日報陣列為 null）
CREATE VIEW demo_if.v_ext_missing_report AS
SELECT r.region_id, to_date(substr(mk.key, 2), 'YYYYMMDD') AS day,
       shihu_null_count(r.vals) - shihu_null_count(m.mask) AS missing_in_region
FROM demo_if.v_report_arrays r CROSS JOIN demo_if.v_bizday_mask m
CROSS JOIN LATERAL jsonb_each(cfs_to_jsonb(m.mask, m.start_dt, 'ymd')) mk
JOIN LATERAL jsonb_each(cfs_to_jsonb(r.vals, r.start_dt, 'ymd')) rk ON rk.key = mk.key
WHERE mk.value <> 'null'::jsonb AND rk.value = 'null'::jsonb;

-- 赤腹松鼠：12 月第一週各站每日完工件數（切片），以及直轉橫暫存表 DDL
CREATE VIEW demo_if.v_ext_week49_slice AS
SELECT region_id, cfs_slice(vals, start_dt, '2026-11-30', '2026-12-04') AS visits_done_1130_1204,
       cfs_to_jsonb(cfs_slice(vals, start_dt, '2026-11-30', '2026-12-04'), '2026-11-30', 'md') AS as_jsonb
FROM demo_if.v_daily_arrays WHERE metric = 'visits_done';
CREATE VIEW demo_if.v_ext_pivot_ddl AS
SELECT cfs_pivot_ddl('tmp_visits_wk49', 'region_id', 'text', '2026-11-30', 5, 'md', 'numeric') AS ddl;

-- 共用指標（唯一接口，口徑同青嵐：營收＝總帳淨營收，明細帳營收另列；平均存貨＝（期初＋期末）÷ 2）
CREATE VIEW demo_if.v_doc_id AS
SELECT ticket_id AS doc_id FROM demo_txn.ticket UNION SELECT visit_id FROM demo_txn.visit
UNION SELECT invoice_id FROM demo_txn.invoice UNION SELECT receipt_id FROM demo_txn.receipt
UNION SELECT po_id FROM demo_txn.purchase_order UNION SELECT gr_id FROM demo_txn.goods_receipt
UNION SELECT ap_inv_id FROM demo_txn.supplier_invoice UNION SELECT payment_id FROM demo_txn.payment
UNION SELECT DISTINCT entry_id FROM demo_txn.journal_line UNION SELECT report_id FROM demo_txn.daily_report
UNION SELECT part_id FROM demo_src.part UNION SELECT payroll_id FROM demo_txn.payroll
UNION SELECT invoice_id FROM demo_src.opening_ar UNION SELECT ap_inv_id FROM demo_src.opening_ap;
