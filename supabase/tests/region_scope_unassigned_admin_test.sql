-- 358's rule, asserted against the chain instead of re-shipped as a migration.
--
-- WHAT THIS IS FOR. 1303's proposed _region_in_scope rewrite was a no-op: 358 closed that at
-- 358:19, 945 migrations ago, and the header of the file that was going to "fix" it described the
-- state 000_baseline.sql:2937-2960 left behind. The baseline treats an admin with no row in
-- public.admin_region_assignments as in scope of EVERYTHING - it returns true for them - and 358
-- replaced that with an early RETURN false when p_region_id IS NULL and no unassigned-admin
-- branch at all. So an unassigned admin is in scope of nothing.
--
-- An assertion of an invariant another migration already established does not need a number, a
-- rollback file and a place in every chain replay. It needs to run on every head, which is what
-- this file does: every .sql file under supabase/tests runs on the built database in CI because
-- it exists.
--
-- IT FAILS LOUDLY IN TWO WAYS. The behavioural assertions catch a body that starts treating an
-- unassigned admin as global again, and the last assertion reads the live body and names the
-- baseline branch itself, so a regression that happens to pass the behaviour on this fixture -
-- for instance a body that returns true for an unassigned admin only when some other condition
-- holds - still fails here rather than waiting for production to show it.
--
-- THE FIXTURE IS ROLLED BACK. The rows exist only inside this transaction, so the test leaves the
-- database as it found it. It builds them rather than relying on seeded data because regions is
-- empty on a chain-built database, and a test that skips when the table is empty is a test that
-- passes by absence.
BEGIN;
SELECT plan(5);

INSERT INTO public.regions (id, name) VALUES
  ('00000000-0000-0000-0000-000000000131', 'test-region-parent'),
  ('00000000-0000-0000-0000-000000000132', 'test-region-child');
UPDATE public.regions SET parent_region_id = '00000000-0000-0000-0000-000000000131'
 WHERE id = '00000000-0000-0000-0000-000000000132';

INSERT INTO public.users (id, email, role) VALUES
  ('00000000-0000-0000-0000-0000000001a1', 'unassigned-admin@test.invalid', 'admin'),
  ('00000000-0000-0000-0000-0000000001a2', 'assigned-admin@test.invalid',  'admin'),
  ('00000000-0000-0000-0000-0000000001a3', 'owner@test.invalid',           'owner');

INSERT INTO public.admin_region_assignments (admin_id, region_id, scope)
VALUES ('00000000-0000-0000-0000-0000000001a2', '00000000-0000-0000-0000-000000000131', 'self');

-- 1. THE RULE. An admin with no assignment, asked about a real region, is in scope of nothing.
SELECT is(
  public._region_in_scope('00000000-0000-0000-0000-0000000001a1',
                          '00000000-0000-0000-0000-000000000131'),
  false,
  'an unassigned admin is NOT in scope of a non-NULL region: 000_baseline treated them as global and 358:19 replaced that');

-- 2. The same admin, asked about a child region of the same tree: still nothing.
SELECT is(
  public._region_in_scope('00000000-0000-0000-0000-0000000001a1',
                          '00000000-0000-0000-0000-000000000132'),
  false,
  'an unassigned admin is not in scope of a descendant region either');

-- 3. Positive control. A function that returned false for everyone would pass 1 and 2 and be
--    useless, so an admin with a self assignment on the region must be in scope of it.
SELECT is(
  public._region_in_scope('00000000-0000-0000-0000-0000000001a2',
                          '00000000-0000-0000-0000-000000000131'),
  true,
  'an admin with a self assignment on a region IS in scope of that region, so the assertion above is not satisfied by a function that always returns false');

-- 4. The owner is in scope of everything, which is the one unconditional true in the body.
SELECT is(
  public._region_in_scope('00000000-0000-0000-0000-0000000001a3',
                          '00000000-0000-0000-0000-000000000131'),
  true,
  'the owner is in scope of any region');

-- 5. The body itself. This names the baseline branch rather than trusting four rows: "an admin with
--    no row in admin_region_assignments returns true" is written as a NOT EXISTS over that table
--    guarded by a role check, and its absence is what 358 established.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname = '_region_in_scope'
       AND p.prosrc ~* 'NOT\s+EXISTS\s*\(\s*SELECT 1\s+FROM public\.admin_region_assignments'
  ),
  'the live body of _region_in_scope carries no "admin with no assignments is global" branch, which is the 000_baseline shape 358 removed');

SELECT * FROM finish();
ROLLBACK;
