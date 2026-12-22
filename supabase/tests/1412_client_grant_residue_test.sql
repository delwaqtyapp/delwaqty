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
-- them from the allowlist and the other fires.
--
-- ONE TRANSACTION, AND THE ALLOWLIST IS PUT BACK BY THIS FILE RATHER THAN BY A ROLLBACK. E1 and E2
-- replace the allowlist for the length of this transaction, with two rows and then one row rather
-- than a copy of the shipping twelve. The shipping definition is saved first with
-- pg_get_functiondef and restored from it before G1, so the file does not depend on a rollback
-- landing in the right place - and G1 and G2 assert the restore happened: twelve tuples, and no row
-- naming the fixture. The first version of this file ran its last two assertions after a mid-file
-- rollback; no other file in this suite asserts after a rollback, and pgTAP's own bookkeeping cannot
-- be assumed to survive one, so the dependency is gone rather than bet on.
--
-- A3 is here because the revoke in the migration is a claim, and a claim in a comment is not a
-- check: PostgreSQL grants EXECUTE on a new function to PUBLIC unless something takes it away.
--
-- A4 AND A5 ARE HERE BECAUSE A3 CAN ONLY NAME TWO OF THE FOUR GRANTEES THE REVOKE NAMES. The revoke
-- takes EXECUTE from PUBLIC, anon, authenticated and service_role. has_function_privilege answers
-- about a role, and PUBLIC is not one, so A3 reads as covering the revoke while saying nothing about
-- the one grantee that is not a client role at all: service_role. A PUBLIC grant is not missed - if
-- PUBLIC holds EXECUTE then anon and authenticated do too, by inheritance, and A3 fires - but a
-- service_role grant is invisible to A3, because nothing in A3 asks about service_role. So A5 reads
-- the ACL rather than the privilege: no grantee-0 row, no service_role EXECUTE row, and no NULL acl,
-- which is the state in which PostgreSQL's own default has already handed EXECUTE to PUBLIC. A4 is
-- the precondition that stops A5 passing over an empty set - the three signatures resolve and
-- service_role exists - because an assertion whose population is missing reads exactly like one whose
-- population is clean.

begin;

select plan(19);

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

select is(
  (select count(*)::int
     from (values ('public._1412_client_grant_residue()'),
                  ('public._1412_allowed_residue()'),
                  ('public._1412_unexpected_residue()')) f(sig)
    where has_function_privilege('anon', f.sig, 'EXECUTE')
       or has_function_privilege('authenticated', f.sig, 'EXECUTE')),
  0,
  'A3: neither anon nor authenticated can execute any of the three functions, so the guard is not itself new client surface');

select is(
  (select count(*)::int
     from (values ('public._1412_client_grant_residue()'::regprocedure),
                  ('public._1412_allowed_residue()'::regprocedure),
                  ('public._1412_unexpected_residue()'::regprocedure)) f(oid)
    cross join pg_roles r
    where r.rolname = 'service_role'),
  3,
  'A4: the three functions resolve to real OIDs and service_role exists, so A5 measures a real population rather than an empty one');

select is(
  (select count(*)::int
     from pg_proc p
     join pg_roles r on r.rolname = 'service_role'
    where p.oid in ('public._1412_client_grant_residue()'::regprocedure,
                    'public._1412_allowed_residue()'::regprocedure,
                    'public._1412_unexpected_residue()'::regprocedure)
      and (p.proacl is null
           or exists (select 1 from aclexplode(p.proacl) a where a.grantee = 0)
           or exists (select 1 from aclexplode(p.proacl) a
                       where a.grantee = r.oid and a.privilege_type = 'EXECUTE'))),
  0,
  'A5: no acl row hands PUBLIC or service_role EXECUTE on any of the three functions, and none is left with a NULL acl - the revoke names four grantees and A3 can only name two');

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
-- The shipping allowlist is saved here and restored from this saved definition before G1. Not a copy
-- of the twelve rows: pg_get_functiondef returns what is installed, so there is nothing in this file
-- to go stale when the allowlist changes.
create temp table _1412_saved_allowlist as
  select pg_get_functiondef('public._1412_allowed_residue()'::regprocedure) as def;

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

-- ---------- G. the shipping allowlist is put back, and that is asserted ----------
do $restore_1412$
declare
  v_def text;
begin
  select def into v_def from _1412_saved_allowlist;
  execute v_def;
end
$restore_1412$;

select is(
  (select count(*)::int from public._1412_allowed_residue()),
  12,
  'G1: the shipping allowlist is twelve tuples again - E1 and E2 replaced it inside this transaction and this file restored it');

select is(
  (select count(*)::int from public._1412_allowed_residue()
    where object_name = 'public._1412_test_granted'),
  0,
  'G2: the restored allowlist does not name the fixture relation');


-- ---------- H. the default-ACL refusal, exercised through the query 1412 actually runs ----------
-- 1412's second refusal lives inside its DO block, and an applied migration is never edited, so this file
-- cannot call it. It carries a copy of the query instead, and tool/check_default_acl_query_copy.py proves the
-- copy is verbatim against the migration - which is the only thing that makes this a test of the real query
-- rather than of itself. The fixture is a default ACL in public, created inside this transaction and rolled
-- back with it, so the database is left as it was found.
create function pg_temp._1412_default_acl_refusal() returns text[] language plpgsql stable as $q$
declare
  v_defaults_bad text[];
begin
  SELECT array_agg(format('%s | %s | %s | %s', pg_get_userbyid(d.defaclrole), coalesce(n.nspname, '-'), CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END, a.privilege_type) ORDER BY 1, 2, 3, 4) INTO v_defaults_bad FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace CROSS JOIN LATERAL aclexplode(d.defaclacl) a WHERE pg_has_role(current_user, d.defaclrole, 'USAGE') AND (n.nspname = 'public' OR d.defaclnamespace = 0) AND a.privilege_type IN ('REFERENCES', 'TRIGGER') AND CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END IN ('anon', 'authenticated', 'PUBLIC');
  return v_defaults_bad;
end
$q$;

select is(
  pg_temp._1412_default_acl_refusal(),
  null::text[],
  'H1: no reachable default in public hands a client role REFERENCES or TRIGGER on this database, so the refusal is silent here - the state 1412 applied against');

alter default privileges for role current_user in schema public grant references on tables to authenticated;

select is(
  array_length(pg_temp._1412_default_acl_refusal(), 1),
  1,
  'H2: a default ACL in public granting a client role REFERENCES is measured by that query - the comparison is not dead on this database');

select matches(
  (pg_temp._1412_default_acl_refusal())[1],
  '^.+ \| public \| authenticated \| REFERENCES$',
  'H3: the measured row names grantor, schema, grantee and privilege, which is the shape the RAISE prints');

alter default privileges for role current_user in schema public revoke references on tables from authenticated;

select is(
  pg_temp._1412_default_acl_refusal(),
  null::text[],
  'H4: revoking that default silences it again, so H2 measured the fixture and not a comparison that matches everything');

select * from finish(true);

rollback;
