-- 1419_truncate_and_pos_guard_test.sql
--
-- The catalog answers the sweep. The guard is answered by behaviour, on a scratch table the test owns:
-- the same trigger function, a row, and SET ROLE authenticated to watch the refusal happen. A LIKE over
-- pg_get_functiondef would pass if the same string moved into a comment, which is the failure mode the
-- 1418 fix already produced once tonight.

SELECT plan(17);

SELECT is(
  (SELECT COALESCE(pg_catalog.string_agg(c.relname, ', ' ORDER BY c.relname), '')
     FROM pg_catalog.pg_class c
     JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE c.relkind IN ('r', 'p')
      AND n.nspname = 'public'
      -- spatial_ref_sys is PostGIS's table, owned by the extension's role and not this migration's to
      -- change; redteam_pgtap_negative_rls.sql excludes it for the same reason. Everything else must be
      -- clean, and a failure here names the tables rather than counting them.
      AND c.relname <> 'spatial_ref_sys'
      AND (pg_catalog.has_table_privilege('anon', c.oid, 'TRUNCATE')
        OR pg_catalog.has_table_privilege('authenticated', c.oid, 'TRUNCATE'))),
  '',
  'no table in public, other than the PostGIS-owned spatial_ref_sys, grants TRUNCATE to anon or authenticated');

SELECT ok(to_regclass('public.acl_truncate_revocations') IS NOT NULL,
  'the record of revoked TRUNCATE grants exists');

SELECT is(
  (SELECT count(*)::int FROM public.acl_truncate_revocations r
    WHERE NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_class c
        JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = r.schema_name AND c.relname = r.table_name)),
  0,
  'every logged revocation names a table that exists');

SELECT ok(NOT pg_catalog.has_table_privilege('anon', 'public.acl_truncate_revocations', 'SELECT'),
  'anon cannot read the revocation log');

SELECT is(
  (SELECT count(*)::int
     FROM pg_catalog.pg_trigger tg
     JOIN pg_catalog.pg_class c ON c.oid = tg.tgrelid
     JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname IN ('pos_debt_ledger', 'pos_price_history')
      AND tg.tgname = 'pos_money_row_client_write_guard'
      AND NOT tg.tgisinternal),
  2,
  'the two money-record tables carry the client write guard');

SELECT is(
  (SELECT count(*)::int
     FROM pg_catalog.pg_trigger tg
     JOIN pg_catalog.pg_class c ON c.oid = tg.tgrelid
     JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relname IN ('pos_insurance_sales', 'pos_insurance_companies')
      AND tg.tgname = 'pos_money_row_client_write_guard'
      AND NOT tg.tgisinternal),
  0,
  'the two merchant-writable insurance tables are not guarded, deliberately');

-- ─── behaviour, on a scratch table carrying the same trigger ────────────────────────────────
CREATE TABLE public.zz_1419_probe (id integer PRIMARY KEY, amount numeric);
ALTER TABLE public.zz_1419_probe ENABLE ROW LEVEL SECURITY;
-- RLS is on so a probe that survives a failed run does not trip redteam_pgtap_negative_rls.sql's "RLS
-- enabled on every public table". But RLS with no policy hides every row from a non-owner, and a guard
-- tested through a session that cannot see the row is not a guard being tested: the UPDATE matches
-- nothing, the BEFORE UPDATE trigger never fires, and the test passes for the wrong reason. The
-- permissive policy below is what keeps the probe able to exercise the trigger. Learned the hard way -
-- v7 shipped the ENABLE without it and three behaviour assertions came back NULL and "no exception".
CREATE POLICY zz_1419_probe_all ON public.zz_1419_probe
  FOR ALL TO authenticated USING (true) WITH CHECK (true);
GRANT SELECT, UPDATE, DELETE ON public.zz_1419_probe TO authenticated;
CREATE TRIGGER pos_money_row_client_write_guard BEFORE UPDATE OR DELETE ON public.zz_1419_probe
  FOR EACH ROW EXECUTE FUNCTION public.pos_money_row_client_guard();
INSERT INTO public.zz_1419_probe (id, amount) VALUES (1, 10);

UPDATE public.zz_1419_probe SET amount = 11 WHERE id = 1;
SELECT is((SELECT amount FROM public.zz_1419_probe WHERE id = 1), 11::numeric,
  'the owner can still update a guarded row, so DEFINER RPCs and the backend are not refused');

INSERT INTO public.users (id, email, role)
VALUES ('14190000-0000-4000-8000-000000000001', 'zz1419@example.invalid', 'owner');

