-- Run after migrations 448, 449, 667 and 906. Fixtures rolled back.
-- 906 is in that list because it is the migration that takes REFERENCES and TRIGGER
-- out of the applier's default ACL in public, which assertion A reads. A standalone run
-- that stops before 906 sees those two privileges in the default and stops on the
-- assertion rather than on a real regression.
-- Verifies:
--   A. the postgres/public default ACL is the hardened set: tables ->
--      authenticated SELECT and MAINTAIN (906 removed REFERENCES and TRIGGER
--      from it, because neither client role creates foreign keys or triggers),
--      no anon, functions -> postgres and service_role only, sequences -> no
--      anon;
--   B. a table created after 667 and 906 is born hardened (anon nothing,
--      authenticated SELECT and MAINTAIN, no REFERENCES and no TRIGGER), and a
--      new sequence likewise; a new function carries no explicit
--      anon/authenticated EXECUTE (the built-in PUBLIC EXECUTE survives 667 -
--      it cannot be revoked by naming those roles - and closing it is its own
--      change, with the lint that would enforce it);
--   C. the sweep: no anon write or MAINTAIN on an ordinary public relation, no
--      anon privilege on a public sequence, and none of the 25 chain-only
--      authenticated write grants left;
--   D. the keep-list holds: authenticated still writes where prod keeps the
--      grant (policy-gated owner paths), so 667 did not over-revoke;
--   E. SELECT is untouched for anon and authenticated - pinned on tables the
--      chain does grant SELECT on, because 588's three targets are prod-only
--      (the chain never granted anon SELECT there) and 588's held revokes own
--      that surface;
--   F. the snapshot tables exist, the grant snapshot KEEPS the revoked rows
--      (the rollback replays them) and holds no row whose grant survived, and
--      neither table is readable by anon or authenticated.
BEGIN;

-- ─── A. default ACL ────────────────────────────────────────────────────
DO $$
DECLARE
  v_privs text[];
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_default_acl d CROSS JOIN LATERAL aclexplode(d.defaclacl) x
      JOIN pg_roles g ON g.oid = x.grantee
     WHERE d.defaclrole = 'postgres'::regrole AND d.defaclnamespace = 'public'::regnamespace
       AND d.defaclobjtype = 'r' AND g.rolname = 'anon'
  ) THEN
    RAISE EXCEPTION '667 A: anon is still in the table default ACL';
  END IF;

  SELECT array_agg(x.privilege_type ORDER BY x.privilege_type) INTO v_privs
    FROM pg_default_acl d CROSS JOIN LATERAL aclexplode(d.defaclacl) x
    JOIN pg_roles g ON g.oid = x.grantee
   WHERE d.defaclrole = 'postgres'::regrole AND d.defaclnamespace = 'public'::regnamespace
     AND d.defaclobjtype = 'r' AND g.rolname = 'authenticated';
  -- 906 removed REFERENCES and TRIGGER from this row: authenticated never
  -- creates a foreign key or a trigger, and holding the two privileges on every
  -- new table was how this class of finding kept coming back. MAINTAIN is PG17;
  -- on an older server the row is SELECT alone.
  IF v_privs IS DISTINCT FROM (CASE WHEN current_setting('server_version_num')::int >= 170000
                                    THEN ARRAY['MAINTAIN','SELECT']
                                    ELSE ARRAY['SELECT'] END) THEN
    RAISE EXCEPTION '667 A: authenticated table default must be SELECT and MAINTAIN after 906, got %', v_privs;
  END IF;

  SELECT array_agg(x.privilege_type ORDER BY x.privilege_type) INTO v_privs
    FROM pg_default_acl d CROSS JOIN LATERAL aclexplode(d.defaclacl) x
    JOIN pg_roles g ON g.oid = x.grantee
   WHERE d.defaclrole = 'postgres'::regrole AND d.defaclnamespace = 'public'::regnamespace
     AND d.defaclobjtype = 'r' AND g.rolname = 'service_role';
  -- MAINTAIN is PG17, same guard as the authenticated row above: on an older
  -- server the row is the same set without it.
  IF v_privs IS DISTINCT FROM (CASE WHEN current_setting('server_version_num')::int >= 170000
                                    THEN ARRAY['DELETE','INSERT','MAINTAIN','REFERENCES','SELECT','TRIGGER','TRUNCATE','UPDATE']
                                    ELSE ARRAY['DELETE','INSERT','REFERENCES','SELECT','TRIGGER','TRUNCATE','UPDATE'] END) THEN
    RAISE EXCEPTION '667 A: service_role table default changed, got %', v_privs;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_default_acl d CROSS JOIN LATERAL aclexplode(d.defaclacl) x
      JOIN pg_roles g ON g.oid = x.grantee
     WHERE d.defaclrole = 'postgres'::regrole AND d.defaclnamespace = 'public'::regnamespace
       AND d.defaclobjtype = 'f' AND g.rolname IN ('anon','authenticated')
  ) THEN
    RAISE EXCEPTION '667 A: anon/authenticated still in the function default ACL';
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_default_acl d CROSS JOIN LATERAL aclexplode(d.defaclacl) x
      JOIN pg_roles g ON g.oid = x.grantee
     WHERE d.defaclrole = 'postgres'::regrole AND d.defaclnamespace = 'public'::regnamespace
       AND d.defaclobjtype = 'S' AND g.rolname = 'anon'
  ) THEN
    RAISE EXCEPTION '667 A: anon is still in the sequence default ACL';
  END IF;
