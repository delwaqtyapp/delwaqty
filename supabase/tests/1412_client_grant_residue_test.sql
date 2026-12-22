-- 1412: the tripwire's comparison can match, and can fire. Both, or neither proves anything.
--
-- WHY THIS FILE EXISTS. The tripwire in 1412 refuses when the measured residue differs from an
-- allowlist of twelve tuples. Two ways that can be wrong and look identical from a green apply: the
-- allowlist never matches anything, so the comparison is dead and every residue reads as
-- unexpected - which is what the file's first version did with relation-granularity names built from
-- the search path - or the comparison matches everything, so nothing is ever refused. A green apply
-- proves neither. This file proves both directions with a fixture it creates and drops.
--
-- WHAT IT DOES NOT PROVE. That production's residue equals the allowlist. Only production can say
-- that, and the tripwire says it at apply time there.
--
-- THE MATCH DIRECTION IS SHOWN TWICE, because a literal probe and a measured row are not the same
-- claim. C1 shows the allowlist contains an allowlisted tuple - that is all it shows, and on its own
-- it does not show the comparison is live. E1 shows the comparison matching the fixture's own
-- measured tuples, through the shipping comparison function, with E2 as the control: remove one of
-- them from the allowlist and the other fires. E1 and E2 replace the allowlist INSIDE THIS FILE'S
-- TRANSACTION ONLY, with two rows and one row rather than a copy of the shipping twelve, and G1
-- asserts after the rollback that the shipping allowlist is twelve rows again - so a harness that
-- committed this file would go red here instead of quietly leaving a narrowed allowlist behind.

begin;

-- ---------- A. PUBLIC is visible, the name does not depend on the search path, and no client role
-- ----------    can execute the functions the guard is built from ----------
create table public._1412_test_granted(id int);

grant references on public._1412_test_granted to public;
grant trigger on public._1412_test_granted to authenticated;

select is(
  (select count(*)::int from public._1412_client_grant_residue()
    where object_name = 'public._1412_test_granted'
      and grantee = 'PUBLIC'
      and privilege = 'REFERENCES'),
  1,
  'A1: a GRANT ... TO PUBLIC is measured, named PUBLIC and schema-qualified - aclexplode reports grantee 0 and pg_get_userbyid(0) is a string, not NULL');

select is(
  (select count(*)::int from public._1412_client_grant_residue()
    where object_name = 'public._1412_test_granted'
      and grantee = 'authenticated'
      and privilege = 'TRIGGER'),
  1,
  'A2: the relation is named schema-qualified from the catalog, so the comparison does not depend on the session search_path');

-- A tripwire that hands a client role a new executable surface is the class of thing this file
-- exists to notice. PostgreSQL grants EXECUTE on a new function to PUBLIC, so the revoke in 1412 has
-- to be there and has to be checked here, not assumed from the file text.
select is(
  (select count(*)::int
     from (values ('public._1412_client_grant_residue()'),
                  ('public._1412_allowed_residue()'),
                  ('public._1412_unexpected_residue()')) f(sig)
    where has_function_privilege('anon', f.sig, 'EXECUTE')
       or has_function_privilege('authenticated', f.sig, 'EXECUTE')),
  0,
  'A3: neither anon nor authenticated can execute any of the three functions, so the guard is not itself new client surface');

-- ---------- B. the comparison FIRES on a row outside the allowlist ----------
select is(
  (select count(*)::int from public._1412_unexpected_residue()
    where object_name = 'public._1412_test_granted'),
  2,
  'B1: both fixture grants are outside the allowlist and both are reported, so the comparison can fire');

-- ---------- C. the allowlist holds what it says it holds, at tuple granularity ----------
-- What this shows: the allowlist CONTAINS an allowlisted tuple. What it does not show on its own: that
-- a measured row can match one - A2 is what shows the measured side names a relation identically, and
-- E1 is what shows the comparison matching measured rows.
select is(
  (select count(*)::int
     from (select 'public.spatial_ref_sys'::text as object_name, 'anon'::text as grantee,
                  'REFERENCES'::text as privilege) probe
    where not exists (select 1 from public._1412_allowed_residue() a
                       where a.object_name = probe.object_name
                         and a.grantee = probe.grantee
                         and a.privilege = probe.privilege)),
  0,
  'C1: the allowlist contains an allowlisted tuple - the allowlist side of the comparison names what it claims');

