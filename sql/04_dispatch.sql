-- 派工：依接單順序逐張排入該站最早有空的技師；藍鵲負責營業時間的加減
CREATE FUNCTION demo_src.tech_factor(p_tech text) RETURNS numeric LANGUAGE sql STABLE AS $$
  SELECT duration_factor FROM demo_src.gen_tech_factor WHERE employee_id = p_tech
$$;
-- 維修單抽到的零件
CREATE FUNCTION demo_src.repair_pick(p_ticket text) RETURNS demo_src.repair_part_pool LANGUAGE sql STABLE AS $$
  SELECT p FROM demo_src.repair_part_pool p
  WHERE demo_src.u('rp' || p_ticket) >= p.cum_from AND demo_src.u('rp' || p_ticket) < p.cum_to
$$;

-- 找技師可以開始的時間：落在營業時間、做得完（不超過 latest_finish）、不在請假日、不和已排的到府（含車程）重疊
CREATE FUNCTION demo_txn.find_slot(p_tech text, p_start timestamptz, p_dur int) RETURNS timestamptz LANGUAGE plpgsql AS $$
DECLARE
  s timestamptz := demo_src.norm(p_start);
  travel interval := make_interval(mins => demo_src.p('travel_minutes')::int);
  latest time := (SELECT latest_finish FROM demo_src.work_hours);
  dur interval := make_interval(mins => p_dur);
  ob timestamptz; lv date; i int := 0; changed boolean;
BEGIN
  LOOP
    i := i + 1;
    IF i > 60 THEN RAISE EXCEPTION 'find_slot 排不進去：% %', p_tech, p_start; END IF;
    changed := false;
    IF demo_src.local_date(s + dur) <> demo_src.local_date(s) OR demo_src.local_time(s + dur) > latest THEN
      s := demo_src.next_morning(demo_src.local_date(s)); changed := true;
    END IF;
    SELECT max(l.leave_to) INTO lv FROM demo_src.technician_leave l
     WHERE l.employee_id = p_tech AND demo_src.local_date(s) BETWEEN l.leave_from AND l.leave_to;
    IF lv IS NOT NULL THEN s := demo_src.next_morning(lv); changed := true; END IF;
    SELECT max(v.finish_at) INTO ob FROM demo_txn.visit v
     WHERE v.technician_id = p_tech AND tstzrange(s - travel, s + dur + travel, '[)') && v.slot;
    IF ob IS NOT NULL THEN s := demo_src.norm(ob + travel); changed := true; END IF;
    EXIT WHEN NOT changed;
  END LOOP;
  RETURN s;
END $$;

-- A1 的三張單到府時間固定（跨 10/26、12/25 連假，正確營業分鐘都在 SLA 內）
INSERT INTO demo_txn.visit (visit_id, ticket_id, seq, technician_id, arrive_at, finish_at, outcome) VALUES
 ('VS-1023-901-1','TK-1023-901',1,'T01','2026-10-27 09:30+08','2026-10-27 11:05+08','完工'),
 ('VS-1224-901-1','TK-1224-901',1,'T02','2026-12-28 09:30+08','2026-12-28 11:00+08','完工'),
 ('VS-1224-902-1','TK-1224-902',1,'T04','2026-12-28 10:10+08','2026-12-28 11:10+08','完工');

CREATE PROCEDURE demo_txn.gen_visits() LANGUAGE plpgsql AS $$
DECLARE
  t record; c record;
  travel interval := make_interval(mins => demo_src.p('travel_minutes')::int);
  wh demo_src.work_hours;
  k numeric; desired timestamptz; arr timestamptz; best_arr timestamptz; best_tech text;
  d1 int; best_d1 int; d2 int; a2 timestamptz; ret boolean;
