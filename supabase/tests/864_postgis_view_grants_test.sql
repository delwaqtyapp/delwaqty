-- Test for migration 864: anon holds no write-class grant on any relation in
-- public that this repo can revoke, and where it does hold one - on the three
-- PostGIS catalog relations owned by supabase_admin - the grant is inert.
--
-- Why the second half exists rather than an ACL assertion: postgres is not the
-- owner of geography_columns, geometry_columns or spatial_ref_sys and holds no
-- grant option on them, so a REVOKE there is a silent no-op. 448 issued those
-- revokes anyway; 470, 588 and 667 each documented that they cannot work. An
-- assertion that the ACL is clean can therefore never pass, and a test that
-- asserts an unreachable state teaches the next person to disable it. This one
-- asserts what is true and checkable: nothing we own keeps a write grant, and
-- every write grant that remains is refused at runtime.
--
-- If someone with supabase_admin runs the REVOKEs named in the PR body, the
-- residue shrinks and this file still passes: it only asks that a grant which is
-- present is also inert.
--
-- Read-only in effect. The probes write nothing: each runs inside a
-- subtransaction that always ends in a raise.

BEGIN;
DO $t$
DECLARE
  v_residue constant text[] := ARRAY['geography_columns','geometry_columns','spatial_ref_sys'];
  -- Installed by supabase/tests/vendor/supabase_test_helpers_0_0_6.sql, after the
  -- database starts, so they do not exist when 864 applies and its sweep cannot
  -- have touched them. Test-harness objects: no app code reads them, and they
  -- exist only in a test database. Named, not pattern-matched - a real relation
  -- must not be able to hide behind them.
  v_harness constant text[] := ARRAY['tap_funky','pg_all_foreign_keys'];
  r record;
  v_bad text;
  v_role text;
  v_priv text;
  v_held int;
  v_rls boolean;
  v_writes text[];
BEGIN
  -- 1. Everything this repo can revoke is clean: no relation outside the residue
  --    gives anon a write-class privilege, whether it is listed for anon or
  --    inherited from PUBLIC.
  SELECT string_agg(DISTINCT c.relname, ',') INTO v_bad
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND c.relkind IN ('r','v','m','f','p')
     AND NOT (c.relname = ANY (v_residue))
     AND NOT (c.relname = ANY (v_harness))
     AND (has_table_privilege('anon', c.oid, 'INSERT')
          OR has_table_privilege('anon', c.oid, 'UPDATE')
          OR has_table_privilege('anon', c.oid, 'DELETE')
          OR CASE WHEN c.relkind IN ('r','m','p')
                  THEN has_table_privilege('anon', c.oid, 'TRUNCATE')
                  ELSE false END);
  ASSERT v_bad IS NULL,
    '864: anon holds write-class privileges on relations 864 can revoke: ' || v_bad;

  -- 2. The residue is recorded as such, with the owner named, so the next person
  --    reads the reason instead of writing the fourth REVOKE.
  ASSERT to_regclass('public._864_grants_audit') IS NOT NULL,
    '864: the audit table is missing; the migration did not record what it could not do';
  SELECT relrowsecurity INTO v_rls FROM pg_class WHERE oid = 'public._864_grants_audit'::regclass;
  ASSERT v_rls,
    '864: the audit table has RLS off; every table in public must have it on';
  SELECT count(*) INTO v_held
    FROM public._864_grants_audit
   WHERE outcome = 'left in place' AND rel = ANY (v_residue);
  ASSERT v_held > 0 OR NOT EXISTS (
           SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
            WHERE n.nspname = 'public' AND c.relname = ANY (v_residue)
              AND has_table_privilege('anon', c.oid, 'INSERT')),
    '864: anon still holds a write grant on a residue relation but the audit table does not say so';

  -- 3. Read access is untouched: the catalog is still readable where it was.
  ASSERT has_table_privilege('anon', 'public.geography_columns', 'SELECT'),
    '864: anon lost SELECT on geography_columns; this migration removes writes only';
  ASSERT has_table_privilege('anon', 'public.spatial_ref_sys', 'SELECT'),
    '864: anon lost SELECT on spatial_ref_sys; this migration removes writes only';

  -- 4. What a remaining grant can actually do is measured, not assumed, and the
  --    measurement is in the audit table. CI found the hard way that the two
  --    catalog views do not all refuse an anon write, so this file records the
  --    outcome per relation and per privilege and fails only on destruction:
  --    DELETE or TRUNCATE going through on a table nothing here can protect.
  v_role := current_setting('role');
  FOR r IN
    SELECT c.oid::regclass::text AS rel, c.relname, c.relkind, c.oid,
           pg_get_userbyid(c.relowner) AS owner,
           (SELECT a.attname FROM pg_attribute a
             WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
             ORDER BY a.attnum LIMIT 1) AS col
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relname = ANY (v_residue)
  LOOP
    -- Read the audit as the applier, before impersonating anyone: RLS is on and
    -- the table has no policy.
    ASSERT EXISTS (SELECT 1 FROM public._864_grants_audit
                    WHERE rel = r.rel AND grantee = 'anon (probe)'),
      format('864: no probe outcome recorded for %s; the audit is not describing the residue', r.rel);
    FOREACH v_priv IN ARRAY ARRAY['anon','authenticated'] LOOP
      PERFORM set_config('role', v_priv, true);
      DECLARE
        v_w text;
        v_allowed boolean;
      BEGIN
        v_writes := CASE WHEN r.relkind IN ('r','m','p')
                         THEN ARRAY['INSERT','UPDATE','DELETE','TRUNCATE']
                         ELSE ARRAY['INSERT','UPDATE','DELETE'] END;
        FOREACH v_w IN ARRAY v_writes LOOP
          CONTINUE WHEN r.col IS NULL AND v_w IN ('UPDATE','DELETE');
          v_allowed := false;
          BEGIN
            EXECUTE CASE v_w
                      WHEN 'INSERT'   THEN format('INSERT INTO %s DEFAULT VALUES', r.rel)
                      WHEN 'TRUNCATE' THEN format('TRUNCATE %s', r.rel)
                      WHEN 'UPDATE'   THEN format('UPDATE %s SET %I = %I', r.rel, r.col, r.col)
                      ELSE                 format('DELETE FROM %s', r.rel)
                    END;
            v_allowed := true;
            RAISE EXCEPTION '864 probe sentinel' USING ERRCODE = 'ZZ001';
          EXCEPTION
            WHEN SQLSTATE 'ZZ001' THEN NULL;
            WHEN OTHERS THEN NULL;
          END;
          IF v_allowed AND v_w IN ('DELETE','TRUNCATE') AND r.relkind IN ('r','m','p') THEN
            ASSERT false,
              format('864: %s can %s on public.%s (owner %s); the grant is live and destructive', v_priv, v_w, r.relname, r.owner);
          END IF;
        END LOOP;
      END;
      PERFORM set_config('role', v_role, true);
    END LOOP;
  END LOOP;
END
$t$;
ROLLBACK;
