-- Rollback for 565: drop exactly the indexes it created (ix565_* prefix).
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT schemaname, indexname FROM pg_indexes
            WHERE schemaname = 'public' AND indexname LIKE 'ix565\_%' LOOP
    EXECUTE format('DROP INDEX IF EXISTS %I.%I', r.schemaname, r.indexname);
  END LOOP;
END $$;
