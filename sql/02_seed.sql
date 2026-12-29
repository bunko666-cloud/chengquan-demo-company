-- 主檔、日曆、規則、參數、期初，以及共用的小函式
INSERT INTO demo_src.company VALUES ('CQ','澄泉居家服務股份有限公司','冷氣與家電到府安裝、維修、保養、清洗','臺中市','TWD','2026-10-01','2026-12-31');
INSERT INTO demo_src.work_hours VALUES (1,'08:30','17:30','12:00','13:00','Asia/Taipei','17:45');

INSERT INTO demo_src.gen_param VALUES
 ('seed',NULL,'chengquan-2026q4','偽隨機種子'),
 ('tickets_business_day',15,NULL,'營業日每天的報修單基數'),
 ('tickets_other_day',4,NULL,'非營業日每天的報修單基數'),
 ('ticket_noise',2,NULL,'每天張數的浮動 ±'),
 ('contract_share',0.25,NULL,'合約客戶報修的比例'),
 ('callcenter_share',0.60,NULL,'散客報修經由外包客服中心的比例'),
 ('travel_minutes',40,NULL,'兩筆到府之間的車程'),
 ('return_after_business_days',2,NULL,'等料後第幾個營業日回訪'),
 ('diagnose_minutes',40,NULL,'第一次到府判定要等料的工時'),
 ('household_count',900,NULL,'散客戶數'),
 ('callcenter_file_time',NULL,'18:30','外包客服中心每天傳檔匯入的時間');

INSERT INTO demo_src.audit_param VALUES
 ('mad_threshold',3.5,'營業日每日報修數的修正 z 分數門檻（heixiong_outliers_mad）'),
 ('newbie_alpha',0.05,'新進技師工時檢定的顯著水準（heixiong_mann_whitney）'),
 ('penalty_per_breach',800,'合約客戶每張超時扣款');

INSERT INTO demo_src.holiday_name VALUES
 ('2026-10-09','國慶日補假'), ('2026-10-10','國慶日'), ('2026-10-26','臺灣光復暨金門古寧頭大捷紀念日補假'), ('2026-12-25','行憲紀念日');

-- 假日與營業日交給藍鵲：lanque_tw_holidays、lanque_is_business_day
INSERT INTO demo_src.calendar_day
SELECT d::date, extract(isodow FROM d) IN (6,7), d::date = ANY (lanque_tw_holidays(2026)),
       lanque_is_business_day(d::date, lanque_tw_holidays(2026), lanque_tw_makeup_days(2026)), h.name
FROM generate_series('2026-10-01'::date, '2026-12-31'::date, interval '1 day') d
LEFT JOIN demo_src.holiday_name h ON h.day = d::date;

INSERT INTO demo_src.legacy_holiday VALUES
 ('2026-10-09','舊系統行事曆：國慶日補假'), ('2026-10-10','舊系統行事曆：國慶日');

INSERT INTO demo_src.region VALUES
 ('R1','市區站','西屯、南屯',0.40), ('R2','大里站','大里、太平',0.25), ('R3','豐原站','豐原、潭子',0.35);

INSERT INTO demo_src.employee VALUES
 ('E01','葉承澔','調度','調度主管',NULL,false,'2019-03-01',58000),
 ('E02','簡于婕','客服','客服專員',NULL,false,'2022-07-01',38000),
 ('E03','宋懷安','零件倉','零件倉管',NULL,false,'2021-05-01',40000),
 ('E04','唐筱涵','財務','財務主管',NULL,false,'2020-02-01',62000),
 ('E05','馮立翔','財務','會計',NULL,false,'2023-09-01',42000),
 ('E06','程以恩','業務','客戶經理',NULL,false,'2021-11-01',50000),
 ('E07','段沛妤','調度','新進調度員',NULL,false,'2026-10-19',34000),
 ('T01','盧振邦','技術','技術主管','R1',true,'2018-06-01',62000),
 ('T02','蕭定宇','技術','技師','R1',true,'2022-04-01',48000),
 ('T03','甘睿哲','技術','技師','R1',true,'2026-10-12',38000),
 ('T04','洪啟銘','技術','技師','R2',true,'2020-08-01',50000),
 ('T05','陶俊言','技術','技師','R2',true,'2023-03-01',46000),
 ('T06','姚子朋','技術','技師','R3',true,'2019-10-01',52000),
 ('T07','翁世豪','技術','技師','R3',true,'2021-01-01',49000),
 ('T08','尤政翰','技術','技師','R3',true,'2022-09-01',47000);

