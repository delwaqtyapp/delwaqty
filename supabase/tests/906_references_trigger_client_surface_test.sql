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
  v_def    text;
  v_defapp int;
  v_new    text;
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
  ASSERT (SELECT count(*)
            FROM pg_default_acl d
            LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
            CROSS JOIN LATERAL aclexplode(d.defaclacl) p
            LEFT JOIN pg_roles g ON g.oid = p.grantee
           WHERE pg_get_userbyid(d.defaclrole) = 'supabase_admin'
             AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
             AND g.rolname IN ('anon', 'authenticated')) = 16,
    '906: supabase_admin default ACL rows changed, expected 16, found: ' || coalesce(v_def, '(none)');
  ASSERT v_def IS NOT NULL
     AND position('public:anon:REFERENCES' in v_def) > 0
     AND position('public:anon:TRIGGER' in v_def) > 0
     AND position('public:authenticated:REFERENCES' in v_def) > 0
     AND position('public:authenticated:TRIGGER' in v_def) > 0
     AND position('graphql:' in v_def) > 0
     AND position('graphql_public:' in v_def) > 0
     AND position('supabase_functions:' in v_def) > 0,
    '906: the supabase_admin default ACL residue is not the measured set: ' || coalesce(v_def, '(none)');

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
  SELECT string_agg(g.rolname || ':' || p.privilege_type, ', ' ORDER BY g.rolname, p.privilege_type)
    INTO v_new
    FROM pg_class c
    CROSS JOIN LATERAL aclexplode(c.relacl) p
    JOIN pg_roles g ON g.oid = p.grantee
   WHERE c.oid = 'public.zz906_new_table'::regclass
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated');
  DROP TABLE public.zz906_new_table;
  ASSERT v_new IS NULL,
    '906: a brand new table in public still inherits REFERENCES/TRIGGER: ' || coalesce(v_new, '');
  ASSERT to_regclass('public.zz906_new_table') IS NULL,
    '906: the probe table was not dropped';

  -- ─── the pins ───────────────────────────────────────────────────────────
  SELECT array_agg(table_name ORDER BY table_name) INTO v_pins FROM public.cashier_policy_pins;
  v_wantp := ARRAY['cashier_audit_log', 'cashier_devices', 'cashier_entitlements',
                   'cashier_licenses', 'merchant_staff', 'pos_customers',
                   'pos_debt_ledger', 'pos_price_history', 'pos_sale_payments',
                   'pos_sales', 'pos_shifts', 'pos_stock_moves', 'product_inventory',
                   'products', 'reservations'];
  ASSERT v_pins IS NOT DISTINCT FROM v_wantp,
    '906: the pinned set changed: expected ' || v_wantp::text || ', found ' || coalesce(v_pins::text, '{}');
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '906: a cashier policy pin drifted after the re-pin: '
    || coalesce((SELECT string_agg(table_name, ', ') FROM public.cashier_policy_pin_drift()), '');
END $$;

ROLLBACK;
