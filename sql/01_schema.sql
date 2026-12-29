-- 澄泉居家服務 第二組範例公司：schema 與資料表
DROP SCHEMA IF EXISTS demo_check CASCADE;
DROP SCHEMA IF EXISTS demo_if CASCADE;
DROP SCHEMA IF EXISTS demo_txn CASCADE;
DROP SCHEMA IF EXISTS demo_src CASCADE;
CREATE SCHEMA demo_src;
CREATE SCHEMA demo_txn;
CREATE SCHEMA demo_if;
CREATE SCHEMA demo_check;

-- ===== demo_src：原始事實 =====
CREATE TABLE demo_src.company (
  company_id text PRIMARY KEY, name text NOT NULL, industry text NOT NULL, city text NOT NULL,
  currency text NOT NULL, period_start date NOT NULL, period_end date NOT NULL);
CREATE TABLE demo_src.work_hours (
  id int PRIMARY KEY CHECK (id = 1), work_start time NOT NULL, work_end time NOT NULL,
  lunch_start time NOT NULL, lunch_end time NOT NULL, tz text NOT NULL, latest_finish time NOT NULL);
CREATE TABLE demo_src.holiday_name (day date PRIMARY KEY, name text NOT NULL);
CREATE TABLE demo_src.calendar_day (
  day date PRIMARY KEY, is_weekend boolean NOT NULL, is_holiday boolean NOT NULL,
  is_business_day boolean NOT NULL, holiday_name text);
-- 舊派工系統的行事曆（2025 年修法前），只用來模擬舊系統的計算
CREATE TABLE demo_src.legacy_holiday (day date PRIMARY KEY, note text NOT NULL);
CREATE TABLE demo_src.region (region_id text PRIMARY KEY, name text NOT NULL, area text NOT NULL, ticket_share numeric NOT NULL);
CREATE TABLE demo_src.employee (
  employee_id text PRIMARY KEY, name text NOT NULL, dept text NOT NULL, title text NOT NULL,
  region_id text REFERENCES demo_src.region, is_technician boolean NOT NULL, hire_date date NOT NULL,
  monthly_salary int NOT NULL);
CREATE TABLE demo_src.technician_leave (
  employee_id text REFERENCES demo_src.employee, leave_from date, leave_to date NOT NULL, reason text NOT NULL,
  PRIMARY KEY (employee_id, leave_from));
CREATE TABLE demo_src.sla_policy (
  tier text PRIMARY KEY, name text NOT NULL, response_minutes int NOT NULL, penalty_per_breach int NOT NULL);
CREATE TABLE demo_src.customer (
  customer_id text PRIMARY KEY, name text NOT NULL, kind text NOT NULL CHECK (kind IN ('CONTRACT','HOUSEHOLD')),
  region_id text NOT NULL REFERENCES demo_src.region, district text NOT NULL);
CREATE TABLE demo_src.contract (
  contract_id text PRIMARY KEY, customer_id text UNIQUE NOT NULL REFERENCES demo_src.customer,
  tier text NOT NULL REFERENCES demo_src.sla_policy, labor_discount numeric NOT NULL,
  payment_terms_days int NOT NULL, start_date date NOT NULL, ticket_weight numeric NOT NULL);
CREATE TABLE demo_src.service_type (
  service_code text PRIMARY KEY, name text NOT NULL, std_minutes int NOT NULL, labor_price int NOT NULL,
  share_household numeric NOT NULL, share_contract numeric NOT NULL, seq int NOT NULL);
CREATE TABLE demo_src.supplier (supplier_id text PRIMARY KEY, name text NOT NULL, payment_terms_days int NOT NULL);
CREATE TABLE demo_src.part (
  part_id text PRIMARY KEY, name text NOT NULL, uom text NOT NULL, unit_cost int NOT NULL, sale_price int NOT NULL,
  supplier_id text NOT NULL REFERENCES demo_src.supplier);
-- 安裝、保養固定用料
CREATE TABLE demo_src.service_part_rule (
  service_code text REFERENCES demo_src.service_type, part_id text REFERENCES demo_src.part, qty int NOT NULL,
  PRIMARY KEY (service_code, part_id));