INSERT INTO demo_src.gen_tech_factor VALUES
 ('T01',0.95),('T02',1.00),('T03',1.20),('T04',1.00),('T05',1.00),('T06',0.95),('T07',1.00),('T08',1.05);

INSERT INTO demo_src.technician_leave VALUES ('T08','2026-12-01','2026-12-04','家中有事請假四天');

INSERT INTO demo_src.sla_policy VALUES
 ('A','大樓物業：到府 240 營業分鐘',240,800),
 ('B','商辦與店面：到府 480 營業分鐘',480,800),
 ('H','散客內部目標：到府 960 營業分鐘，不扣款',960,0);

INSERT INTO demo_src.customer VALUES
 ('C01','恆碩物業管理股份有限公司','CONTRACT','R2','大里'),
 ('C02','文心晴苑管理委員會','CONTRACT','R1','南屯'),
 ('C03','好食光餐飲有限公司','CONTRACT','R3','豐原'),
 ('C04','安和診所','CONTRACT','R1','西屯'),
 ('C05','中港共享辦公股份有限公司','CONTRACT','R1','西屯'),
 ('C06','樂學補習班','CONTRACT','R3','潭子');

INSERT INTO demo_src.contract VALUES
 ('K01','C01','A',0.10,30,'2025-01-01',0.22),
 ('K02','C02','A',0.10,30,'2025-07-01',0.18),
 ('K03','C03','B',0.08,30,'2024-11-01',0.22),
 ('K04','C04','B',0.08,30,'2025-03-01',0.12),
 ('K05','C05','B',0.08,30,'2026-01-01',0.14),
 ('K06','C06','B',0.08,30,'2025-09-01',0.12);

INSERT INTO demo_src.gen_demand_event VALUES ('C03','2026-12-01','2026-12-03',4,'REP','好食光各分店冷氣陸續故障，連三天每天多 4 張報修');

INSERT INTO demo_src.service_type VALUES
 ('INS','安裝',150,2800,0.10,0.00,1),
 ('REP','維修',90,1200,0.45,0.55,2),
 ('MNT','保養',60,900,0.25,0.35,3),
 ('CLN','清洗',120,1800,0.20,0.10,4);

INSERT INTO demo_src.supplier VALUES
 ('S01','中部冷媒行',30), ('S02','永昇電子零件',30), ('S03','大雅機電材料',30);

INSERT INTO demo_src.part VALUES
 ('P-R32','R32 冷媒','公斤',380,650,'S01'),
 ('P-R410A','R410A 冷媒','公斤',420,700,'S01'),
 ('P-CAP','啟動電容','個',120,350,'S02'),
 ('P-PCB','室內機控制板','片',2400,3900,'S02'),
 ('P-THM','溫度感測器','個',260,550,'S02'),
 ('P-REM','遙控器','個',450,800,'S02'),
 ('P-FANM','室內風扇馬達','個',1650,2700,'S03'),
 ('P-CMP','壓縮機','台',9800,14500,'S03'),
 ('P-BRK','室外機安裝支架','組',650,1100,'S03'),
 ('P-PIPE','銅管組','組',1100,1800,'S03'),
 ('P-DRN','排水管','公尺',35,80,'S03'),
 ('P-FLT','濾網','片',180,320,'S03');

