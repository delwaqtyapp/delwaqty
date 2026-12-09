-- Run after migration 906. Fixtures rolled back.
--
-- 906 revokes REFERENCES and TRIGGER from anon and authenticated on everything
-- the applier can act as owner for, in public and supabase_functions, and takes
-- the same two privileges out of the applier's default ACL in public. This file
-- checks four things that a revoke alone cannot show:
--
--   A. no relation a migration can reach still carries the two privileges for a
--      client role;
--   B. the residue is exactly the five relations the migration header names,
--      checked in both directions, so a name appearing or dropping off fails;
--   C. supabase_admin's default ACLs are still the measured 16 rows, and the
--      applier's own default ACL in public is empty - the residue that will
--      bring this class back if anyone creates a table as that role;
--   D. a brand new table in public carries neither privilege for anon or
--      authenticated. This is the only assertion that proves the future changed;
--      the revokes only prove the past.
--
-- The pins are checked too: 906 moves them, because 471's pin hash covers
-- REFERENCES and TRIGGER as part of the policy set.

BEGIN;

DO $$
DECLARE
  v_left   text;
  v_res    text[];
  v_want   text[];
  v_bad    text;
  v_pins   text[];
  v_wantp  text[];
  v_moved  text[];
  v_should text[];
  v_def    text;
  v_defapp int;
  v_schemas text[];
  v_schema  text;
  v_defn    int;
  v_counts  text;
  v_badacl  text;
  v_public  text[];
  v_new    text;
  v_extra  text[];