END $$;

-- ─── B. new objects are born hardened ─────────────────────────────────
CREATE TABLE public._667_probe(id serial PRIMARY KEY, v text);
CREATE SEQUENCE public._667_probe_seq;
CREATE FUNCTION public._667_probe_fn() RETURNS integer LANGUAGE sql AS 'SELECT 1';

DO $$
BEGIN
  IF has_table_privilege('anon','public._667_probe','SELECT')
     OR has_table_privilege('anon','public._667_probe','INSERT')
     OR has_table_privilege('anon','public._667_probe','UPDATE')
     OR has_table_privilege('anon','public._667_probe','DELETE')
     OR has_table_privilege('anon','public._667_probe','TRUNCATE')
     OR has_table_privilege('anon','public._667_probe','REFERENCES')
     OR has_table_privilege('anon','public._667_probe','TRIGGER') THEN
    RAISE EXCEPTION '667 B: a new table must not grant anon anything';
  END IF;
  IF NOT (has_table_privilege('authenticated','public._667_probe','SELECT')) THEN
    RAISE EXCEPTION '667 B: a new table must grant authenticated SELECT';
  END IF;
  -- 906: the default no longer hands out REFERENCES or TRIGGER, so a table born
  -- after it carries neither. This is the assertion that proves the default
  -- changed rather than only the existing grants being swept.
  IF has_table_privilege('authenticated','public._667_probe','REFERENCES')
     OR has_table_privilege('authenticated','public._667_probe','TRIGGER') THEN
    RAISE EXCEPTION '667 B: a new table must not grant authenticated REFERENCES or TRIGGER after 906';
  END IF;
  -- MAINTAIN is PG17 only, so both sides of it are guarded
  IF current_setting('server_version_num')::int >= 170000 THEN
    IF has_table_privilege('anon','public._667_probe','MAINTAIN') THEN
      RAISE EXCEPTION '667 B: a new table must not grant anon MAINTAIN';
    END IF;
    IF NOT has_table_privilege('authenticated','public._667_probe','MAINTAIN') THEN
      RAISE EXCEPTION '667 B: a new table must grant authenticated MAINTAIN';
    END IF;
  END IF;
  IF has_table_privilege('authenticated','public._667_probe','INSERT')
     OR has_table_privilege('authenticated','public._667_probe','UPDATE')
     OR has_table_privilege('authenticated','public._667_probe','DELETE')
     OR has_table_privilege('authenticated','public._667_probe','TRUNCATE') THEN
    RAISE EXCEPTION '667 B: a new table must not grant authenticated a write';
  END IF;
  IF has_table_privilege('service_role','public._667_probe','INSERT') IS NOT TRUE THEN
    RAISE EXCEPTION '667 B: service_role must keep full table access';
  END IF;

  IF has_sequence_privilege('anon','public._667_probe_seq','USAGE')
     OR has_sequence_privilege('anon','public._667_probe_seq','SELECT')
     OR has_sequence_privilege('anon','public._667_probe_seq','UPDATE') THEN
    RAISE EXCEPTION '667 B: a new sequence must not grant anon anything';
  END IF;
  IF NOT has_sequence_privilege('authenticated','public._667_probe_seq','USAGE') THEN
    RAISE EXCEPTION '667 B: a new sequence must still grant authenticated USAGE';
  END IF;
  -- 1410 revoked the SELECT and UPDATE that the default privileges used to hand
  -- a new sequence to authenticated. USAGE stays, because a role that cannot
  -- nextval a sequence cannot use a serial column at all; SELECT and UPDATE on
  -- the sequence object are the two that let a client read or rewrite the
  -- counter, and those are the two 1410 took away. This pin therefore moved
  -- with 1410 rather than being relaxed: the same three privileges are still
  -- named here, two of them now asserted absent.
  IF has_sequence_privilege('authenticated','public._667_probe_seq','SELECT')
     OR has_sequence_privilege('authenticated','public._667_probe_seq','UPDATE') THEN
    RAISE EXCEPTION '667 B: 1410 revoked SELECT and UPDATE on a new sequence from authenticated';
  END IF;

  -- A new function still carries the built-in PUBLIC EXECUTE: ALTER DEFAULT
  -- PRIVILEGES REVOKE ... FROM anon, authenticated takes away those two
  -- entries, not the PUBLIC one, so anon and authenticated can still execute
  -- it. That is the current truth, not 667's regression, and closing it is a
  -- separate change with the lint that would force an explicit GRANT EXECUTE
  -- on every new public function. What 667 owns is the ACL fact: no explicit
  -- anon or authenticated entry on the function.
  IF EXISTS (
    SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(p.proacl) x
      JOIN pg_roles g ON g.oid = x.grantee
     WHERE p.oid = 'public._667_probe_fn()'::regprocedure
       AND g.rolname IN ('anon','authenticated')
  ) THEN
    RAISE EXCEPTION '667 B: a new function must carry no explicit anon/authenticated EXECUTE';
  END IF;
  IF NOT has_function_privilege('service_role','public._667_probe_fn()','EXECUTE') THEN
    RAISE EXCEPTION '667 B: service_role must keep EXECUTE on a new function';
  END IF;
