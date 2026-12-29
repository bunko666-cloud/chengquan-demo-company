-- 埋設異常答案（answer key）。想先自己探索的話，可以先不要載入。
-- 只在 ./build.sh --answers 時執行。
INSERT INTO demo_txn.anomaly_truth VALUES
 ('A1','舊行事曆誤判超時','ticket','TK-1023-901','lanque_sla_breach_minutes 對照 legacy_sla_result','跨 10/26 補假，舊系統把補假當上班日'),
 ('A1','舊行事曆誤判超時','ticket','TK-1224-901','lanque_sla_breach_minutes 對照 legacy_sla_result','跨 12/25 行憲紀念日，舊系統把假日當上班日'),
 ('A1','舊行事曆誤判超時','ticket','TK-1224-902','lanque_sla_breach_minutes 對照 legacy_sla_result','跨 12/25 行憲紀念日，舊系統把假日當上班日'),
 ('A4','日報漏傳','daily_report','R3:2026-11-18','cfs_align_agg + cfs_to_jsonb 對照營業日遮罩；shihu_null_count','豐原站平板同步失敗'),
 ('A4','日報漏傳','daily_report','R3:2026-11-19','cfs_align_agg + cfs_to_jsonb 對照營業日遮罩；shihu_null_count','豐原站平板同步失敗'),
 ('A4','日報漏傳','daily_report','R3:2026-11-20','cfs_align_agg + cfs_to_jsonb 對照營業日遮罩；shihu_null_count','豐原站平板同步失敗');
INSERT INTO demo_txn.anomaly_truth
SELECT 'A3','重複匯入','ticket', ticket_id, 'heixiong_outliers_mad（營業日每日報修數）＋重複鍵', '11/10 晚上把 CC-1108、CC-1109、CC-1110 三個檔案重新匯入'
FROM demo_txn.ticket WHERE import_batch IN ('CC-1108','CC-1109','CC-1110') AND entered_at = '2026-11-10 18:52+08';
-- A2 的兩筆到府：同一位技師、時段互相重疊的到府（資料中只有這一組）
INSERT INTO demo_txn.anomaly_truth
SELECT 'A2','重複派工','visit', v.visit_id, 'lanque_range_merge + lanque_range_overlap_seconds', '陶俊言的到府被記到洪啟銘名下，與洪啟銘原有的到府重疊'
FROM demo_txn.visit v
WHERE EXISTS (SELECT 1 FROM demo_txn.visit o WHERE o.technician_id = v.technician_id AND o.visit_id <> v.visit_id AND o.slot && v.slot);
