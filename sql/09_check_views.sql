-- demo_check：餘額、對帳、稽核結果、總覽
CREATE VIEW demo_check.v_stock_balance AS
SELECT m.part_id, p.name, sum(m.qty_signed) AS qty, sum(m.qty_signed * m.unit_cost) AS value
FROM demo_txn.stock_move m JOIN demo_src.part p ON p.part_id = m.part_id GROUP BY m.part_id, p.name;

CREATE VIEW demo_check.v_ar_balance AS
SELECT c.customer_id, c.kind,
       coalesce((SELECT sum(net_amount) FROM demo_txn.invoice i WHERE i.customer_id = c.customer_id), 0)
       + coalesce((SELECT sum(amount) FROM demo_src.opening_ar o WHERE o.customer_id = c.customer_id), 0) AS invoiced,
       coalesce((SELECT sum(amount) FROM demo_txn.receipt r WHERE r.customer_id = c.customer_id), 0) AS received
FROM demo_src.customer c;

CREATE VIEW demo_check.v_ap_balance AS
SELECT s.supplier_id, s.name,
       coalesce((SELECT sum(amount) FROM demo_txn.supplier_invoice i WHERE i.supplier_id = s.supplier_id), 0)
       + coalesce((SELECT sum(amount) FROM demo_src.opening_ap o WHERE o.supplier_id = s.supplier_id), 0) AS invoiced,
       coalesce((SELECT sum(amount) FROM demo_txn.payment p WHERE p.supplier_id = s.supplier_id), 0) AS paid
FROM demo_src.supplier s;

-- 借方為正
CREATE VIEW demo_check.v_gl_balance AS
SELECT a.acct_code, a.name,
       coalesce(o.balance, 0) + coalesce((SELECT sum(debit - credit) FROM demo_txn.journal_line j WHERE j.acct_code = a.acct_code), 0) AS balance
FROM demo_src.account a LEFT JOIN demo_src.opening_gl o ON o.acct_code = a.acct_code;

CREATE VIEW demo_if.v_period_metrics AS
SELECT (SELECT n_days FROM demo_if.v_period)::numeric AS period_days,
       (SELECT sum(qty * unit_cost) FROM demo_src.opening_stock)::numeric AS opening_inventory,
       (SELECT sum(value) FROM demo_check.v_stock_balance)::numeric AS ending_inventory,
       ((SELECT sum(qty * unit_cost) FROM demo_src.opening_stock) + (SELECT sum(value) FROM demo_check.v_stock_balance)) / 2.0 AS avg_inventory,
       (SELECT balance FROM demo_check.v_gl_balance WHERE acct_code = '5101') AS cogs,
       -(SELECT sum(balance) FROM demo_check.v_gl_balance WHERE acct_code IN ('4101','4111','4191')) AS revenue,
       (SELECT sum(net_amount) FROM demo_txn.invoice)::numeric AS revenue_subledger,
       (SELECT sum(invoiced - received) FROM demo_check.v_ar_balance) AS ar,
       (SELECT sum(invoiced - paid) FROM demo_check.v_ap_balance) AS ap,
       (SELECT balance FROM demo_check.v_gl_balance WHERE acct_code = '1101') AS ending_cash;