END $$;

-- ─── C. the sweep ─────────────────────────────────────────────────────
DO $$
DECLARE
  r record;
  n int;
BEGIN
  -- Extension members are excluded for the same reason the three PostGIS
  -- relations are: pgtap creates public.tap_funky and public.pg_all_foreign_keys
  -- owned by supabase_admin with anon arwdDxtm in their ACL, and the applier
  -- (postgres, not a superuser) can neither revoke on them nor change their
  -- owner. They are not app objects and 667 never swept them; counting them
  -- would fail this gate on every run for a condition 667 cannot fix.
  SELECT count(*) INTO n
    FROM pg_class c JOIN pg_namespace nsp ON nsp.oid = c.relnamespace
   WHERE nsp.nspname = 'public' AND c.relkind IN ('r','p','v','m')
     AND c.relname NOT IN ('geography_columns','geometry_columns','spatial_ref_sys')
     AND NOT EXISTS (SELECT 1 FROM pg_depend d
                      WHERE d.classid = 'pg_class'::regclass AND d.objid = c.oid
                        AND d.deptype = 'e')
     AND (has_table_privilege('anon', c.oid, 'INSERT')
          OR has_table_privilege('anon', c.oid, 'UPDATE')
          OR has_table_privilege('anon', c.oid, 'DELETE')
          OR has_table_privilege('anon', c.oid, 'TRUNCATE'));
  IF n <> 0 THEN
    RAISE EXCEPTION '667 C: anon still holds a write on % public relation(s)', n;
  END IF;

  IF current_setting('server_version_num')::int >= 170000 THEN
    SELECT count(*) INTO n
      FROM pg_class c JOIN pg_namespace nsp ON nsp.oid = c.relnamespace
     WHERE nsp.nspname = 'public' AND c.relkind IN ('r','p','m')
       AND c.relname NOT IN ('geography_columns','geometry_columns','spatial_ref_sys')
       AND has_table_privilege('anon', c.oid, 'MAINTAIN');
    IF n <> 0 THEN
      RAISE EXCEPTION '667 C: anon still holds MAINTAIN on % public table(s)', n;
    END IF;
  END IF;

  SELECT count(*) INTO n
    FROM pg_class c JOIN pg_namespace nsp ON nsp.oid = c.relnamespace
   WHERE nsp.nspname = 'public' AND c.relkind = 'S'
     AND (has_sequence_privilege('anon', c.oid, 'USAGE')
          OR has_sequence_privilege('anon', c.oid, 'SELECT')
          OR has_sequence_privilege('anon', c.oid, 'UPDATE'));
  IF n <> 0 THEN
    RAISE EXCEPTION '667 C: anon still holds a privilege on % public sequence(s)', n;
  END IF;

  FOR r IN SELECT * FROM (VALUES
      ('activity_logs_archive', ARRAY['DELETE','INSERT','UPDATE']),
      ('app_public_config',     ARRAY['DELETE','INSERT','UPDATE']),
      ('appeals',               ARRAY['DELETE','INSERT','UPDATE']),
      ('approval_requests',     ARRAY['DELETE','INSERT','UPDATE']),
      ('campaign_cta_routes',   ARRAY['DELETE','INSERT','UPDATE']),
      ('campaign_reviews',      ARRAY['DELETE','INSERT','UPDATE']),
      ('campaigns',             ARRAY['DELETE']),
      ('cashier_license_events',ARRAY['DELETE','INSERT','UPDATE']),
      ('cashier_licenses',      ARRAY['DELETE','INSERT','UPDATE']),
      ('cashier_user_licenses', ARRAY['TRUNCATE']),
      ('commission_rate_missing_events', ARRAY['DELETE','INSERT','TRUNCATE','UPDATE']),
      ('commission_rate_watch', ARRAY['DELETE','INSERT','TRUNCATE','UPDATE']),
      ('driver_obligations',    ARRAY['DELETE','INSERT','UPDATE']),
      ('merchant_ledger',       ARRAY['DELETE','INSERT','UPDATE']),
      ('merchant_payout_requests', ARRAY['DELETE','INSERT','UPDATE']),
      ('merchant_storefront',   ARRAY['DELETE','INSERT','UPDATE']),
      ('order_number_shares',   ARRAY['TRUNCATE']),
      ('pos_customers',         ARRAY['DELETE','INSERT','UPDATE']),
      ('pos_debt_ledger',       ARRAY['DELETE','INSERT','UPDATE']),
      ('pos_price_history',     ARRAY['DELETE','INSERT','UPDATE']),
      ('pos_sale_payments',     ARRAY['DELETE','INSERT','UPDATE']),
      ('pos_shifts',            ARRAY['DELETE','INSERT','UPDATE']),
      ('pos_stock_moves',       ARRAY['DELETE','INSERT','UPDATE']),
      ('product_lead_times',    ARRAY['TRUNCATE']),
      ('service_reviews_public',ARRAY['DELETE','INSERT','TRUNCATE','UPDATE'])
    ) AS t(tbl, privs)
  LOOP
    IF to_regclass('public.' || r.tbl) IS NULL THEN
      RAISE EXCEPTION '667 C: % is missing from the chain', r.tbl;
    END IF;
    IF EXISTS (SELECT 1 FROM unnest(r.privs) p
                WHERE has_table_privilege('authenticated', 'public.' || r.tbl, p)) THEN
      RAISE EXCEPTION '667 C: authenticated still writes % on %', r.privs, r.tbl;
    END IF;
  END LOOP;
