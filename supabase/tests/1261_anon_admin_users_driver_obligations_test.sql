-- 1261: anon is refused on both tables, by name. Run as anon, not as the owner.
BEGIN;
DO $$
DECLARE v_msg text; v_refused boolean; t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['admin_users','driver_obligations'] LOOP
    IF has_table_privilege('anon', 'public.' || t, 'SELECT') THEN
      RAISE EXCEPTION '1261: anon still holds SELECT on %', t;
    END IF;
    v_refused := false; v_msg := '';
    BEGIN
      SET LOCAL ROLE anon;
      EXECUTE 'SELECT 1 FROM public.' || t || ' LIMIT 1';
      RESET ROLE;
    EXCEPTION WHEN insufficient_privilege THEN
      v_refused := true; v_msg := SQLERRM; RESET ROLE;
    END;
    IF NOT v_refused THEN RAISE EXCEPTION '1261: anon can still read %', t; END IF;
    IF v_msg NOT LIKE '%' || t || '%' THEN
      RAISE EXCEPTION '1261: the read of % was refused for another reason: %', t, v_msg;
    END IF;
  END LOOP;
  RAISE NOTICE '1261: anon refused on both tables';
END $$;
ROLLBACK;
