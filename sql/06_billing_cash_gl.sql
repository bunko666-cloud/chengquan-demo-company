-- 舊系統 SLA、帳單、收款、薪資、現金、分錄
-- 舊派工系統：同樣的營業分鐘算法，但行事曆是 legacy_holiday（用藍鵲模擬，結果存表，之後只讀這張表）
INSERT INTO demo_txn.legacy_sla_result
SELECT t.ticket_id, m.mins, m.mins > p.response_minutes
FROM demo_txn.ticket t
JOIN demo_txn.visit v ON v.ticket_id = t.ticket_id AND v.seq = 1
LEFT JOIN demo_src.contract c ON c.customer_id = t.customer_id
JOIN demo_src.sla_policy p ON p.tier = coalesce(c.tier, 'H')
CROSS JOIN LATERAL (SELECT demo_src.wm_between(t.created_at, v.arrive_at, demo_src.legacy_holidays()) AS mins) m;

-- 散客：完工當天開單、當場收款
CREATE TEMP TABLE done_visit ON COMMIT DROP AS
SELECT v.visit_id, v.ticket_id, v.finish_at, demo_src.local_date(v.finish_at) AS done_date, t.customer_id, t.service_code, c.labor_discount, cu.kind
FROM demo_txn.visit v JOIN demo_txn.ticket t ON t.ticket_id = v.ticket_id
JOIN demo_src.customer cu ON cu.customer_id = t.customer_id
LEFT JOIN demo_src.contract c ON c.customer_id = t.customer_id
WHERE v.outcome = '完工';

CREATE TEMP TABLE inv_line_src ON COMMIT DROP AS
SELECT d.*, 'LABOR' AS line_kind, NULL::text AS part_id, NULL::int AS qty,
       round(s.labor_price * (1 - coalesce(d.labor_discount, 0)))::int AS amount, 1 AS ord
FROM done_visit d JOIN demo_src.service_type s ON s.service_code = d.service_code
UNION ALL
SELECT d.*, 'PART', vp.part_id, vp.qty, p.sale_price * vp.qty, 2
FROM done_visit d JOIN demo_txn.visit_part vp ON vp.visit_id = d.visit_id JOIN demo_src.part p ON p.part_id = vp.part_id;

INSERT INTO demo_txn.invoice
SELECT 'INV-H-' || substr(ticket_id, 4), customer_id, 'HOUSEHOLD', done_date, done_date, sum(amount)
FROM inv_line_src WHERE kind = 'HOUSEHOLD' GROUP BY ticket_id, customer_id, done_date;
INSERT INTO demo_txn.invoice_line
SELECT 'INV-H-' || substr(ticket_id, 4), row_number() OVER (PARTITION BY ticket_id ORDER BY ord, part_id), line_kind, ticket_id, visit_id, part_id, qty, amount
FROM inv_line_src WHERE kind = 'HOUSEHOLD';

-- 合約客戶：每月最後營業日月結（藍鵲 lanque_month_end_business_day），扣款依舊系統結果
CREATE TEMP TABLE bill_month ON COMMIT DROP AS
SELECT m::date AS month_start, lanque_month_end_business_day(extract(year FROM m)::int, extract(month FROM m)::int, demo_src.holidays(), '{}'::date[]) AS bill_date
FROM generate_series('2026-10-01'::date, '2026-12-01'::date, interval '1 month') m;
CREATE TEMP TABLE c_line ON COMMIT DROP AS
SELECT b.bill_date, l.customer_id, l.line_kind, l.ticket_id, l.visit_id, l.part_id, l.qty, l.amount, l.ord, l.finish_at
FROM inv_line_src l JOIN bill_month b ON l.done_date BETWEEN b.month_start AND b.bill_date
WHERE l.kind = 'CONTRACT'
UNION ALL
SELECT b.bill_date, t.customer_id, 'PENALTY', t.ticket_id, NULL, NULL, NULL, p.penalty_per_breach, 3, v.arrive_at
FROM demo_txn.legacy_sla_result r
JOIN demo_txn.ticket t ON t.ticket_id = r.ticket_id
JOIN demo_src.contract c ON c.customer_id = t.customer_id
JOIN demo_src.sla_policy p ON p.tier = c.tier
JOIN demo_txn.visit v ON v.ticket_id = t.ticket_id AND v.seq = 1
JOIN bill_month b ON demo_src.local_date(v.arrive_at) BETWEEN b.month_start AND b.bill_date
WHERE r.legacy_breach;
INSERT INTO demo_txn.invoice
SELECT 'INV-C-' || to_char(l.bill_date, 'MMDD') || '-' || l.customer_id, l.customer_id, 'CONTRACT', l.bill_date, l.bill_date + c.payment_terms_days,
       sum(l.amount * k.sign)