END $$;

-- ─── D. the keep-list: prod's policy-gated owner writes survive ───────
DO $$
BEGIN
  IF NOT (has_table_privilege('authenticated','public.orders','INSERT')
          AND has_table_privilege('authenticated','public.orders','UPDATE')) THEN
    RAISE EXCEPTION '667 D: authenticated lost its write on orders';
  END IF;
  IF NOT (has_table_privilege('authenticated','public.chat_messages','INSERT')
          AND has_table_privilege('authenticated','public.chat_messages','UPDATE')
          AND has_table_privilege('authenticated','public.chat_messages','DELETE')) THEN
    RAISE EXCEPTION '667 D: authenticated lost its write on chat_messages';
  END IF;
  IF NOT has_table_privilege('authenticated','public.merchants','UPDATE') THEN
    RAISE EXCEPTION '667 D: authenticated lost its write on merchants';
  END IF;
  IF NOT (has_table_privilege('authenticated','public.merchant_staff_settings','INSERT')
          AND has_table_privilege('authenticated','public.merchant_staff_settings','UPDATE')) THEN
    RAISE EXCEPTION '667 D: authenticated lost the merchant_staff_settings owner write path';
  END IF;
  -- 971 revoked this write on purpose, so this is the one table in section D
  -- that must NOT be writable by authenticated. The row is a preference the
  -- member may change, but it also decided which admin could approve their
  -- money, and a member could relabel their own row 'verified' while changing
  -- it. Authenticated keeps SELECT; the member's write goes through
  -- set_my_region(), which accepts 'manual' or 'detected' only, and 'verified'
  -- is written by the admin path admin_assign_region_by_id (baseline:3837).
  -- Asserting the old grant here would make 667 the test that stops the fix
  -- from landing.
  IF has_table_privilege('authenticated','public.user_region_preferences','INSERT')
     OR has_table_privilege('authenticated','public.user_region_preferences','UPDATE')
     OR has_table_privilege('authenticated','public.user_region_preferences','DELETE') THEN
    RAISE EXCEPTION '667 D: authenticated can write user_region_preferences again; 971 revoked that and set_my_region is the only member write';
  END IF;
  IF NOT (has_table_privilege('authenticated','public.campaign_banners','INSERT')
          AND has_table_privilege('authenticated','public.campaign_banners','UPDATE')
          AND has_table_privilege('authenticated','public.campaign_banners','DELETE')) THEN
    RAISE EXCEPTION '667 D: authenticated lost its write on campaign_banners';
  END IF;
