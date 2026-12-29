-- demo_src 與 demo_txn 各表的內容雜湊（依全部欄位排序後 md5），用來確認可重現
--
-- demo_txn.ext_result 另外輸出一行 ext_result_rounded：把結果 JSON 裡的浮點數四捨五入到 12 位有效數字後再算雜湊。
-- 原因：heixiong 的 Mann-Whitney p 值最後幾位會隨系統的 libm 版本不同而有約 1 ULP 的差異
-- （例如 Debian 13 與 Ubuntu 26.04 的 glibc），12 位有效數字以內的結果不受影響。
-- 時間戳記以 UTC 輸出，雜湊不受工作階段時區影響。
SET timezone = 'UTC';

CREATE FUNCTION pg_temp.round_sig(x numeric, sig int) RETURNS numeric LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN x = 0 THEN 0 ELSE round(x, sig - 1 - floor(log(abs(x)))::int) END
$$;

CREATE FUNCTION pg_temp.round_json_floats(j jsonb) RETURNS jsonb LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
  k text;
  v jsonb;
  out jsonb;
BEGIN
  CASE jsonb_typeof(j)
    WHEN 'object' THEN
      out := '{}'::jsonb;
      FOR k, v IN SELECT e.key, e.value FROM jsonb_each(j) e LOOP
        out := out || jsonb_build_object(k, pg_temp.round_json_floats(v));
      END LOOP;
      RETURN out;
    WHEN 'array' THEN
      SELECT coalesce(jsonb_agg(pg_temp.round_json_floats(e.value) ORDER BY e.ord), '[]'::jsonb) INTO out
      FROM jsonb_array_elements(j) WITH ORDINALITY AS e(value, ord);
      RETURN out;
    WHEN 'number' THEN
      IF j::text ~ '[.eE]' THEN
        RETURN to_jsonb(pg_temp.round_sig((j::text)::numeric, 12));
      END IF;
      RETURN j;
    ELSE
      RETURN j;
  END CASE;
END $$;

SELECT format('SELECT %L || ''|'' || count(*) || ''|'' || coalesce(md5(string_agg(t::text, E''\n'' ORDER BY t::text)), '''') FROM %I.%I t', table_schema || '.' || table_name, table_schema, table_name)
FROM information_schema.tables
WHERE table_schema IN ('demo_src','demo_txn') AND table_type = 'BASE TABLE'
ORDER BY table_schema, table_name
\gexec

SELECT 'demo_txn.ext_result_rounded|' || count(*) || '|' || coalesce(md5(string_agg(r::text, E'\n' ORDER BY r::text)), '')
FROM (SELECT result_key, extension, func, input_md5, pg_temp.round_json_floats(result) AS result FROM demo_txn.ext_result) r;
