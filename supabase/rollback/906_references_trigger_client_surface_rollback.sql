-- Rollback for migration 906: restore the client REFERENCES/TRIGGER grants and
-- the default privilege that handed them out.
--
-- What 906 revoked, it revoked uniformly: both privileges, on every relation in
-- public and supabase_functions that the applier can act as owner for, from
-- anon and authenticated. So the rollback is the same set, re-granted to the
-- grantees that actually held them (measured before 906: authenticated only in
-- public, anon and authenticated in supabase_functions), plus the applier's
-- default ACL in public, which granted them to authenticated.
--
-- The pins are re-taken here for the same reason 906 took them: the pin hash
-- covers REFERENCES and TRIGGER (471), so putting the grants back moves it.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DO $grant$
DECLARE
  r       record;
  v_count int := 0;
BEGIN
  FOR r IN
    SELECT n.nspname AS schema, c.relname
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname IN ('public', 'supabase_functions')
       AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
       AND pg_has_role(c.relowner, 'MEMBER')
     ORDER BY 1, 2
  LOOP
    IF r.schema = 'public' THEN
      EXECUTE format('GRANT REFERENCES, TRIGGER ON TABLE %I.%I TO authenticated', r.schema, r.relname);
    ELSE
      EXECUTE format('GRANT REFERENCES, TRIGGER ON TABLE %I.%I TO anon, authenticated', r.schema, r.relname);
    END IF;
    v_count := v_count + 1;
  END LOOP;
  RAISE NOTICE '906 rollback: re-granted REFERENCES/TRIGGER on % relations', v_count;
END
$grant$;

DO $defaults$
BEGIN
  EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA public '
                 'GRANT REFERENCES, TRIGGER ON TABLES TO authenticated', current_user);
END
$defaults$;

DO $pin$
DECLARE
  r       record;
  v_live  text;
  v_moved text[] := '{}';
BEGIN
  FOR r IN SELECT table_name, pin FROM public.cashier_policy_pins ORDER BY table_name LOOP
    v_live := public._cashier_policy_set_md5(r.table_name);
    IF v_live IS DISTINCT FROM r.pin THEN
      UPDATE public.cashier_policy_pins SET pin = v_live, pinned_at = now()
       WHERE table_name = r.table_name;
      v_moved := v_moved || r.table_name;
    END IF;
  END LOOP;
  RAISE NOTICE '906 rollback: re-pinned %', coalesce(array_to_string(v_moved, ', '), '(none)');
END
$pin$;

DO $chk$
DECLARE
  v_public int;
  v_sf     int;
  v_def    int;
BEGIN
  SELECT count(*) INTO v_public
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND pg_has_role(c.relowner, 'MEMBER')
     AND EXISTS (
           SELECT 1 FROM aclexplode(c.relacl) p
             LEFT JOIN pg_roles g ON g.oid = p.grantee
            WHERE p.privilege_type IN ('REFERENCES', 'TRIGGER')
              AND g.rolname = 'authenticated');
  ASSERT v_public > 0, '906 rollback: no public relation got its authenticated grant back';

  SELECT count(*) INTO v_sf
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'supabase_functions'
     AND EXISTS (
           SELECT 1 FROM aclexplode(c.relacl) p
             LEFT JOIN pg_roles g ON g.oid = p.grantee
            WHERE p.privilege_type IN ('REFERENCES', 'TRIGGER')
              AND g.rolname = 'anon');
  ASSERT v_sf > 0, '906 rollback: no supabase_functions relation got its anon grant back';

  SELECT count(*) INTO v_def
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = current_user
     AND n.nspname = 'public'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname = 'authenticated';
  ASSERT v_def = 2,
    '906 rollback: the default ACL in public should grant REFERENCES and TRIGGER to authenticated again, found ' || v_def;

  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '906 rollback: a cashier policy pin drifted after the re-pin';
END
$chk$;