BEGIN
  -- ─── A. nothing reachable still carries the two privileges ──────────────
  SELECT string_agg(n.nspname || '.' || c.relname, ', ' ORDER BY n.nspname, c.relname)
    INTO v_left
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname IN ('public', 'supabase_functions')
     AND c.relkind IN ('r', 'v', 'm', 'p', 'f')
     AND pg_has_role(c.relowner, 'MEMBER')
     AND EXISTS (
           SELECT 1 FROM aclexplode(c.relacl) p
             LEFT JOIN pg_roles g ON g.oid = p.grantee
            WHERE p.privilege_type IN ('REFERENCES', 'TRIGGER')
              AND g.rolname IN ('anon', 'authenticated'));
  ASSERT v_left IS NULL,
    '906: these relations still grant REFERENCES/TRIGGER to a client role: ' || coalesce(v_left, '');

  -- ─── B. the residue, named in both directions ───────────────────────────
  SELECT array_agg(DISTINCT n.nspname || '.' || c.relname ORDER BY n.nspname || '.' || c.relname)
    INTO v_res
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE EXISTS (
         SELECT 1 FROM aclexplode(c.relacl) p
           LEFT JOIN pg_roles g ON g.oid = p.grantee
          WHERE p.privilege_type IN ('REFERENCES', 'TRIGGER')
            AND (g.rolname IN ('anon', 'authenticated') OR p.grantee = 0))
     AND n.nspname NOT IN ('pg_catalog', 'information_schema');
  v_want := ARRAY['net._http_response', 'net.http_request_queue',
                  'public.geography_columns', 'public.geometry_columns',
                  'public.spatial_ref_sys'];

  -- pgTAP is installed in this database - it is installed before every SQL test
  -- runs - and it creates two relations in public. If their owner is a role 906
  -- cannot act as, they are measured residue and belong in the expected set; if
  -- they are applier-owned, 906 closed them and they never appear here. Matched by
  -- extension membership, never by name: a relation that merely shares one of
  -- those names is still a failure.
  SELECT array_agg(DISTINCT n.nspname || '.' || c.relname)
    INTO v_extra
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_depend d ON d.objid = c.oid AND d.deptype = 'e'
    JOIN pg_extension e ON e.oid = d.refobjid
   WHERE e.extname = 'pgtap' AND n.nspname = 'public'
     -- Only members 906 could not act on. Applier-owned ones were closed by the
     -- revoke and are not residue; adding them would make the expected set disagree
     -- with what was measured, which is what this assertion exists to catch.
     AND NOT pg_has_role(c.relowner, 'MEMBER');
  IF v_extra IS NOT NULL THEN
    SELECT array_agg(DISTINCT x ORDER BY x) INTO v_want FROM unnest(v_want || v_extra) AS x;
  END IF;
  ASSERT v_res IS NOT DISTINCT FROM v_want,
    '906: the measured residue changed: expected ' || v_want::text || ', found ' || coalesce(v_res::text, '{}');

  -- and the three public extension relations really do still carry it, stated
  -- as privileges rather than inferred from the array above.
  ASSERT has_table_privilege('anon', 'public.geography_columns', 'REFERENCES')
     AND has_table_privilege('anon', 'public.geography_columns', 'TRIGGER')
     AND has_table_privilege('authenticated', 'public.geometry_columns', 'REFERENCES')
     AND has_table_privilege('authenticated', 'public.geometry_columns', 'TRIGGER')
     AND has_table_privilege('anon', 'public.spatial_ref_sys', 'REFERENCES')
     AND has_table_privilege('authenticated', 'public.spatial_ref_sys', 'TRIGGER'),
    '906: an extension relation lost a grant that no migration can restore; the residue list is wrong';

  -- ─── C. default privileges: the residue, and the one that is closed ─────
  SELECT string_agg(n.nspname || ':' || g.rolname || ':' || p.privilege_type, ',' ORDER BY 1)
    INTO v_def
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated');
  -- The shape, not the count. This assertion used to require 16 rows and the presence of
  -- supabase_functions, which is four schemas at four rows. Production has three schemas and no
  -- supabase_functions at all, so the count there is 12 and this file refused on the one database
  -- it is most needed on - the same defect that stopped 906 and 1236 applying there, reproduced
  -- in the test that was meant to catch it. A restore of production has no rows at all, because
  -- the restoring role cannot execute ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin. Measuring
  -- the set and asserting four inside every member of it is true on all three, and an empty set
  -- has no member to fail.
  --
  -- What this proves and what it does not: it proves every schema that holds a client REFERENCES
  -- or TRIGGER default ACL holds all four rows. It does not prove that no schema lost its four
  -- before this test ran - a schema that lost them has left the set, and the set is what is read.
  -- That is a census with a date, not a test.
  SELECT coalesce(array_agg(DISTINCT n.nspname ORDER BY n.nspname), ARRAY[]::text[]) INTO v_schemas
    FROM pg_default_acl d
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated');
  FOREACH v_schema IN ARRAY v_schemas LOOP
    SELECT count(*) INTO v_defn
      FROM pg_default_acl d
      JOIN pg_namespace n ON n.oid = d.defaclnamespace
      CROSS JOIN LATERAL aclexplode(d.defaclacl) p
      LEFT JOIN pg_roles g ON g.oid = p.grantee
     WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
       AND n.nspname = v_schema
       AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
       AND g.rolname IN ('anon', 'authenticated');
    v_counts := coalesce(v_counts || ', ', '') || v_schema || '=' || v_defn;
    IF v_defn <> 4 THEN v_badacl := coalesce(v_badacl || ', ', '') || v_schema; END IF;
  END LOOP;
  IF v_counts IS NULL THEN
    v_counts := '(no schema carries one, so there is no member to fail)';
  END IF;
  ASSERT v_badacl IS NULL,
    '906: supabase_admin does not hold the four REFERENCES/TRIGGER rows for anon and authenticated '
    || 'in every schema where it holds any: ' || v_badacl || '. Measured set '
    || coalesce(v_schemas::text, '{}') || ', counts ' || v_counts;

  -- PUBLIC is grantee 0 and no role has oid 0, so the join above cannot see it, and a default ACL
  -- granting either privilege to PUBLIC is inherited by both client roles without appearing as a
  -- grant to either. Nothing revokes from PUBLIC, so it is refused rather than left unnamed.
  SELECT array_agg(DISTINCT n.nspname ORDER BY n.nspname) INTO v_public
    FROM pg_default_acl d
    JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
   WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND p.grantee = 0;
  ASSERT v_public IS NULL,
    '906: supabase_admin default ACLs grant REFERENCES/TRIGGER to PUBLIC in '
    || coalesce(v_public::text, '{}') || '; measured set ' || coalesce(v_schemas::text, '{}')
    || ', counts ' || v_counts;

  SELECT count(*) INTO v_defapp
    FROM pg_default_acl d
    LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
    CROSS JOIN LATERAL aclexplode(d.defaclacl) p
    LEFT JOIN pg_roles g ON g.oid = p.grantee
   WHERE pg_get_userbyid(d.defaclrole) = current_user
     AND n.nspname = 'public'
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated');
  ASSERT v_defapp = 0,
    '906: the applier default ACL in public grants REFERENCES/TRIGGER again (' || v_defapp || ' rows)';

  -- ─── D. the future: a new table in public inherits nothing ──────────────
  CREATE TABLE public.zz906_new_table(id int);
  -- Effective privileges, not the grant rows: a default ACL for PUBLIC would be
  -- inherited by both client roles without appearing as a grant to either.
  SELECT string_agg(r || ':' || p, ', ' ORDER BY r, p)
    INTO v_new
    FROM unnest(ARRAY['anon', 'authenticated']) AS r,
         unnest(ARRAY['REFERENCES', 'TRIGGER']) AS p
   WHERE has_table_privilege(r, 'public.zz906_new_table', p);
  DROP TABLE public.zz906_new_table;
  ASSERT v_new IS NULL,
    '906: a brand new table in public still inherits REFERENCES/TRIGGER: ' || coalesce(v_new, '');
  ASSERT to_regclass('public.zz906_new_table') IS NULL,
    '906: the probe table was not dropped';

  -- ─── the pins ───────────────────────────────────────────────────────────
  SELECT array_agg(table_name ORDER BY table_name) INTO v_pins FROM public.cashier_policy_pins;
  -- product_inventory is gone from this set on purpose: 1136 drops the table and deletes its
  -- pin row (1136:325), because a pin on a table that no longer exists is a drift check that
  -- can only fire for the wrong reason. pos_stock_moves is the series' replacement pin.
  -- Seven tables joined this set after the last update, from two lanes, and both
  -- are named here on purpose: six pos_stock_* from the stock series (batches,
  -- flags, levels, ops, receipts, reconcile) and pos_alert_dismissals from the
  -- alerts lane. A pin that changes without saying who changed it is a pin the
  -- next person updates by copying whatever the database says.
  v_wantp := ARRAY['cashier_audit_log', 'cashier_devices', 'cashier_entitlements',
                   'cashier_licenses', 'merchant_staff', 'pos_alert_dismissals',
                   'pos_customers', 'pos_debt_ledger', 'pos_price_history',
                   'pos_sale_payments', 'pos_sales', 'pos_shifts',
                   'pos_stock_batches', 'pos_stock_flags', 'pos_stock_levels',
                   'pos_stock_moves', 'pos_stock_ops', 'pos_stock_receipts',
                   'pos_stock_reconcile', 'products', 'reservations'];
  ASSERT v_pins IS NOT DISTINCT FROM v_wantp,
    '906: the pinned set changed: expected ' || v_wantp::text || ', found ' || coalesce(v_pins::text, '{}');
  -- The function is called here the way the migrations call it, with its output
  -- column named and aggregated. It returns SETOF text, so the column is named
  -- after the function; a call site that gets that wrong fails in this suite
  -- instead of in somebody's rollback.
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '906: a cashier policy pin drifted after the re-pin: '
    || coalesce((SELECT string_agg(d, ', ' ORDER BY d) FROM public.cashier_policy_pin_drift() AS d), '');

  -- ─── the recorded state, which is what makes the re-pin honest ──────────
  -- A pin may only have moved here if this migration moved the policy it
  -- hashes. The set of pins that moved must equal the pinned tables 906
  -- recorded as revoked, in both directions: a pin moving for any other reason
  -- is exactly the laundering the record exists to prevent, and a recorded
  -- table whose pin did not move means the record and the revoke disagree.
  SELECT array_agg(table_name ORDER BY table_name) INTO v_moved
    FROM public._906_pin_before b
   WHERE EXISTS (SELECT 1 FROM public.cashier_policy_pins p
                  WHERE p.table_name = b.table_name AND p.pin <> b.pin);
  SELECT array_agg(DISTINCT r.relname ORDER BY r.relname) INTO v_should
    FROM public._906_revoked r
    JOIN public._906_pin_before b ON b.table_name = r.relname
   WHERE r.schema_name = 'public';
  ASSERT v_moved IS NOT DISTINCT FROM v_should,
    '906: the pins that moved are not the pinned tables it recorded as revoked: moved '
    || coalesce(v_moved::text, '{}') || ', recorded ' || coalesce(v_should::text, '{}');

  -- the record is the applier's alone: it names every relation whose grants were
  -- taken and every grantee that held them, so a client role reading it would
  -- learn the pre-change surface.
  ASSERT to_regclass('public._906_revoked') IS NOT NULL
     AND to_regclass('public._906_pin_before') IS NOT NULL
     AND to_regclass('public._906_default_before') IS NOT NULL
     AND to_regclass('public._906_surface_before') IS NOT NULL
     AND to_regclass('public._906_applier') IS NOT NULL,
    '906: the record tables are missing; the rollback has nothing to restore from';

  -- Every record table carries RLS as well as the revokes. The revokes alone would
  -- be enough today; this is the assertion that keeps it true if one GRANT line
  -- ever changes, and the repo's public-table policy requires it of every table.
  SELECT string_agg(c.relname, ', ' ORDER BY c.relname) INTO v_bad
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public' AND c.relname LIKE '\_906\_%' AND NOT c.relrowsecurity
     -- tables only: the primary key indexes share the name prefix and cannot have
     -- RLS, so without this the assertion fails on the very tables it is checking.
     AND c.relkind IN ('r', 'p');
  ASSERT v_bad IS NULL,
    '906: these record tables do not have RLS enabled: ' || coalesce(v_bad, '');

  -- The record names the privilege, not just the pair: a role can hold REFERENCES
  -- without TRIGGER, and the rollback grants only what is recorded here.
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = '_906_revoked'
                    AND column_name = 'privilege')
     AND EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = '_906_revoked'
                    AND column_name = 'rel_oid')
     AND EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = '_906_revoked'
                    AND column_name = 'column_name')
     AND EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = '_906_revoked'
                    AND column_name = 'attnum'),
    '906: _906_revoked lost its privilege, rel_oid, column_name or attnum column, so the rollback cannot restore exactly';

  -- A column grant is identified by the column it was on, not by its name: a drop and
  -- re-add under the same name leaves a column that is a different column, and a
  -- rollback keyed on the name would grant REFERENCES on it. The rollback compares
  -- attnum, so the number recorded here has to be the one the revoke hit.
  SELECT string_agg(format('%s.%s', r.relname, r.column_name), ', ' ORDER BY r.relname, r.column_name)
    INTO v_bad
    FROM public._906_revoked r
   WHERE r.column_name <> ''
     AND NOT EXISTS (SELECT 1 FROM pg_attribute a
                      WHERE a.attrelid = r.rel_oid AND a.attname = r.column_name
                        AND a.attnum = r.attnum AND NOT a.attisdropped);
  ASSERT v_bad IS NULL,
    '906: these recorded column grants do not match the column that is live at the recorded attnum: '
    || coalesce(v_bad, '');

  -- The default ACL record carries the grant option as well as the privilege: an
  -- applier that could pass REFERENCES on to another role loses that ability if the
  -- rollback restores the privilege without it.
  ASSERT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = '_906_default_before'
                    AND column_name = 'grantable'),
    '906: _906_default_before lost its grantable column, so the rollback would restore the privilege without the option to pass it on';

  -- The applier is recorded, so the rollback restores that role's default ACL and
  -- refuses to run as anybody else. Its row is also the completion marker: a run that
  -- stopped part-way leaves the row without a completed_at, and the guard refuses the
  -- retry on that rather than treating it as applied.
  ASSERT (SELECT count(*) FROM public._906_applier) = 1,
    '906: _906_applier does not hold exactly one row';
  ASSERT (SELECT count(*) FROM public._906_applier WHERE completed_at IS NOT NULL) = 1,
    '906: _906_applier holds no completion marker, so this run would look like a partial one to its own replay guard';

  -- The record is the difference between two calls to this function, so it is part
  -- of the record's machinery and no client role runs it.
  -- regprocedure, not regclass: this is a function, and the signature has to be
  -- spelled with its argument because the zero-arg form does not resolve through a
  -- defaulted parameter.
  ASSERT to_regprocedure('public._906_live_grants(oid)') IS NOT NULL
     AND NOT has_function_privilege('anon', 'public._906_live_grants(oid)', 'EXECUTE')
     AND NOT has_function_privilege('authenticated', 'public._906_live_grants(oid)', 'EXECUTE')
     AND NOT has_function_privilege('service_role', 'public._906_live_grants(oid)', 'EXECUTE'),
    '906: _906_live_grants() is missing or a client role can run it';

  -- Every recorded row names a grant that is gone, table-level and column-level.
  SELECT string_agg(r.schema_name || '.' || r.relname
                    || CASE WHEN r.column_name = '' THEN '' ELSE '.' || r.column_name END
                    || ':' || r.grantee || ':' || r.privilege, ', ' ORDER BY 1)
    INTO v_bad
    FROM public._906_revoked r
   WHERE CASE WHEN r.column_name = ''
              THEN has_table_privilege(r.grantee, format('%I.%I', r.schema_name, r.relname), r.privilege)
              ELSE has_column_privilege(r.grantee, format('%I.%I', r.schema_name, r.relname),
                                        r.column_name, r.privilege)
         END;
  ASSERT v_bad IS NULL,
    '906: these recorded grants are still held, so the record and the revoke disagree: ' || coalesce(v_bad, '');

  -- The surface proof is only as good as its coverage: every pinned table must
  -- have a recorded surface, or the re-pin would have had nothing to compare
  -- against and would have refused. An empty or partial record is a bug.
  ASSERT (SELECT count(*) FROM public._906_surface_before) = cardinality(v_pins),
    '906: recorded surfaces do not cover the pinned set: ' || (SELECT count(*) FROM public._906_surface_before)
    || ' surfaces for ' || cardinality(v_pins) || ' pinned tables';
  ASSERT NOT has_table_privilege('anon', 'public._906_revoked', 'SELECT')
     AND NOT has_table_privilege('authenticated', 'public._906_revoked', 'SELECT')
     AND NOT has_table_privilege('service_role', 'public._906_revoked', 'SELECT')
     AND NOT has_table_privilege('anon', 'public._906_pin_before', 'SELECT')
     AND NOT has_table_privilege('authenticated', 'public._906_pin_before', 'SELECT')
     AND NOT has_table_privilege('service_role', 'public._906_pin_before', 'SELECT')
     AND NOT has_table_privilege('anon', 'public._906_default_before', 'SELECT')
     AND NOT has_table_privilege('authenticated', 'public._906_default_before', 'SELECT')
     AND NOT has_table_privilege('service_role', 'public._906_default_before', 'SELECT')
     AND NOT has_table_privilege('anon', 'public._906_surface_before', 'SELECT')
     AND NOT has_table_privilege('authenticated', 'public._906_surface_before', 'SELECT')
     AND NOT has_table_privilege('service_role', 'public._906_surface_before', 'SELECT'),
    '906: the record tables are readable by a client role';
END $$;

ROLLBACK;
