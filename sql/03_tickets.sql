-- 報修單：每日張數、接單時間、客戶、服務種類、管道都由固定種子決定
-- 散客
INSERT INTO demo_src.customer
SELECT 'H' || lpad(g::text, 4, '0'), '住戶 H' || lpad(g::text, 4, '0'), 'HOUSEHOLD', r.region_id,
       CASE r.region_id WHEN 'R1' THEN (ARRAY['西屯','南屯'])[1 + (g % 2)] WHEN 'R2' THEN (ARRAY['大里','太平'])[1 + (g % 2)] ELSE (ARRAY['豐原','潭子'])[1 + (g % 2)] END
FROM generate_series(1, demo_src.p('household_count')::int) g
CROSS JOIN LATERAL (SELECT CASE WHEN demo_src.u('hreg' || g) < 0.40 THEN 'R1' WHEN demo_src.u('hreg' || g) < 0.65 THEN 'R2' ELSE 'R3' END AS region_id) r;

CREATE TEMP TABLE tk_raw ON COMMIT DROP AS
WITH n AS (
  SELECT c.day, c.is_business_day,
         (CASE WHEN c.is_business_day THEN demo_src.p('tickets_business_day') ELSE demo_src.p('tickets_other_day') END
          + floor(demo_src.u('n' || c.day) * (2 * demo_src.p('ticket_noise') + 1)) - demo_src.p('ticket_noise'))::int AS cnt
  FROM demo_src.calendar_day c),
s AS (
  SELECT n.day, g, (n.day + time '07:00' + make_interval(mins => floor(demo_src.u('t' || n.day || '-' || g) * 900)::int)) AS created_local
  FROM n, generate_series(1, n.cnt) g)
SELECT day, g, created_local, created_local AT TIME ZONE 'Asia/Taipei' AS created_at,
       demo_src.u('k' || day || '-' || g) AS u_kind, demo_src.u('w' || day || '-' || g) AS u_who,
       demo_src.u('s' || day || '-' || g) AS u_svc, demo_src.u('ch' || day || '-' || g) AS u_ch,
       NULL::text AS forced_customer, NULL::text AS forced_service
FROM s
UNION ALL
-- 需求事件：接在當天編號之後，營業時間內來電
SELECT n.day, n.cnt + i, ev_local, ev_local AT TIME ZONE 'Asia/Taipei', 0, 0, 0, 0, e.customer_id, e.service_code
FROM demo_src.gen_demand_event e
JOIN n ON n.day BETWEEN e.day_from AND e.day_to
CROSS JOIN generate_series(1, e.extra_per_day) i
CROSS JOIN LATERAL (SELECT n.day + time '08:40' + make_interval(mins => floor(demo_src.u('ev' || n.day || '-' || i) * 390)::int) AS ev_local) x;

-- 合約客戶的權重區間
CREATE TEMP TABLE k_cum ON COMMIT DROP AS
SELECT customer_id, sum(ticket_weight) OVER (ORDER BY contract_id) - ticket_weight AS cum_from, sum(ticket_weight) OVER (ORDER BY contract_id) AS cum_to
FROM demo_src.contract;
CREATE TEMP TABLE svc_cum ON COMMIT DROP AS
SELECT service_code,
       sum(share_household) OVER (ORDER BY seq) - share_household AS h_from, sum(share_household) OVER (ORDER BY seq) AS h_to,
       sum(share_contract) OVER (ORDER BY seq) - share_contract AS c_from, sum(share_contract) OVER (ORDER BY seq) AS c_to
FROM demo_src.service_type;

CREATE TEMP TABLE tk ON COMMIT DROP AS
SELECT r.*,
       -- 合約客戶不在兩個連假前的下午到連假結束之間報修（A1 只用設計好的三張）
       (r.forced_customer IS NOT NULL OR (r.u_kind < demo_src.p('contract_share')
        AND NOT (r.created_at >= '2026-10-23 12:00+08' AND r.created_at < '2026-10-27 08:30+08')
        AND NOT (r.created_at >= '2026-12-24 12:00+08' AND r.created_at < '2026-12-28 08:30+08'))) AS is_contract