SET ROLE authenticated;
SELECT set_config('request.jwt.claims',
                  json_build_object('sub', '14190000-0000-4000-8000-000000000001')::text, false);
UPDATE public.zz_1419_probe SET amount = 13 WHERE id = 1;
SELECT is((SELECT amount FROM public.zz_1419_probe WHERE id = 1), 13::numeric,
  'an active admin can update a guarded row');
SELECT set_config('request.jwt.claims', '', false);
SELECT throws_ok('UPDATE public.zz_1419_probe SET amount = 12 WHERE id = 1', '42501', NULL,
  'a client session cannot update a guarded row');
SELECT throws_ok('DELETE FROM public.zz_1419_probe WHERE id = 1', '42501', NULL,
  'a client session cannot delete a guarded row');
RESET ROLE;

-- ─── the PUBLIC half, driven directly ────────────────────────────────────────────────────────
-- The sweep runs once, at apply time, against whatever the schema holds then. On every database in this
-- tree that is no table with a PUBLIC-derived TRUNCATE, so the branch that records one is never taken by
-- the sweep itself, and a test that only created such a table afterwards would certify the text rather
-- than the code. The two helpers the sweep and the rollback call are therefore called here directly.
-- Dropped first, so a run that died before its cleanup does not make the next run fail on
-- "relation already exists" - a re-run-until-green test is worse than no test.
DROP TABLE IF EXISTS public.zz_1419_pub_probe;
CREATE TABLE public.zz_1419_pub_probe (id integer PRIMARY KEY);
ALTER TABLE public.zz_1419_pub_probe ENABLE ROW LEVEL SECURITY;
GRANT TRUNCATE ON public.zz_1419_pub_probe TO PUBLIC;

SELECT ok(pg_catalog.has_table_privilege('anon', 'public.zz_1419_pub_probe', 'TRUNCATE'),
  'the probe starts with a PUBLIC-derived TRUNCATE - the case this fix is about, and one no table in the tree carries');

SELECT ok(public._acl_truncate_revoke('public', 'zz_1419_pub_probe', 'PUBLIC'),
  'the sweep reports a PUBLIC revoke it actually made');

SELECT is(
  (SELECT count(*)::int FROM public.acl_truncate_revocations
    WHERE table_name = 'zz_1419_pub_probe' AND grantee = 'PUBLIC'),
  1,
  'a PUBLIC-derived revoke is logged under the grantee name PUBLIC, so the rollback can find it');

SELECT ok(NOT EXISTS (
         SELECT 1
           FROM pg_catalog.aclexplode(
                  (SELECT relacl FROM pg_catalog.pg_class WHERE oid = 'public.zz_1419_pub_probe'::regclass)) a
          WHERE a.grantee = 0 AND a.privilege_type = 'TRUNCATE'),
  'the PUBLIC grant is gone from the catalogue, not merely revoked from the two named roles');

SELECT lives_ok(
  $$SELECT public._acl_truncate_restore('public', 'zz_1419_pub_probe', 'PUBLIC')$$,
  'the rollback restores the row the sweep wrote, including a PUBLIC one');

SELECT ok(EXISTS (
         SELECT 1
           FROM pg_catalog.aclexplode(
                  (SELECT relacl FROM pg_catalog.pg_class WHERE oid = 'public.zz_1419_pub_probe'::regclass)) a
          WHERE a.grantee = 0 AND a.privilege_type = 'TRUNCATE'),
  'the grant comes back as PUBLIC, which is where it came from - a GRANT to a role named PUBLIC would not');

SELECT is(
  (SELECT count(*)::int
     FROM (VALUES ('public._acl_truncate_revoke(text,text,text)'),
                  ('public._acl_truncate_restore(text,text,text)')) v(f)
    WHERE pg_catalog.has_function_privilege('authenticated', v.f, 'EXECUTE')),
  0,
  'neither helper is callable by a client: they run DDL, and a client that could call them could revoke or re-grant TRUNCATE');

REVOKE ALL ON public.zz_1419_pub_probe FROM PUBLIC;
DROP TABLE IF EXISTS public.zz_1419_pub_probe;
DELETE FROM public.acl_truncate_revocations WHERE table_name = 'zz_1419_pub_probe';

-- The probe is dropped even if an earlier assertion raised, so a failing run does not leave a public
-- table behind for redteam_pgtap_negative_rls.sql's "RLS enabled on every public table" to find.
DROP TABLE IF EXISTS public.zz_1419_probe;
DELETE FROM public.users WHERE id = '14190000-0000-4000-8000-000000000001';

SELECT * FROM finish();