select is(
  (select count(*)::int
     from (values ('public.spatial_ref_sys', 'anon', 'MAINTAIN'),
                  ('public.spatial_ref_sys', 'service_role', 'REFERENCES'),
                  ('public.orders', 'anon', 'REFERENCES')) probe(object_name, grantee, privilege)
    where not exists (select 1 from public._1412_allowed_residue() a
                       where a.object_name = probe.object_name
                         and a.grantee = probe.grantee
                         and a.privilege = probe.privilege)),
  3,
  'C2: a new privilege, a new grantee, or a new relation on the same shape is outside the allowlist - the comparison is at tuple granularity');

-- ---------- D. the allowlist is exactly the twelve rows it claims ----------
select is(
  (select count(*)::int from public._1412_allowed_residue()),
  12,
  'D1: the allowlist is twelve tuples - three relations, two client roles, two privileges');

select is(
  (select count(distinct object_name)::int from public._1412_allowed_residue()),
  3,
  'D2: the allowlist names three relations');

-- ---------- E. the comparison MATCHES a MEASURED row, and the match is not a blanket ----------
-- The allowlist is replaced here for the length of this transaction, with the fixture's own two
-- measured tuples and nothing else. Not a copy of the shipping twelve: two rows, so a change to the
-- shipping allowlist cannot leave a stale copy in this file, and G1 checks the replacement did not
-- outlive the transaction.
create or replace function public._1412_allowed_residue()
returns table (object_name text, grantee text, privilege text)
language sql immutable
set search_path to 'public', 'pg_temp'
as $fn$
  -- TEMPORARY, INSIDE THIS FILE'S TRANSACTION ONLY. Exactly the fixture's measured tuples.
  select v.object_name, v.grantee, v.privilege
    from (values
      ('public._1412_test_granted', 'PUBLIC',        'REFERENCES'),
      ('public._1412_test_granted', 'authenticated', 'TRIGGER')
    ) as v(object_name, grantee, privilege)
$fn$;

select is(
  (select count(*)::int from public._1412_unexpected_residue()
    where object_name = 'public._1412_test_granted'),
  0,
  'E1: with the allowlist naming the fixture''s measured tuples, the comparison MATCHES them - a measured row can be allowed, so green and never-matched do not look the same');

create or replace function public._1412_allowed_residue()
returns table (object_name text, grantee text, privilege text)
language sql immutable
set search_path to 'public', 'pg_temp'
as $fn$
  -- TEMPORARY, INSIDE THIS FILE'S TRANSACTION ONLY. One of the fixture's two tuples, as the control.
  select v.object_name, v.grantee, v.privilege
    from (values
      ('public._1412_test_granted', 'PUBLIC',        'REFERENCES')
    ) as v(object_name, grantee, privilege)
$fn$;

select is(
  (select count(*)::int from public._1412_unexpected_residue()
    where object_name = 'public._1412_test_granted'),
  1,
  'E2: dropping one tuple from that allowlist makes exactly the other measured row fire - the match in E1 is not the comparison matching everything');

-- ---------- F. cleanup: the fixture never survives this file ----------
drop table public._1412_test_granted;

select is(
  (select count(*)::int from public._1412_client_grant_residue()
    where object_name = 'public._1412_test_granted'),
  0,
  'F1: the fixture table and its grants are gone, so this file leaves no residue of its own');

rollback;

-- ---------- G. the temporary allowlist did not outlive the transaction ----------
-- This runs after the rollback, in its own transaction, against the shipping function. If the harness
-- committed the block above, the allowlist is still one row and this goes red.
begin;

select is(
  (select count(*)::int from public._1412_allowed_residue()),
  12,
  'G1: the shipping allowlist is twelve tuples after the rollback - E1 and E2 replaced it only inside this file''s transaction');

select is(
  (select count(*)::int from public._1412_allowed_residue()
    where object_name = 'public._1412_test_granted'),
  0,
  'G2: the shipping allowlist does not name the fixture relation');

rollback;
