-- 1414, the promotion RPC's own caller, and the region grant guard: asserted through
-- the functions the app actually calls.
--
-- Two things this file exists to prove, both behavioural rather than textual:
--
--   1. `admin_promote_and_configure_member` still resolves. Its wrapper delegates to
--      `_legacy_admin_promote_and_configure_member`, which used to call the
--      three-argument `assign_admin_role` positionally; 1414 drops that signature, so
--      before the fix the RPC raised 42883 (undefined_function) the first time anyone
--      promoted through the member operations centre. The distinguishing signal is the
--      SQLSTATE: after the fix the create branch answers 22023 (REGION_REQUIRED) when
--      no branch was supplied, and a call that never resolved would answer 42883
--      instead. A test that only asserted "it raises" would pass on the broken file.
--
--   2. A supervisor who holds ADMIN_REGION_ASSIGN for one region cannot assign in
--      another through `admin_assign_region_by_id`, and can assign inside the region
--      the code covers. This is 658's guard surviving 1414's rewrite of
--      `_admin_exec_region`; the catalog check in the probe proves the line is there,
--      and this proves it refuses.
--
-- Everything rolls back, so the file leaves the database as it found it.

BEGIN;

SELECT plan(7);

CREATE TEMP TABLE zz1414p ON COMMIT DROP AS
SELECT gen_random_uuid() AS owner, gen_random_uuid() AS admin_c,
       gen_random_uuid() AS admin_3, gen_random_uuid() AS member,
       gen_random_uuid() AS region_c, gen_random_uuid() AS region_d,
       gen_random_uuid() AS region_e;

-- The assertions below switch to `authenticated` and then read this table. A temp table
-- belongs to the session's own role, so a client role cannot read it without a grant - and
-- the earlier version of this file read it after the switch, which is why the error moved
-- from one line to the next when the read was moved instead of the cause being found.
GRANT SELECT ON zz1414p TO authenticated;

-- Fixture. handle_new_user writes the public.users rows on the auth.users insert, so
-- the roles are set with UPDATE; no authenticated role is assumed until the calls.
INSERT INTO auth.users(id, email)
SELECT owner, owner::text || '@zz1414p.invalid' FROM zz1414p
UNION ALL SELECT admin_c, admin_c::text || '@zz1414p.invalid' FROM zz1414p
UNION ALL SELECT admin_3, admin_3::text || '@zz1414p.invalid' FROM zz1414p
UNION ALL SELECT member, member::text || '@zz1414p.invalid' FROM zz1414p;

INSERT INTO public.users(id, email, role)
  SELECT id, email, 'customer' FROM auth.users
   WHERE id IN (SELECT owner FROM zz1414p UNION ALL SELECT admin_c FROM zz1414p
                UNION ALL SELECT admin_3 FROM zz1414p UNION ALL SELECT member FROM zz1414p)
  ON CONFLICT (id) DO NOTHING;
UPDATE public.users SET role = 'owner' WHERE id = (SELECT owner FROM zz1414p);
UPDATE public.users SET role = 'admin'
 WHERE id IN (SELECT admin_c FROM zz1414p UNION ALL SELECT admin_3 FROM zz1414p);

INSERT INTO public.regions(id, code, type, name_ar, name_en, parent_region_id)
SELECT region_c, 'zz1414p-c', 'country', 'zz1414p C', 'zz1414p C', NULL FROM zz1414p
UNION ALL
SELECT region_d, 'zz1414p-d', 'governorate', 'zz1414p D', 'zz1414p D', region_c FROM zz1414p
UNION ALL
SELECT region_e, 'zz1414p-e', 'governorate', 'zz1414p E', 'zz1414p E', region_c FROM zz1414p;

-- admin_c runs C and its descendants; admin_3 sits under admin_c with no assignment of
-- its own; the member is a plain customer about to be promoted.
INSERT INTO public.admin_management(admin_id, supervisor_id, is_active, created_by)
SELECT admin_c, owner, true, owner FROM zz1414p
UNION ALL
SELECT admin_3, admin_c, true, owner FROM zz1414p;

INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
SELECT admin_c, region_c, 'descendants', owner FROM zz1414p;

-- ADMIN_CREATE unscoped satisfies the executor's create check so the region rule is
-- what the promotion cases measure; ADMIN_REGION_ASSIGN for D only is the grant the
-- assignment cases measure.
INSERT INTO public.admin_permission_grants(admin_id, permission, granted_by, region_id)
SELECT admin_c, 'ADMIN_CREATE', owner, NULL FROM zz1414p
UNION ALL
SELECT admin_c, 'ADMIN_REGION_ASSIGN', owner, region_d FROM zz1414p;

-- ── 1. one signature, and it is the four-argument one ────────────────────────
SELECT ok(to_regprocedure('public.assign_admin_role(text,text,text)') IS NULL,
          'the three-argument assign_admin_role is gone, so no caller can resolve to it');
SELECT ok(to_regprocedure('public.assign_admin_role(text,text,uuid,text)') IS NOT NULL,
          'the four-argument assign_admin_role is the only promotion signature');

-- ── 2. the wrapper resolves, and its create branch refuses without a region ──
-- Cases 2 and 3 go through admin_promote_and_configure_member, which 534 made
-- owner-only, so the claim here is the owner's. Case 4 goes back to admin_c for
-- the grant guard, which is the country-admin door.
SELECT set_config('request.jwt.claim.sub', (SELECT owner::text FROM zz1414p), true);

SELECT throws_ok(
  format('SELECT public.admin_promote_and_configure_member(%L::uuid, %L, NULL::uuid, NULL::text[])',
         (SELECT member FROM zz1414p)::uuid, 'admin'),
  '22023', NULL,
  'a promotion through the member operations RPC with no branch answers REGION_REQUIRED, not undefined_function: the call resolved to the four-argument form');

-- ── 3. the same call with a branch in the caller''s scope promotes and assigns ─
SELECT lives_ok(
  format('SELECT public.admin_promote_and_configure_member(%L::uuid, %L, %L::uuid, NULL::text[])',
         (SELECT member FROM zz1414p)::uuid, 'admin', (SELECT region_d FROM zz1414p)::uuid),
  'the same RPC promotes the member when the caller supplies a branch inside their scope');

-- the assertion reads the tree as the session's own role, before the switch below: RLS
-- hides these rows from the authenticated admin that ran the promote, and a superuser
-- reads past it. No role switch has happened yet in this file, so there is nothing to
-- reset from - the previous version's RESET ROLE was a no-op above a comment describing a
-- transition the file never made.
SELECT ok(
  EXISTS (SELECT 1 FROM public.admin_region_assignments a
           WHERE a.admin_id = (SELECT member FROM zz1414p)::uuid
             AND a.region_id = (SELECT region_d FROM zz1414p)::uuid),
  'the promoted admin carries the branch the promotion was given');
SELECT set_config('role', 'authenticated', true);
SELECT set_config('request.jwt.claim.sub', (SELECT admin_c::text FROM zz1414p), true);

-- ── 4. the 658 grant guard still refuses the uncovered region, and only it ───
SELECT throws_ok(
  format('SELECT public.admin_assign_region_by_id(%L, %L::uuid)',
         (SELECT admin_3 FROM zz1414p), (SELECT region_e FROM zz1414p)::uuid),
  '42501', NULL,
  'a supervisor holding ADMIN_REGION_ASSIGN for D cannot assign in E after 1414');

SELECT lives_ok(
  format('SELECT public.admin_assign_region_by_id(%L, %L::uuid)',
         (SELECT admin_3 FROM zz1414p), (SELECT region_d FROM zz1414p)::uuid),
  'the same supervisor can assign inside the region their code covers');

SELECT * FROM finish();
ROLLBACK;