INSERT INTO demo_src.service_part_rule VALUES
 ('INS','P-BRK',1), ('INS','P-PIPE',1), ('INS','P-R32',1), ('MNT','P-FLT',2);

INSERT INTO demo_src.repair_part_pool VALUES
 ('P-CAP',1,0.00,0.30,false), ('P-R32',2,0.30,0.48,false), ('P-R410A',2,0.48,0.55,false),
 ('P-THM',1,0.55,0.67,false), ('P-DRN',3,0.67,0.77,false), ('P-REM',1,0.77,0.82,false),
 ('P-FANM',1,0.82,0.92,true), ('P-PCB',1,0.92,0.98,true), ('P-CMP',1,0.98,1.00,true);

INSERT INTO demo_src.stock_move_kind VALUES ('期初',1), ('收料',1), ('領用',-1);

INSERT INTO demo_src.account VALUES
 ('1101','現金及銀行存款','D'), ('1131','應收帳款','D'), ('1231','零件存貨','D'),
 ('2101','應付帳款','C'), ('2201','應付薪資','C'), ('3101','股本及保留盈餘','C'),
 ('4101','服務收入','C'), ('4111','零件收入','C'), ('4191','合約超時扣款','D'),
 ('5101','零件成本','D'), ('6101','薪資費用','D');

INSERT INTO demo_src.invoice_line_kind VALUES ('LABOR','4101',1), ('PART','4111',1), ('PENALTY','4191',-1);

INSERT INTO demo_src.opening_stock VALUES
 ('P-R32',60,380,'2026-09-21'), ('P-R410A',20,420,'2026-09-21'), ('P-CAP',60,120,'2026-09-14'),
 ('P-PCB',8,2400,'2026-09-14'), ('P-THM',24,260,'2026-09-14'), ('P-REM',12,450,'2026-09-07'),
 ('P-FANM',12,1650,'2026-09-21'), ('P-CMP',3,9800,'2026-06-15'), ('P-BRK',30,650,'2026-09-21'),
 ('P-PIPE',30,1100,'2026-09-21'), ('P-DRN',150,35,'2026-08-31'), ('P-FLT',160,180,'2026-09-21');

INSERT INTO demo_src.opening_ar VALUES
 ('INV-C-0930-C01','C01',48600,'2026-10-30'), ('INV-C-0930-C02','C02',39200,'2026-10-30'),
 ('INV-C-0930-C03','C03',51800,'2026-10-30'), ('INV-C-0930-C04','C04',22400,'2026-10-30'),
 ('INV-C-0930-C05','C05',27600,'2026-10-30'), ('INV-C-0930-C06','C06',20100,'2026-10-30');
INSERT INTO demo_src.opening_ap VALUES
 ('AP-S01-0921','S01',30400,'2026-10-21'), ('AP-S02-0921','S02',28300,'2026-10-21'), ('AP-S03-0928','S03',41700,'2026-10-28');

-- 期初總帳：現金、應收、存貨、應付、應付薪資（9 月薪資 10 月發放），差額為權益
INSERT INTO demo_src.opening_gl
SELECT acct, bal FROM (VALUES
 ('1101', 1500000::numeric),
 ('1131', (SELECT sum(amount) FROM demo_src.opening_ar)),
 ('1231', (SELECT sum(qty * unit_cost) FROM demo_src.opening_stock)),
 ('2101', -(SELECT sum(amount) FROM demo_src.opening_ap)),
 ('2201', -(SELECT sum(monthly_salary) FROM demo_src.employee WHERE hire_date <= '2026-09-01'))) v(acct, bal);
INSERT INTO demo_src.opening_gl SELECT '3101', -sum(balance) FROM demo_src.opening_gl;

-- ===== 共用小函式 =====
-- 0 到 1 之間的固定偽隨機值
CREATE FUNCTION demo_src.u(k text) RETURNS numeric LANGUAGE sql STABLE AS $$
  SELECT ((hashtextextended(k || ':' || (SELECT text_value FROM demo_src.gen_param WHERE param_name = 'seed'), 0) & 2147483647)::numeric / 2147483648)