FROM tk_raw r;

INSERT INTO demo_txn.ticket (ticket_id, created_at, entered_at, customer_id, region_id, service_code, channel, import_batch, status)
SELECT 'TK-' || to_char(t.day, 'MMDD') || '-' || lpad(t.g::text, 3, '0'),
       t.created_at,
       CASE WHEN ch.channel = '客服中心' THEN
              CASE WHEN t.created_local::time < time '18:30' THEN (t.day + time '18:30') AT TIME ZONE 'Asia/Taipei'
                   ELSE (t.day + 1 + time '18:30') AT TIME ZONE 'Asia/Taipei' END
            ELSE t.created_at END,
       cu.customer_id, cu.region_id, sv.service_code, ch.channel,
       CASE WHEN ch.channel = '客服中心' THEN 'CC-' || to_char(CASE WHEN t.created_local::time < time '18:30' THEN t.day ELSE t.day + 1 END, 'MMDD') END,
       '受理'
FROM tk t
CROSS JOIN LATERAL (
  SELECT CASE WHEN t.forced_customer IS NOT NULL THEN t.forced_customer
              WHEN t.is_contract THEN (SELECT k.customer_id FROM k_cum k WHERE t.u_who * (SELECT sum(ticket_weight) FROM demo_src.contract) >= k.cum_from AND t.u_who * (SELECT sum(ticket_weight) FROM demo_src.contract) < k.cum_to)
              ELSE 'H' || lpad((1 + floor(t.u_who * demo_src.p('household_count')))::int::text, 4, '0') END AS cid) w
JOIN demo_src.customer cu ON cu.customer_id = w.cid
JOIN svc_cum sv ON CASE WHEN t.forced_service IS NOT NULL THEN sv.service_code = t.forced_service
                        WHEN t.is_contract THEN t.u_svc >= sv.c_from AND t.u_svc < sv.c_to ELSE t.u_svc >= sv.h_from AND t.u_svc < sv.h_to END
CROSS JOIN LATERAL (
  SELECT CASE WHEN t.is_contract THEN CASE WHEN t.u_ch < 0.7 THEN '電話' ELSE 'LINE' END
              WHEN t.u_ch < demo_src.p('callcenter_share') THEN '客服中心'
              WHEN t.u_ch < 0.85 THEN '電話' ELSE 'LINE' END AS channel) ch;

-- A1：三張跨新假日的合約報修單（到府時間在 04_dispatch.sql 固定）
INSERT INTO demo_txn.ticket VALUES
 ('TK-1023-901','2026-10-23 15:00+08','2026-10-23 15:00+08','C04','R1','REP','電話',NULL,'完工'),
 ('TK-1224-901','2026-12-24 15:40+08','2026-12-24 15:40+08','C02','R1','REP','電話',NULL,'完工'),
 ('TK-1224-902','2026-12-24 16:20+08','2026-12-24 16:20+08','C01','R2','MNT','LINE',NULL,'完工');

-- A3：11 月 10 日晚上匯入外包客服中心檔案時出現錯誤訊息，又把 11/08–11/10 三天的檔案重新匯入一次；重複的單沒有派工
INSERT INTO demo_txn.ticket
SELECT 'TK-1110-' || lpad((m.mx + row_number() OVER (ORDER BY t.ticket_id))::text, 3, '0'),
       t.created_at, '2026-11-10 18:52+08', t.customer_id, t.region_id, t.service_code, t.channel, t.import_batch, '未派工'
FROM demo_txn.ticket t
CROSS JOIN (SELECT max(substr(ticket_id, 9)::int) mx FROM demo_txn.ticket WHERE ticket_id LIKE 'TK-1110-%' AND substr(ticket_id, 9)::int < 900) m
WHERE t.import_batch IN ('CC-1108','CC-1109','CC-1110');
