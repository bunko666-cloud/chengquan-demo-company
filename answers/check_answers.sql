-- 埋設異常答案比對
\pset footer off
\echo '== 埋設異常比對 v_anomaly_match'
SELECT case_id, result, count(*) FROM demo_check.v_anomaly_match GROUP BY 1, 2 ORDER BY 1, 2;
SELECT case_id, target_id, result, note, detail FROM demo_check.v_anomaly_match ORDER BY 1, 2;
\echo '== 答案比對彙總 v_answer_summary'
SELECT * FROM demo_check.v_answer_summary;