-- 維修用料的抽選池：cum_from 到 cum_to 之間的機率；needs_return 表示要等料、第二次到府
CREATE TABLE demo_src.repair_part_pool (
  part_id text PRIMARY KEY REFERENCES demo_src.part, qty int NOT NULL, cum_from numeric NOT NULL, cum_to numeric NOT NULL,
  needs_return boolean NOT NULL);
CREATE TABLE demo_src.account (acct_code text PRIMARY KEY, name text NOT NULL, normal_side text NOT NULL CHECK (normal_side IN ('D','C')));
CREATE TABLE demo_src.opening_stock (part_id text PRIMARY KEY REFERENCES demo_src.part, qty int NOT NULL, unit_cost int NOT NULL, received_date date NOT NULL);
CREATE TABLE demo_src.opening_ar (invoice_id text PRIMARY KEY, customer_id text REFERENCES demo_src.customer, amount int NOT NULL, due_date date NOT NULL);
CREATE TABLE demo_src.opening_ap (ap_inv_id text PRIMARY KEY, supplier_id text REFERENCES demo_src.supplier, amount int NOT NULL, due_date date NOT NULL);
CREATE TABLE demo_src.opening_gl (acct_code text PRIMARY KEY REFERENCES demo_src.account, balance numeric NOT NULL); -- 借方為正
CREATE TABLE demo_src.audit_param (param_name text PRIMARY KEY, num_value numeric NOT NULL, note text NOT NULL);
CREATE TABLE demo_src.gen_param (param_name text PRIMARY KEY, num_value numeric, text_value text, note text NOT NULL);
-- 需求事件（產生用）：某客戶在某段期間每天多出的報修張數
CREATE TABLE demo_src.gen_demand_event (customer_id text REFERENCES demo_src.customer, day_from date, day_to date, extra_per_day int NOT NULL, service_code text NOT NULL, note text NOT NULL, PRIMARY KEY (customer_id, day_from));
-- 技師工時係數（產生用）
CREATE TABLE demo_src.gen_tech_factor (employee_id text PRIMARY KEY REFERENCES demo_src.employee, duration_factor numeric NOT NULL);

-- ===== demo_txn：執行結果 =====
CREATE TABLE demo_txn.ticket (
  ticket_id text PRIMARY KEY, created_at timestamptz NOT NULL, entered_at timestamptz NOT NULL,
  customer_id text NOT NULL REFERENCES demo_src.customer, region_id text NOT NULL REFERENCES demo_src.region,
  service_code text NOT NULL REFERENCES demo_src.service_type, channel text NOT NULL,
  import_batch text, status text NOT NULL CHECK (status IN ('受理','完工','待料','未派工')));
CREATE TABLE demo_txn.visit (
  visit_id text PRIMARY KEY, ticket_id text NOT NULL REFERENCES demo_txn.ticket, seq int NOT NULL,
  technician_id text NOT NULL REFERENCES demo_src.employee, arrive_at timestamptz NOT NULL, finish_at timestamptz NOT NULL,
  outcome text NOT NULL CHECK (outcome IN ('完工','待料')),
  slot tstzrange GENERATED ALWAYS AS (tstzrange(arrive_at, finish_at, '[)')) STORED,
  UNIQUE (ticket_id, seq));
CREATE TABLE demo_txn.visit_part (visit_id text REFERENCES demo_txn.visit, part_id text REFERENCES demo_src.part, qty int NOT NULL, PRIMARY KEY (visit_id, part_id));
CREATE TABLE demo_src.stock_move_kind (kind_code text PRIMARY KEY, sign int NOT NULL);
CREATE TABLE demo_txn.stock_move (
  move_id text PRIMARY KEY, move_date date NOT NULL, part_id text NOT NULL REFERENCES demo_src.part,
  qty_signed int NOT NULL, unit_cost int NOT NULL, move_kind text NOT NULL REFERENCES demo_src.stock_move_kind,
  src_kind text NOT NULL, src_id text NOT NULL);