BEGIN
  SELECT * INTO wh FROM demo_src.work_hours;
  CREATE TEMP TABLE tech_free ON COMMIT DROP AS
    SELECT employee_id, region_id, hire_date FROM demo_src.employee WHERE is_technician;
  FOR t IN
    SELECT tk.ticket_id, tk.created_at, tk.entered_at, tk.region_id, tk.service_code, coalesce(ct.tier, 'H') AS tier, st.std_minutes,
           coalesce((demo_src.repair_pick(tk.ticket_id)).needs_return AND tk.service_code = 'REP', false) AS needs_return
    FROM demo_txn.ticket tk
    JOIN demo_src.service_type st ON st.service_code = tk.service_code
    LEFT JOIN demo_src.contract ct ON ct.customer_id = tk.customer_id
    WHERE tk.status = '受理' AND NOT EXISTS (SELECT 1 FROM demo_txn.visit v WHERE v.ticket_id = tk.ticket_id)
    -- 合約單優先排入，散客排剩下的時段
    ORDER BY (ct.tier IS NULL), tk.created_at, tk.ticket_id
  LOOP
    k := CASE t.tier WHEN 'A' THEN 30 + floor(demo_src.u('kd' || t.ticket_id) * 150)
                     WHEN 'B' THEN 60 + floor(demo_src.u('kd' || t.ticket_id) * 300)
                     ELSE 120 + floor(demo_src.u('kd' || t.ticket_id) * 720) END;
    desired := demo_src.wm_add(t.created_at, k);
    ret := t.needs_return;
    best_arr := NULL;
    FOR c IN SELECT * FROM tech_free WHERE region_id = t.region_id ORDER BY employee_id LOOP
      d1 := CASE WHEN ret THEN round(demo_src.p('diagnose_minutes') * demo_src.tech_factor(c.employee_id))
                 ELSE round(t.std_minutes * (0.85 + 0.40 * demo_src.u('du' || t.ticket_id || '-1')) * demo_src.tech_factor(c.employee_id)) END;
      arr := demo_txn.find_slot(c.employee_id,
               greatest(desired, t.entered_at, (c.hire_date + wh.work_start) AT TIME ZONE wh.tz), d1::int);
      IF best_arr IS NULL OR arr < best_arr THEN best_arr := arr; best_tech := c.employee_id; best_d1 := d1; END IF;
    END LOOP;
    -- 期末前排不進去的單留到下一期（未派工）
    IF demo_src.local_date(best_arr) > (SELECT period_end FROM demo_src.company) THEN
      UPDATE demo_txn.ticket SET status = '未派工' WHERE ticket_id = t.ticket_id;
      CONTINUE;
    END IF;
    INSERT INTO demo_txn.visit (visit_id, ticket_id, seq, technician_id, arrive_at, finish_at, outcome)
    VALUES ('VS-' || substr(t.ticket_id, 4) || '-1', t.ticket_id, 1, best_tech, best_arr, best_arr + make_interval(mins => best_d1),
            CASE WHEN ret THEN '待料' ELSE '完工' END);
    UPDATE demo_txn.ticket SET status = CASE WHEN ret THEN '待料' ELSE '完工' END WHERE ticket_id = t.ticket_id;
    IF ret THEN
      d2 := round(t.std_minutes * (0.85 + 0.40 * demo_src.u('du' || t.ticket_id || '-2')) * demo_src.tech_factor(best_tech));
      a2 := demo_txn.find_slot(best_tech,
              greatest((lanque_add_business_days(demo_src.local_date(best_arr), demo_src.p('return_after_business_days')::int, demo_src.holidays(), '{}'::date[]) + wh.work_start) AT TIME ZONE wh.tz,
                       best_arr + make_interval(mins => best_d1) + travel), d2);
      IF demo_src.local_date(a2) <= (SELECT period_end FROM demo_src.company) THEN
        INSERT INTO demo_txn.visit (visit_id, ticket_id, seq, technician_id, arrive_at, finish_at, outcome)
        VALUES ('VS-' || substr(t.ticket_id, 4) || '-2', t.ticket_id, 2, best_tech, a2, a2 + make_interval(mins => d2), '完工');
        UPDATE demo_txn.ticket SET status = '完工' WHERE ticket_id = t.ticket_id;
      END IF;
    END IF;
  END LOOP;
END $$;

CALL demo_txn.gen_visits();

-- A2：大里站一筆陶俊言的到府被記到洪啟銘名下，和洪啟銘原有的一筆時段重疊
CREATE TEMP TABLE a2_pick ON COMMIT DROP AS
SELECT v5.visit_id AS moved, v4.visit_id AS other
FROM demo_txn.visit v5
JOIN demo_txn.visit v4 ON v4.technician_id = 'T04' AND v4.slot && v5.slot
WHERE v5.technician_id = 'T05' AND v5.arrive_at >= '2026-11-23 08:30+08' AND v5.outcome = '完工' AND v4.outcome = '完工'
  AND (SELECT count(*) FROM demo_txn.visit x WHERE x.technician_id = 'T04' AND x.slot && v5.slot) = 1
ORDER BY v5.arrive_at, v5.visit_id
LIMIT 1;
UPDATE demo_txn.visit SET technician_id = 'T04' WHERE visit_id = (SELECT moved FROM a2_pick);