$$;
CREATE FUNCTION demo_src.p(name text) RETURNS numeric LANGUAGE sql STABLE AS $$
  SELECT num_value FROM demo_src.gen_param WHERE param_name = name
$$;
-- 期間內的假日，加上下一年的假日（只用來判斷排程是否超出期間）
CREATE FUNCTION demo_src.holidays() RETURNS date[] LANGUAGE sql STABLE AS $$
  SELECT array_agg(day ORDER BY day) FROM (SELECT day FROM demo_src.calendar_day WHERE is_holiday UNION SELECT unnest(lanque_tw_holidays(2027))) h
$$;
CREATE FUNCTION demo_src.legacy_holidays() RETURNS date[] LANGUAGE sql STABLE AS $$
  SELECT coalesce(array_agg(day ORDER BY day), '{}') FROM demo_src.legacy_holiday
$$;
-- 營業時間加分鐘（藍鵲）
CREATE FUNCTION demo_src.wm_add(ts timestamptz, mins numeric) RETURNS timestamptz LANGUAGE sql STABLE AS $$
  SELECT lanque_sla_add_minutes(ts, mins::float8, w.work_start, w.work_end, w.lunch_start, w.lunch_end, demo_src.holidays(), '{}'::date[], w.tz)
  FROM demo_src.work_hours w
$$;
-- 兩個時間點之間的營業分鐘（藍鵲）
CREATE FUNCTION demo_src.wm_between(a timestamptz, b timestamptz, hol date[] DEFAULT NULL) RETURNS numeric LANGUAGE sql STABLE AS $$
  SELECT lanque_sla_minutes(a, b, w.work_start, w.work_end, w.lunch_start, w.lunch_end, coalesce(hol, demo_src.holidays()), '{}'::date[], w.tz)::numeric
  FROM demo_src.work_hours w
$$;
-- 落在非營業時間就推到下一個營業時間起點
CREATE FUNCTION demo_src.norm(ts timestamptz) RETURNS timestamptz LANGUAGE sql STABLE AS $$
  SELECT demo_src.wm_add(ts, 1) - interval '1 minute'
$$;
-- 某天 17:30 之後的下一個營業時間起點
CREATE FUNCTION demo_src.next_morning(d date) RETURNS timestamptz LANGUAGE sql STABLE AS $$
  SELECT demo_src.norm(((d + w.work_end) AT TIME ZONE w.tz)) FROM demo_src.work_hours w
$$;
CREATE FUNCTION demo_src.local_time(ts timestamptz) RETURNS time LANGUAGE sql STABLE AS $$
  SELECT (ts AT TIME ZONE w.tz)::time FROM demo_src.work_hours w
$$;
CREATE FUNCTION demo_src.local_date(ts timestamptz) RETURNS date LANGUAGE sql STABLE AS $$
  SELECT (ts AT TIME ZONE w.tz)::date FROM demo_src.work_hours w
$$;
-- 遇非營業日順延到下一個營業日
CREATE FUNCTION demo_src.roll_forward(d date) RETURNS date LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN lanque_is_business_day(d, lanque_tw_holidays(extract(year FROM d)::int), lanque_tw_makeup_days(extract(year FROM d)::int)) THEN d
              ELSE lanque_next_business_day(d, lanque_tw_holidays(extract(year FROM d)::int), lanque_tw_makeup_days(extract(year FROM d)::int)) END
$$;
-- 遇非營業日提前到前一個營業日
CREATE FUNCTION demo_src.roll_back(d date) RETURNS date LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN lanque_is_business_day(d, lanque_tw_holidays(extract(year FROM d)::int), lanque_tw_makeup_days(extract(year FROM d)::int)) THEN d
              ELSE lanque_add_business_days(d, -1, lanque_tw_holidays(extract(year FROM d)::int), lanque_tw_makeup_days(extract(year FROM d)::int)) END
$$;
