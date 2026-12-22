-- Rollback for 1410: restore exactly the two default rows that migration changed - SELECT and UPDATE
-- on sequences to anon and authenticated, for postgres, in public and storage - and nothing else.
--
-- No BEGIN and no COMMIT: scripts/run_rollback.sh opens the transaction and this file must not end
-- it. Rolling this back re-opens the setval hole for every sequence postgres creates afterwards in
-- both schemas, which is the whole of what 1410 closes; roll back only with that said out loud.

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  GRANT SELECT, UPDATE ON SEQUENCES TO anon, authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA storage
  GRANT SELECT, UPDATE ON SEQUENCES TO anon, authenticated;
