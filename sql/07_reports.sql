-- 各站日報
-- 每個營業日各站交一份日報：完工件數與帳單金額（未扣款）。A4：豐原站 11/18–11/20 平板同步失敗，沒有日報
INSERT INTO demo_txn.daily_report
SELECT 'DR-' || r.region_id || '-' || to_char(c.day, 'MMDD'), r.region_id, c.day,
       count(DISTINCT v.visit_id), coalesce(sum(l.amount), 0), (c.day + time '18:10') AT TIME ZONE 'Asia/Taipei'
FROM demo_src.calendar_day c
CROSS JOIN demo_src.region r
LEFT JOIN demo_txn.visit v ON v.outcome = '完工' AND demo_src.local_date(v.finish_at) = c.day
     AND (SELECT t.region_id FROM demo_txn.ticket t WHERE t.ticket_id = v.ticket_id) = r.region_id
LEFT JOIN demo_txn.invoice_line l ON l.visit_id = v.visit_id
WHERE c.is_business_day
  AND NOT (r.region_id = 'R3' AND c.day BETWEEN '2026-11-18' AND '2026-11-20')
GROUP BY r.region_id, c.day;