CREATE TABLE demo_txn.purchase_order (po_id text PRIMARY KEY, supplier_id text NOT NULL REFERENCES demo_src.supplier, order_date date NOT NULL);
CREATE TABLE demo_txn.purchase_order_line (po_id text REFERENCES demo_txn.purchase_order, part_id text REFERENCES demo_src.part, qty int NOT NULL, unit_cost int NOT NULL, PRIMARY KEY (po_id, part_id));
CREATE TABLE demo_txn.goods_receipt (gr_id text PRIMARY KEY, po_id text NOT NULL REFERENCES demo_txn.purchase_order, part_id text NOT NULL REFERENCES demo_src.part, receipt_date date NOT NULL, qty int NOT NULL, unit_cost int NOT NULL);
CREATE TABLE demo_txn.supplier_invoice (ap_inv_id text PRIMARY KEY, supplier_id text NOT NULL REFERENCES demo_src.supplier, po_id text NOT NULL REFERENCES demo_txn.purchase_order, invoice_date date NOT NULL, amount int NOT NULL, due_date date NOT NULL);
CREATE TABLE demo_txn.payment (payment_id text PRIMARY KEY, supplier_id text NOT NULL REFERENCES demo_src.supplier, ap_inv_id text NOT NULL, pay_date date NOT NULL, amount int NOT NULL);
CREATE TABLE demo_txn.invoice (
  invoice_id text PRIMARY KEY, customer_id text NOT NULL REFERENCES demo_src.customer, kind text NOT NULL CHECK (kind IN ('HOUSEHOLD','CONTRACT')),
  invoice_date date NOT NULL, due_date date NOT NULL, net_amount int NOT NULL);
CREATE TABLE demo_src.invoice_line_kind (kind_code text PRIMARY KEY, acct_code text NOT NULL REFERENCES demo_src.account, sign int NOT NULL);
CREATE TABLE demo_txn.invoice_line (
  invoice_id text REFERENCES demo_txn.invoice, line_no int, line_kind text NOT NULL REFERENCES demo_src.invoice_line_kind,
  ticket_id text REFERENCES demo_txn.ticket, visit_id text REFERENCES demo_txn.visit, part_id text REFERENCES demo_src.part,
  qty int, amount int NOT NULL, PRIMARY KEY (invoice_id, line_no));
CREATE TABLE demo_txn.receipt (receipt_id text PRIMARY KEY, customer_id text NOT NULL REFERENCES demo_src.customer, invoice_id text NOT NULL, receipt_date date NOT NULL, amount int NOT NULL);
CREATE TABLE demo_txn.payroll (payroll_id text PRIMARY KEY, salary_month date NOT NULL, accrue_date date NOT NULL, pay_date date NOT NULL, amount int NOT NULL);
CREATE TABLE demo_txn.cash_move (cash_id text PRIMARY KEY, move_date date NOT NULL, amount_signed int NOT NULL, src_kind text NOT NULL, src_id text NOT NULL);
CREATE TABLE demo_txn.journal_line (
  entry_id text, line_no int, post_date date NOT NULL, acct_code text NOT NULL REFERENCES demo_src.account,
  debit numeric NOT NULL DEFAULT 0, credit numeric NOT NULL DEFAULT 0, src_kind text NOT NULL, src_id text NOT NULL, memo text NOT NULL,
  PRIMARY KEY (entry_id, line_no));
-- 舊派工系統算出的回應分鐘與是否超時（扣款依這張表）
CREATE TABLE demo_txn.legacy_sla_result (ticket_id text PRIMARY KEY REFERENCES demo_txn.ticket, legacy_minutes numeric NOT NULL, legacy_breach boolean NOT NULL);
CREATE TABLE demo_txn.daily_report (report_id text PRIMARY KEY, region_id text NOT NULL REFERENCES demo_src.region, report_date date NOT NULL, visits_done int NOT NULL, revenue int NOT NULL, submitted_at timestamptz NOT NULL, UNIQUE (region_id, report_date));
CREATE TABLE demo_txn.ext_result (result_key text PRIMARY KEY, extension text NOT NULL, func text NOT NULL, input_md5 text, result jsonb NOT NULL);
CREATE TABLE demo_txn.anomaly_truth (
  case_id text, case_kind text NOT NULL, target_table text NOT NULL, target_id text, detector text NOT NULL, note text NOT NULL,
  PRIMARY KEY (case_id, target_id));
