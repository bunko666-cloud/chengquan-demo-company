-- demo_src 與 demo_txn 各表的內容雜湊（依全部欄位排序後 md5），用來確認可重現
SELECT format('SELECT %L || ''|'' || count(*) || ''|'' || coalesce(md5(string_agg(t::text, E''\n'' ORDER BY t::text)), '''') FROM %I.%I t', table_schema || '.' || table_name, table_schema, table_name)
FROM information_schema.tables
WHERE table_schema IN ('demo_src','demo_txn') AND table_type = 'BASE TABLE'
ORDER BY table_schema, table_name
\gexec
