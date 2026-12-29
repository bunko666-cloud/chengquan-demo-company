-- 答案比對 view。只在 ./build.sh --answers 時建立。
CREATE VIEW demo_check.v_anomaly_match AS
SELECT coalesce(t.case_id, f.case_id) AS case_id, coalesce(t.target_id, f.target_id) AS target_id,
       CASE WHEN t.target_id IS NOT NULL AND f.target_id IS NOT NULL THEN '找到' WHEN f.target_id IS NULL THEN '漏掉' ELSE '誤報' END AS result,
       t.note, f.detail
FROM demo_txn.anomaly_truth t FULL JOIN demo_check.v_audit_finding f ON f.case_id = t.case_id AND f.target_id = t.target_id;

-- 答案比對的彙總
CREATE VIEW demo_check.v_answer_summary AS
SELECT (SELECT count(*) FILTER (WHERE result = '找到') FROM demo_check.v_anomaly_match) AS planted_found,
       (SELECT count(*) FROM demo_txn.anomaly_truth) AS planted_total,
       (SELECT count(*) FILTER (WHERE result = '誤報') FROM demo_check.v_anomaly_match) AS unexpected_findings,
       (SELECT count(*) FILTER (WHERE result = '漏掉') FROM demo_check.v_anomaly_match) AS missed;