FROM c_line l JOIN demo_src.contract c ON c.customer_id = l.customer_id JOIN demo_src.invoice_line_kind k ON k.kind_code = l.line_kind
GROUP BY l.bill_date, l.customer_id, c.payment_terms_days;
INSERT INTO demo_txn.invoice_line
SELECT 'INV-C-' || to_char(bill_date, 'MMDD') || '-' || customer_id,
       row_number() OVER (PARTITION BY bill_date, customer_id ORDER BY ord, finish_at, ticket_id, part_id), line_kind, ticket_id, visit_id, part_id, qty, amount
FROM c_line;

-- 收款：散客當天；合約客戶到期日（遇假日順延），好食光 10 月帳單晚付；期初應收 10 月底收
INSERT INTO demo_txn.receipt
SELECT 'RCPT-' || substr(invoice_id, 5), customer_id, invoice_id,
       CASE WHEN kind = 'HOUSEHOLD' THEN invoice_date
            WHEN invoice_id = 'INV-C-1030-C03' THEN DATE '2026-12-15'
            ELSE demo_src.roll_forward(due_date) END, net_amount
FROM demo_txn.invoice
WHERE kind = 'HOUSEHOLD' OR invoice_id = 'INV-C-1030-C03' OR demo_src.roll_forward(due_date) <= (SELECT period_end FROM demo_src.company);
INSERT INTO demo_txn.receipt
SELECT 'RCPT-' || substr(invoice_id, 5), customer_id, invoice_id, demo_src.roll_forward(due_date), amount FROM demo_src.opening_ar;

-- 薪資：月底估列，次月 10 日發放，遇非營業日提前（藍鵲 lanque_add_business_days 負數）
INSERT INTO demo_txn.payroll
SELECT 'PR-' || to_char(m, 'YYYYMM'), m::date, (m + interval '1 month - 1 day')::date,
       demo_src.roll_back((m + interval '1 month 9 days')::date),
       sum(round(e.monthly_salary * ((m + interval '1 month')::date - greatest(e.hire_date, m::date))::numeric
                 / ((m + interval '1 month')::date - m::date)))::int
FROM generate_series('2026-10-01'::date, '2026-12-01'::date, interval '1 month') m
JOIN demo_src.employee e ON e.hire_date < (m + interval '1 month')::date
GROUP BY m;

INSERT INTO demo_txn.cash_move
SELECT 'CM-' || receipt_id, receipt_date, amount, 'receipt', receipt_id FROM demo_txn.receipt
UNION ALL SELECT 'CM-' || payment_id, pay_date, -amount, 'payment', payment_id FROM demo_txn.payment
UNION ALL SELECT 'CM-' || payroll_id, pay_date, -amount, 'payroll', payroll_id FROM demo_txn.payroll WHERE pay_date <= (SELECT period_end FROM demo_src.company)
UNION ALL SELECT 'CM-PR-202609', demo_src.roll_back('2026-10-10'), (SELECT balance FROM demo_src.opening_gl WHERE acct_code = '2201')::int, 'payroll', 'PR-202609';

