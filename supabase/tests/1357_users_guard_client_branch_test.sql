-- 1357: the client branch of users_guard_account_fields does not depend on a JWT
-- subject being present.
--
-- WHY RLS IS SWITCHED OFF IN THIS FILE. With row level security on, both UPDATE
-- policies on public.users are false without a subject (own row needs
-- auth.uid(), users_update_admin needs is_admin(), which is auth.uid()-based), so
-- the UPDATE matches no row, a BEFORE UPDATE trigger never fires, and every body
-- looks safe - the guard would pass this file by never running. The world the
-- guard exists for is the one where a policy on this table stops keying on
-- auth.uid(); there the row is visible and the trigger decides. Case 1 builds that
-- world for the length of one transaction, so the assertion is about the guard
-- rather than about RLS hiding the row, and case 3 puts RLS back.
--
-- What the file is red on: with 797's body installed (md5 098b86765b44c5b65cde6da2782088b9,
-- length 4811) case 2 does not raise at all and case 4 finds role = 'owner'. The
-- subjectless client promotes itself, which is the escalation in one line.
begin;
select plan(7);

do $$
declare
  v_target uuid := '13570000-0000-0000-0000-000000000001';
  v_other  uuid := '13570000-0000-0000-0000-000000000002';
begin
  insert into auth.users(id, email) values (v_target, 'target@1357.i'), (v_other, 'other@1357.i')
    on conflict (id) do nothing;
  insert into public.users(id, email, role, account_status, status, user_type)
  values (v_target, 'target@1357.i', 'customer', 'active', 'active', 'customer'),
         (v_other,  'other@1357.i',  'customer', 'active', 'active', 'customer')
  on conflict (id) do update set role = 'customer', account_status = 'active', status = 'active';
end $$;

-- Case 1: the world the guard is for. No policy, no subject, row visible.
alter table public.users disable row level security;
set local role authenticated;
select set_config('request.jwt.claim.sub', '', true);

select ok(auth.uid() is null,
  '1357: the client case runs with no subject, so the guard cannot be leaning on one');

-- Case 2: red on 797's body, which returns NEW before any check and lets the row
-- change; green on 1357's, which asks current_user first.
select throws_ok(
  $q$update public.users set role = 'owner'
      where id = '13570000-0000-0000-0000-000000000001'$q$,
  'P0001',
  'Role is managed by the admin lifecycle RPCs',
  '1357: a subjectless authenticated UPDATE cannot write users.role');

-- Case 3: the discriminator. Same session, same table, a column the trigger does
-- not protect. This one must land, which proves the trigger is running and the
-- statement reached the row - so case 2's refusal is the trigger's, not the
-- absence of a row.
select lives_ok(
  $q$update public.users set full_name = '1357 probe'
      where id = '13570000-0000-0000-0000-000000000001'$q$,
  '1357: the same subjectless session updates a non-protected column, so the trigger is running');

reset role;

select is((select full_name from public.users where id = '13570000-0000-0000-0000-000000000001'),
  '1357 probe', '1357: the probe landed, so case 2 refused through the trigger and not through RLS');
select is((select role from public.users where id = '13570000-0000-0000-0000-000000000001'),
  'customer', '1357: the role is still customer - on 797 this row reads owner');

-- Case 4: RLS back on, ordinary client with a subject. The guard as it already
-- worked, pinned so 1357 cannot have loosened it.
alter table public.users enable row level security;
set local role authenticated;
select set_config('request.jwt.claim.sub', '13570000-0000-0000-0000-000000000001', true);
select throws_ok(
  $q$update public.users set role = 'owner'
      where id = '13570000-0000-0000-0000-000000000001'$q$,
  'P0001',
  'Role is managed by the admin lifecycle RPCs',
  '1357: a client with a subject still cannot promote itself to owner');
reset role;

-- Case 5: the definer path is not locked out. The admin lifecycle RPCs run as the
-- function owner, so current_user is not authenticated and the branch is skipped;
-- asserted directly here, so a guard that refused everyone fails in CI rather
-- than in production.
do $$
begin
  update public.users set role = 'merchant' where id = '13570000-0000-0000-0000-000000000001';
  if (select role from public.users where id = '13570000-0000-0000-0000-000000000001') <> 'merchant' then
    raise exception '1357: the owner path could not write role';
  end if;
end $$;
select pass('1357: the owner path still writes users.role');

select * from finish();
rollback;