CREATE VIEW demo_check.v_reconcile AS
WITH r(check_id, check_name, left_value, right_value) AS (
  SELECT 'R1','庫存數量：期初＋收料－領用＝期末庫存',
         (SELECT sum(qty) FROM demo_src.opening_stock) + (SELECT sum(qty) FROM demo_txn.goods_receipt) - (SELECT sum(qty) FROM demo_txn.visit_part),
         (SELECT sum(qty) FROM demo_check.v_stock_balance)
  UNION ALL SELECT 'R2','零件領用：到府用料＝庫存異動領用',
         (SELECT sum(qty) FROM demo_txn.visit_part)::numeric, -(SELECT sum(qty_signed) FROM demo_txn.stock_move WHERE move_kind = '領用')::numeric
  UNION ALL SELECT 'R3a','應收：帳單－收款＝應收餘額',
         (SELECT sum(net_amount) FROM demo_txn.invoice) + (SELECT sum(amount) FROM demo_src.opening_ar) - (SELECT sum(amount) FROM demo_txn.receipt),
         (SELECT sum(invoiced - received) FROM demo_check.v_ar_balance)
  UNION ALL SELECT 'R3b','應收：應收餘額＝總帳 1131',
         (SELECT sum(invoiced - received) FROM demo_check.v_ar_balance), (SELECT balance FROM demo_check.v_gl_balance WHERE acct_code = '1131')
  UNION ALL SELECT 'R4','應付：應付餘額＝總帳 2101',
         (SELECT sum(invoiced - paid) FROM demo_check.v_ap_balance), -(SELECT balance FROM demo_check.v_gl_balance WHERE acct_code = '2101')
  UNION ALL SELECT 'R5','現金：期初＋現金異動＝總帳 1101',
         (SELECT balance FROM demo_src.opening_gl WHERE acct_code = '1101') + (SELECT sum(amount_signed) FROM demo_txn.cash_move),
         (SELECT balance FROM demo_check.v_gl_balance WHERE acct_code = '1101')
  UNION ALL SELECT 'R6','營收：總帳淨營收＝帳單淨額合計',
         (SELECT revenue FROM demo_if.v_period_metrics), (SELECT revenue_subledger FROM demo_if.v_period_metrics)
  UNION ALL SELECT 'R7','帳單完整：完工到府未開單或重複開單的筆數',
         (SELECT count(*) FROM demo_txn.visit v WHERE v.outcome = '完工' AND (SELECT count(DISTINCT l.invoice_id) FROM demo_txn.invoice_line l WHERE l.visit_id = v.visit_id AND l.line_kind = 'LABOR') <> 1)::numeric, 0
  UNION ALL SELECT 'R8','扣款：扣款行數＝舊系統判定超時的合約單數',
         (SELECT count(*) FROM demo_txn.invoice_line WHERE line_kind = 'PENALTY')::numeric,
         (SELECT count(*) FROM demo_if.v_sla WHERE customer_kind = 'CONTRACT' AND legacy_breach)::numeric
  UNION ALL SELECT 'R9','分錄平衡：借貸不等的分錄數',
         (SELECT count(*) FROM (SELECT entry_id FROM demo_txn.journal_line GROUP BY entry_id HAVING sum(debit) <> sum(credit)) x)::numeric, 0
  UNION ALL SELECT 'R10','存貨金額：期末庫存＝總帳 1231',
         (SELECT sum(value) FROM demo_check.v_stock_balance), (SELECT balance FROM demo_check.v_gl_balance WHERE acct_code = '1231')
  UNION ALL SELECT 'R11a','陣列：石虎合計每日報修陣列＝報修單張數',
         (SELECT shihu_sum(vals) FROM demo_if.v_daily_arrays WHERE region_id = 'ALL' AND metric = 'tickets'), (SELECT count(*) FROM demo_txn.ticket)::numeric
  UNION ALL SELECT 'R11b','陣列：石虎合計每日帳單陣列＝帳單淨額',
         (SELECT shihu_sum(vals) FROM demo_if.v_daily_invoice_array), (SELECT sum(net_amount) FROM demo_txn.invoice)::numeric
  UNION ALL SELECT 'R12','技師時段：原始秒數＝藍鵲合併秒數＋兩兩重疊秒數',
         (SELECT sum(raw_seconds) FROM demo_if.v_tech_day_ranges),
         (SELECT sum(merged_seconds) FROM demo_if.v_tech_day_ranges)
         + coalesce((SELECT sum(lanque_range_overlap_seconds(ARRAY[a.slot], ARRAY[b.slot]))::numeric FROM demo_txn.visit a JOIN demo_txn.visit b
                     ON a.technician_id = b.technician_id AND a.visit_id < b.visit_id AND a.slot && b.slot), 0)
  UNION ALL SELECT 'R13','日報：有交日報的日子，日報件數＝實際完工件數',
         (SELECT sum(visits_done) FROM demo_txn.daily_report)::numeric,
         (SELECT count(*) FROM demo_txn.visit v JOIN demo_txn.ticket t ON t.ticket_id = v.ticket_id
          JOIN demo_txn.daily_report d ON d.region_id = t.region_id AND d.report_date = demo_src.local_date(v.finish_at) WHERE v.outcome = '完工')::numeric
  UNION ALL SELECT 'R14','期間：日期超出期間或到府不在營業時間的筆數',
         ((SELECT count(*) FROM demo_txn.visit v WHERE demo_src.local_date(v.arrive_at) NOT BETWEEN (SELECT period_start FROM demo_if.v_period) AND (SELECT period_end FROM demo_if.v_period)
             OR NOT lanque_is_working_time(v.arrive_at, w.work_start, w.work_end, w.lunch_start, w.lunch_end, demo_src.holidays(), '{}'::date[], w.tz))
          + (SELECT count(*) FROM demo_txn.invoice i WHERE i.invoice_date NOT BETWEEN (SELECT period_start FROM demo_if.v_period) AND (SELECT period_end FROM demo_if.v_period)))::numeric, 0
  FROM demo_src.work_hours w)
SELECT check_id, check_name, left_value, right_value, left_value - right_value AS difference, (left_value = right_value) AS passed FROM r;

-- 稽核結果整理成一致的欄位
CREATE VIEW demo_check.v_audit_finding AS
SELECT 'A1' AS case_id, ticket_id AS target_id, 'lanque_sla_breach_minutes' AS detector,
       '舊系統 ' || legacy_minutes || ' 分超時，正確為 ' || response_minutes || ' 分' AS detail
