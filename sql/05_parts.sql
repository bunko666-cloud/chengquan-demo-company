-- 零件：用料、期初、每週補貨、收料、供應商發票與付款
INSERT INTO demo_txn.visit_part
SELECT v.visit_id, r.part_id, r.qty
FROM demo_txn.visit v JOIN demo_txn.ticket t ON t.ticket_id = v.ticket_id
JOIN demo_src.service_part_rule r ON r.service_code = t.service_code
WHERE v.outcome = '完工'
UNION ALL
SELECT v.visit_id, (demo_src.repair_pick(t.ticket_id)).part_id, (demo_src.repair_pick(t.ticket_id)).qty
FROM demo_txn.visit v JOIN demo_txn.ticket t ON t.ticket_id = v.ticket_id
WHERE v.outcome = '完工' AND t.service_code = 'REP';

INSERT INTO demo_txn.stock_move
SELECT 'SM-OPEN-' || part_id, (SELECT period_start FROM demo_src.company), part_id, qty, unit_cost, '期初', '期初', 'OPEN'
FROM demo_src.opening_stock;
INSERT INTO demo_txn.stock_move
SELECT 'SM-' || vp.visit_id || '-' || vp.part_id, demo_src.local_date(v.finish_at), vp.part_id, -vp.qty, p.unit_cost, '領用', 'visit', vp.visit_id
FROM demo_txn.visit_part vp JOIN demo_txn.visit v ON v.visit_id = vp.visit_id JOIN demo_src.part p ON p.part_id = vp.part_id;

-- 每週第一個營業日依上週（ISO 週）用量下單，兩個營業日後到貨
CREATE TEMP TABLE po_week ON COMMIT DROP AS
SELECT date_trunc('week', day)::date AS week_start, min(day) AS order_date
FROM demo_src.calendar_day
WHERE is_business_day AND day >= '2026-10-05'
GROUP BY 1;
CREATE TEMP TABLE po_need ON COMMIT DROP AS
SELECT w.week_start, w.order_date, p.supplier_id, m.part_id, -sum(m.qty_signed)::int AS qty, p.unit_cost
FROM po_week w
JOIN demo_txn.stock_move m ON m.move_kind = '領用' AND m.move_date >= w.week_start - 7 AND m.move_date < w.week_start
JOIN demo_src.part p ON p.part_id = m.part_id
GROUP BY 1, 2, 3, 4, 6;
INSERT INTO demo_txn.purchase_order
SELECT DISTINCT 'PO-' || supplier_id || '-' || to_char(order_date, 'MMDD'), supplier_id, order_date FROM po_need;
INSERT INTO demo_txn.purchase_order_line
SELECT 'PO-' || supplier_id || '-' || to_char(order_date, 'MMDD'), part_id, qty, unit_cost FROM po_need;
INSERT INTO demo_txn.goods_receipt
SELECT 'GR-' || substr(l.po_id, 4) || '-' || l.part_id, l.po_id, l.part_id,
       lanque_add_business_days(o.order_date, 2, demo_src.holidays(), '{}'::date[]), l.qty, l.unit_cost
FROM demo_txn.purchase_order_line l JOIN demo_txn.purchase_order o ON o.po_id = l.po_id;
INSERT INTO demo_txn.stock_move
SELECT 'SM-' || gr_id, receipt_date, part_id, qty, unit_cost, '收料', 'goods_receipt', gr_id FROM demo_txn.goods_receipt;
INSERT INTO demo_txn.supplier_invoice
SELECT 'AP-' || substr(o.po_id, 4), o.supplier_id, o.po_id, g.receipt_date, g.amount,
       demo_src.roll_forward(g.receipt_date + s.payment_terms_days)
FROM demo_txn.purchase_order o
JOIN demo_src.supplier s ON s.supplier_id = o.supplier_id
JOIN (SELECT po_id, max(receipt_date) AS receipt_date, sum(qty * unit_cost) AS amount FROM demo_txn.goods_receipt GROUP BY po_id) g ON g.po_id = o.po_id;
-- 到期日付款（期末前到期的才付）；期初應付也一樣
INSERT INTO demo_txn.payment
SELECT 'PAY-' || supplier_id || '-' || to_char(due_date, 'MMDD'), supplier_id, ap_inv_id, due_date, amount
FROM (SELECT supplier_id, ap_inv_id, due_date, amount FROM demo_txn.supplier_invoice
      UNION ALL SELECT supplier_id, ap_inv_id, demo_src.roll_forward(due_date), amount FROM demo_src.opening_ap) x
WHERE due_date <= (SELECT period_end FROM demo_src.company);
