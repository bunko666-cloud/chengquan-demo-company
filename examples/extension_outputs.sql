-- examples/extension_outputs.sql 各擴充的實際輸出
\pset footer off
SELECT '== 擴充版本', string_agg(extname || ' ' || extversion, ', ' ORDER BY extname) FROM pg_extension WHERE extname IN ('lanque','chifusongshu','shihu','heixiong');
SELECT '== 藍鵲 假日', h.day, h.name FROM demo_src.calendar_day c JOIN demo_src.holiday_name h ON h.day = c.day ORDER BY h.day;
SELECT '== 藍鵲 營業日數', count(*) FROM demo_src.calendar_day WHERE is_business_day;
SELECT '== 石虎 各等級到府分鐘', * FROM demo_if.v_ext_sla_stats ORDER BY tier;
SELECT '== 石虎 各站每日完工件數摘要', * FROM demo_if.v_ext_region_daily_stats ORDER BY 1;
SELECT '== 台灣黑熊 營業日每日報修數離群日', * FROM demo_if.v_ext_ticket_outlier_day;
SELECT '== 台灣黑熊 新進技師工時比', * FROM demo_if.v_ext_newbie_effort;
SELECT '== 台灣黑熊 報修數與散客平均到府分鐘', * FROM demo_if.v_ext_load_response;
SELECT '== 赤腹松鼠 營業日沒有日報的日子', * FROM demo_if.v_ext_missing_report ORDER BY region_id, day;
SELECT '== 赤腹松鼠 12 月第一週切片', region_id, visits_done_1130_1204, as_jsonb FROM demo_if.v_ext_week49_slice ORDER BY region_id;
SELECT '== 赤腹松鼠 直轉橫 DDL', * FROM demo_if.v_ext_pivot_ddl;
SELECT '== 藍鵲 技師時段重疊', technician_id, day, raw_seconds, merged_seconds, raw_seconds - merged_seconds AS overlap_seconds FROM demo_if.v_tech_day_ranges WHERE raw_seconds > merged_seconds ORDER BY technician_id, day;
SELECT '== 共用指標', * FROM demo_if.v_period_metrics;
SELECT '== 總覽', * FROM demo_check.v_company_overview;