END $$;

-- ─── E. SELECT untouched for both client roles ───────────────────────
DO $$
BEGIN
  IF NOT (has_table_privilege('anon','public.regions','SELECT')
          AND has_table_privilege('anon','public.appeals','SELECT')) THEN
    RAISE EXCEPTION '667 E: 667 must not touch SELECT - 588 owns that surface';
  END IF;
  IF NOT (has_table_privilege('authenticated','public.regions','SELECT')
          AND has_table_privilege('authenticated','public.appeals','SELECT')) THEN
    RAISE EXCEPTION '667 E: authenticated SELECT must be unchanged';
  END IF;
END $$;

-- ─── F. the snapshots ─────────────────────────────────────────────────
DO $$
DECLARE
  n int;
BEGIN
  IF to_regclass('public._667_revoked_grants') IS NULL
     OR to_regclass('public._667_default_acl') IS NULL THEN
    RAISE EXCEPTION '667 F: snapshot tables missing';
  END IF;
  -- the grant snapshot KEEPS what was revoked: that is the rollback's replay
  -- list, so empty here would mean the inverse is broken, not that the sweep
  -- worked
  SELECT count(*) INTO n FROM public._667_revoked_grants;
  IF n < 1 THEN
    RAISE EXCEPTION '667 F: the grant snapshot is empty - the rollback would restore nothing';
  END IF;
  -- and no row in it may still be granted
  SELECT count(*) INTO n
    FROM public._667_revoked_grants s
   WHERE EXISTS (
     SELECT 1
       FROM pg_class c
       JOIN pg_namespace nsp ON nsp.oid = c.relnamespace
       CROSS JOIN LATERAL aclexplode(
         COALESCE(c.relacl, acldefault(CASE WHEN c.relkind = 'S' THEN 'S'::"char" ELSE 'r'::"char" END, c.relowner))
       ) x
       JOIN pg_roles ge ON ge.oid = x.grantee
       WHERE nsp.nspname = 'public' AND c.relname = s.tbl
         AND ge.rolname = s.grantee AND x.privilege_type = s.privilege
   );
  IF n <> 0 THEN
    RAISE EXCEPTION '667 F: % snapshot row(s) are still granted', n;
  END IF;
  SELECT count(*) INTO n FROM public._667_default_acl;
  IF n < 1 THEN
    RAISE EXCEPTION '667 F: the default-ACL snapshot is empty';
  END IF;
  IF has_table_privilege('anon','public._667_default_acl','SELECT')
     OR has_table_privilege('authenticated','public._667_default_acl','SELECT')
     OR has_table_privilege('anon','public._667_revoked_grants','SELECT')
     OR has_table_privilege('authenticated','public._667_revoked_grants','SELECT') THEN
    RAISE EXCEPTION '667 F: snapshot tables must not be readable by a client role';
  END IF;
END $$;

DO $$ BEGIN RAISE NOTICE '667 suite OK'; END $$;

ROLLBACK;
