-- 1343: anon is refused on admin_users and driver_obligations, and the refusal names the table.
--
-- The control runs before the refusal, per table, because a refusal proves nothing until the same
-- call has been shown to succeed: a role that cannot read the table for some other reason (no schema
-- USAGE, a wrong name, a missing role) is refused in exactly the same shape as one whose privilege
-- was revoked.
--
-- THE CONTROL IS ROLLED BACK BEFORE THE STATE IS CHECKED. It has to be: the control works by
-- granting SELECT to anon, and a grant that survived would mask the very state this file is here to
-- check, so a run against a database where the migration never ran would pass. The control therefore
-- raises a sentinel inside its own subtransaction, which rolls the grant back, and the checks that
-- follow read the state the migration left. Measured, not assumed: with the control's grant left in
-- place the file passed against a database that still granted anon SELECT.
--
-- The grants this file makes are inside one transaction that rolls back at the end. It writes nothing
-- to any table.
--
-- WHAT IT DOES NOT PROVE. That the migration's own postcheck can fail - that is the migration's
-- assertion, and it is proved by running the migration against a fixture that still grants anon
-- SELECT, not by this file.

BEGIN;

DO $t$
DECLARE
  v_msg text;
  v_ok boolean;
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['admin_users','driver_obligations'] LOOP

    -- 1. the control: with SELECT granted, the call anon is about to be refused for must succeed.
    --    The grant is made inside a subtransaction that is rolled back by the sentinel below.
    v_ok := false;
    BEGIN
      EXECUTE format('GRANT SELECT ON public.%I TO anon', t);
      SET LOCAL ROLE anon;
      EXECUTE format('SELECT 1 FROM public.%I LIMIT 1', t);
      RESET ROLE;
      v_ok := true;
      RAISE EXCEPTION 'control finished, roll the grant back' USING ERRCODE = 'P0134';
    EXCEPTION
      WHEN SQLSTATE 'P0134' THEN
        NULL;
      WHEN OTHERS THEN
        RESET ROLE;
        RAISE EXCEPTION '1343: the control for % failed - anon cannot read it even with SELECT granted (%), so a refusal below would prove nothing', t, SQLERRM;
    END;
    IF NOT v_ok THEN
      RAISE EXCEPTION '1343: the control for % did not run', t;
    END IF;

    -- 2. the state the migration leaves: anon holds no SELECT. This is the assertion that fails on a
    --    database where the revoke did not happen, which is what makes the file worth running.
    IF has_table_privilege('anon', 'public.' || t, 'SELECT') THEN
      RAISE EXCEPTION '1343: anon still holds SELECT on %', t;
    END IF;

    -- 3. the refusal itself, and its message has to name the table.
    v_ok := false;
    v_msg := '';
    BEGIN
      SET LOCAL ROLE anon;
      EXECUTE format('SELECT 1 FROM public.%I LIMIT 1', t);
      RESET ROLE;
    EXCEPTION WHEN insufficient_privilege THEN
      v_ok := true;
      v_msg := SQLERRM;
      RESET ROLE;
    END;
    IF NOT v_ok THEN
      RAISE EXCEPTION '1343: anon can still read %', t;
    END IF;
    IF v_msg NOT LIKE '%' || t || '%' THEN
      RAISE EXCEPTION '1343: the read of % was refused for another reason: %', t, v_msg;
    END IF;

  END LOOP;
  RAISE NOTICE '1343: anon refused on both tables, each after a control showing it could read them';
END
$t$;

ROLLBACK;
