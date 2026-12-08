-- 1150_anon_grant_tightening_test.sql
--
-- Run after 1150. Assertions only, no fixtures; rolled back.
--
-- What is pinned here is the shape of the grant surface after 1150: the three things the file
-- removes are gone, the one it deliberately keeps is kept where the target has it, and the one
-- it cannot change is probed as anon so the control actually in force is named. The
-- second half is conditional because the target differs: on a database built from this tree
-- 588 has already revoked anon's SELECT on restaurant_settings, so the grant is absent and this
-- file must not put it back; on production 588 has never run and the grant is the product
-- working as designed. What is unconditional is that 1150 does not change that answer, which
-- the migration's postcheck proves by comparing against the value its preflight recorded.
--
-- The PostGIS relations are absent on targets without PostGIS, so that one assertion skip
-- rather than fail there; the plan count stays fixed either way.

begin;

select plan(9);

-- ---------- A. the PostGIS relations: the effective control, probed as anon ----------
-- This file does not revoke here - it cannot, the relations are owned by supabase_admin and
-- the applier is postgres - so there is no privilege to assert. What there is, is the control
-- actually in force on production: a BEFORE row trigger that raises 42501 for anon. Probing
-- it as anon is the difference between "a grant exists" and "the grant does not let anyone
-- write", and it is the assertion that would fail if someone dropped the trigger while the
-- residue is still owed to a supabase_admin run.
-- pgTAP prints a TAP line as the RETURN VALUE of ok() and skip(), so an assertion called with
-- PERFORM inside a DO block is computed and discarded: the run plans for it and never prints it,
-- and finish() then fails the file on a plan mismatch. The probe stays in the block because it
-- has to switch role; the assertion comes out here, at top level, where its line is printed.
do $probe1150$
declare
  v_wrote boolean := false;
begin
  if to_regclass('public.spatial_ref_sys') is null then
    perform set_config('delwaqty.a1_probe', 'no postgis', true);
    return;
  end if;
  perform set_config('role', 'anon', true);
  begin
    update public.spatial_ref_sys set srtext = srtext where srid = 4326;
    v_wrote := true;
  exception when others then
    v_wrote := false;
  end;
  perform set_config('role', 'none', true);
  perform set_config('delwaqty.a1_probe', case when v_wrote then 'wrote' else 'refused' end, true);
end
$probe1150$;

select case current_setting('delwaqty.a1_probe', true)
         when 'no postgis' then skip('no postgis on this target', 1)
         else ok(current_setting('delwaqty.a1_probe') = 'refused',
                 'A1: anon cannot write spatial_ref_sys - the row trigger refuses it, which is the control the owed revoke would replace')
       end;

-- ---------- C. order_items ----------
-- Read through pg_class: where order_items is not there, the revoke above was skipped and there
-- is no grant to assert about. has_table_privilege(text, ...) raises 42P01 on an absent name.
select ok(not coalesce((select has_table_privilege('anon', 'public.order_items', 'select')
                          from pg_class where oid = to_regclass('public.order_items')), false),
          'C1: anon holds no SELECT on order_items, where the table is there to hold it');

-- ---------- D. service_reviews: the table is not the public surface ----------
-- D1 asserts the delta, not an absolute state, and the difference matters. 1150 does not drop
-- service_reviews_select_public: the drop is 588's, gated on the combined build being adopted,
-- because this file does not revoke anon's SELECT on the table and a build that predates the
-- view reads it. So on a restored production database that policy is present, and an assertion
-- that it is absent would fail there and point the reader at the destructive change this file
-- refuses to make. What 1150 does guarantee is that it did not change the answer, and it
-- recorded the answer it found in the snapshot before it ran.
select is(
  exists (select 1 from pg_policy
           where polrelid = to_regclass('public.service_reviews')
             and polname = 'service_reviews_select_public'),
  (select s.present
     from supabase_migrations.object_snapshot s
    where s.version = '1150' and s.object_kind = 'policy_unchanged'
      and s.relname = 'public.service_reviews'
      and s.object_name = 'service_reviews_select_public'),
  'D1: service_reviews_select_public is present exactly as 1150 recorded finding it - this file does not drop it, and on a database where 588 ran first it is already gone');

select ok(
  coalesce((select has_table_privilege('anon', 'public.service_reviews_public', 'select')
              from pg_class where oid = to_regclass('public.service_reviews_public')), false),
  'D2: the public review surface is the view, and anon can read it');

select ok(
  not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'service_reviews_public'
       and column_name in ('user_id', 'booking_id')),
  'D3: the view does not expose user_id or booking_id, which is why it is the surface');

-- ---------- E. restaurant_settings: the grant is preserved, not set ----------
-- Not "anon keeps SELECT": on a database built from this tree 588 has already revoked it, and
-- on production 588 has never run, so the grant's value differs by database and is not this
-- file's to fix. What the file guarantees is that it does not change that answer, and what
-- must hold either way is the coupling: a grant with no policy that admits anon is a deny, so
-- where anon can read the table the deliberate policy has to be there.
select ok(
  not coalesce((select has_table_privilege('anon', 'public.restaurant_settings', 'select')
                  from pg_class where oid = to_regclass('public.restaurant_settings')), false)
  or exists (
    select 1 from pg_policy
     where polrelid = to_regclass('public.restaurant_settings')
       and polname = 'restaurant_settings_select_public'),
  'E1: if anon can read restaurant_settings, the policy that admits it is the deliberate one');

select ok(
  not exists (
    select 1 from pg_policy
     where polrelid = to_regclass('public.restaurant_settings')
       and 0 = any (polroles)
       and polname <> 'restaurant_settings_select_public'),
  'E2: no public policy on restaurant_settings other than the deliberate one');

-- ---------- F. the duplicate ----------
select ok(
  not exists (select 1 from pg_policy where polrelid = to_regclass('public.restaurant_settings') and polname = 'rs_view'),
  'F1: rs_view, the duplicate of restaurant_settings_select_public, is gone');

-- ---------- G. the record the rollback depends on ----------
-- 1150's rollback restores what this table says it found and refuses without it, so the table
-- holding those rows is part of what this migration promises, not an implementation detail.
select ok(
  (select count(*) from supabase_migrations.object_snapshot where version = '1150') = 5,
  'G1: 1150 recorded the five objects it can change, so its rollback restores what it found rather than inferring it');

select * from finish(true);
rollback;