-- 分錄
INSERT INTO demo_txn.journal_line (entry_id, line_no, post_date, acct_code, debit, credit, src_kind, src_id, memo)
SELECT 'JE-' || i.invoice_id, 1, i.invoice_date, '1131', i.net_amount, 0, 'invoice', i.invoice_id, '開立帳單' FROM demo_txn.invoice i
UNION ALL
SELECT 'JE-' || l.invoice_id, 1 + row_number() OVER (PARTITION BY l.invoice_id ORDER BY k.acct_code), i.invoice_date, k.acct_code,
       CASE WHEN k.sign < 0 THEN sum(l.amount) ELSE 0 END, CASE WHEN k.sign > 0 THEN sum(l.amount) ELSE 0 END, 'invoice', l.invoice_id,
       CASE k.kind_code WHEN 'LABOR' THEN '服務收入' WHEN 'PART' THEN '零件收入' ELSE '合約超時扣款' END
FROM demo_txn.invoice_line l JOIN demo_txn.invoice i ON i.invoice_id = l.invoice_id JOIN demo_src.invoice_line_kind k ON k.kind_code = l.line_kind
GROUP BY l.invoice_id, i.invoice_date, k.acct_code, k.sign, k.kind_code
UNION ALL
SELECT 'JE-' || r.receipt_id, n, r.receipt_date, a, CASE WHEN n = 1 THEN r.amount ELSE 0 END, CASE WHEN n = 2 THEN r.amount ELSE 0 END, 'receipt', r.receipt_id, '收款'
FROM demo_txn.receipt r CROSS JOIN (VALUES (1,'1101'), (2,'1131')) x(n, a)
UNION ALL
SELECT 'JE-' || m.move_id, n, m.move_date, a, CASE WHEN n = 1 THEN -m.qty_signed * m.unit_cost ELSE 0 END, CASE WHEN n = 2 THEN -m.qty_signed * m.unit_cost ELSE 0 END, 'stock_move', m.move_id, '零件領用'
FROM demo_txn.stock_move m CROSS JOIN (VALUES (1,'5101'), (2,'1231')) x(n, a) WHERE m.move_kind = '領用'
UNION ALL
SELECT 'JE-' || s.ap_inv_id, n, s.invoice_date, a, CASE WHEN n = 1 THEN s.amount ELSE 0 END, CASE WHEN n = 2 THEN s.amount ELSE 0 END, 'supplier_invoice', s.ap_inv_id, '零件進貨'
FROM demo_txn.supplier_invoice s CROSS JOIN (VALUES (1,'1231'), (2,'2101')) x(n, a)
UNION ALL
SELECT 'JE-' || p.payment_id, n, p.pay_date, a, CASE WHEN n = 1 THEN p.amount ELSE 0 END, CASE WHEN n = 2 THEN p.amount ELSE 0 END, 'payment', p.payment_id, '付款'
FROM demo_txn.payment p CROSS JOIN (VALUES (1,'2101'), (2,'1101')) x(n, a)
UNION ALL
SELECT 'JE-' || p.payroll_id || '-A', n, p.accrue_date, a, CASE WHEN n = 1 THEN p.amount ELSE 0 END, CASE WHEN n = 2 THEN p.amount ELSE 0 END, 'payroll', p.payroll_id, '估列薪資'
FROM demo_txn.payroll p CROSS JOIN (VALUES (1,'6101'), (2,'2201')) x(n, a)
UNION ALL
SELECT 'JE-' || c.src_id || '-P', n, c.move_date, a, CASE WHEN n = 1 THEN -c.amount_signed ELSE 0 END, CASE WHEN n = 2 THEN -c.amount_signed ELSE 0 END, 'payroll', c.src_id, '發放薪資'
FROM demo_txn.cash_move c CROSS JOIN (VALUES (1,'2201'), (2,'1101')) x(n, a) WHERE c.src_kind = 'payroll';