FROM demo_if.v_sla WHERE customer_kind = 'CONTRACT' AND legacy_breach AND breach_minutes = 0
UNION ALL
SELECT 'A2', v.visit_id, 'lanque_range_merge', r.technician_id || ' ' || r.day || ' 重疊 ' || (r.raw_seconds - r.merged_seconds) || ' 秒'
FROM demo_if.v_tech_day_ranges r
JOIN demo_txn.visit v ON v.technician_id = r.technician_id AND demo_src.local_date(v.arrive_at) = r.day
WHERE r.raw_seconds > r.merged_seconds
  AND EXISTS (SELECT 1 FROM demo_txn.visit o WHERE o.technician_id = v.technician_id AND o.visit_id <> v.visit_id AND o.slot && v.slot)
UNION ALL
SELECT 'A3', t2.ticket_id, 'heixiong_outliers_mad', '離群日 ' || o.day || ' 修正 z ' || o.mod_zscore || '，重複於 ' || t1.ticket_id
FROM demo_if.v_ext_ticket_outlier_day o
JOIN demo_txn.ticket t2 ON demo_src.local_date(t2.entered_at) = o.day
JOIN demo_txn.ticket t1 ON t1.customer_id = t2.customer_id AND t1.created_at = t2.created_at AND t1.service_code = t2.service_code AND t1.ticket_id < t2.ticket_id
UNION ALL
SELECT 'A4', region_id || ':' || day, 'cfs_align_agg', '營業日沒有日報，該站缺 ' || missing_in_region || ' 天'
FROM demo_if.v_ext_missing_report;


CREATE VIEW demo_check.v_company_overview AS
SELECT c.name AS company, c.period_start, c.period_end,
       (SELECT count(*) FROM demo_txn.ticket) AS tickets,
       (SELECT count(*) FROM demo_txn.visit) AS visits,
       m.revenue, m.revenue_subledger, m.cogs, m.ar, m.ap, m.ending_inventory, m.ending_cash,
       (SELECT count(*) FROM demo_if.v_sla WHERE customer_kind = 'CONTRACT' AND breach_minutes > 0) AS contract_breaches,
       (SELECT count(*) FROM demo_if.v_sla WHERE customer_kind = 'CONTRACT' AND legacy_breach) AS contract_legacy_breaches,
       (SELECT count(*) FILTER (WHERE passed) FROM demo_check.v_reconcile) AS checks_passed,
       (SELECT count(*) FROM demo_check.v_reconcile) AS checks_total
FROM demo_src.company c CROSS JOIN demo_if.v_period_metrics m;

-- 擴充結果落地（記下輸入雜湊，重建時可比對）
INSERT INTO demo_txn.ext_result
SELECT 'sla_stats', 'shihu', 'shihu_summary / shihu_percentile', md5((SELECT string_agg(ticket_id || response_minutes, ',' ORDER BY ticket_id) FROM demo_if.v_sla)), jsonb_agg(to_jsonb(s) ORDER BY tier) FROM demo_if.v_ext_sla_stats s
UNION ALL SELECT 'ticket_outlier_day', 'heixiong', 'heixiong_outliers_mad', md5((SELECT tickets::text FROM demo_if.v_bizday_tickets)), coalesce(jsonb_agg(to_jsonb(o)), '[]') FROM demo_if.v_ext_ticket_outlier_day o
UNION ALL SELECT 'newbie_effort', 'heixiong', 'heixiong_mann_whitney / heixiong_welch_t', NULL, jsonb_agg(to_jsonb(n)) FROM demo_if.v_ext_newbie_effort n
UNION ALL SELECT 'load_response', 'heixiong', 'heixiong_ols / heixiong_spearman', NULL, jsonb_agg(to_jsonb(l)) FROM demo_if.v_ext_load_response l
UNION ALL SELECT 'missing_report', 'chifusongshu', 'cfs_align_agg / cfs_to_jsonb', NULL, coalesce(jsonb_agg(to_jsonb(m) ORDER BY region_id, day), '[]') FROM demo_if.v_ext_missing_report m
UNION ALL SELECT 'week49_slice', 'chifusongshu', 'cfs_slice / cfs_to_jsonb', NULL, jsonb_agg(to_jsonb(w) ORDER BY region_id) FROM demo_if.v_ext_week49_slice w
UNION ALL SELECT 'tech_overlap', 'lanque', 'lanque_range_merge / lanque_range_total_seconds', NULL, coalesce(jsonb_agg(to_jsonb(r) - 'slots' ORDER BY technician_id, day), '[]') FROM demo_if.v_tech_day_ranges r WHERE raw_seconds > merged_seconds;
