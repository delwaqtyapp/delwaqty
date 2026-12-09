-- pgrst_db_schemas_no_net_realtime_test.sql
--
-- Guard: `net` and `realtime` must never appear in the exposed schema set.
--
-- What protects these schemas is PostgREST, not the grants. The tables
-- net._http_response and net.http_request_queue, and realtime.subscription,
-- are owned by supabase_admin and carry PUBLIC grants our applier
-- (postgres, not a member of supabase_admin) cannot remove (42501). The
-- only thing keeping them out of reach is that PostgREST does not expose
-- the `net` or `realtime` schema — i.e. no pgrst.* setting in
-- pg_db_role_setting names them. This test reads that setting as the
-- database holds it and fails loudly the day someone changes it.
--
-- This test does NOT claim the change is impossible. A check that catches
-- a change is not the same as the change being impossible, and this file
-- says so rather than writing "fixed" anywhere.
--
-- This test asserts on the setting (state), never on source text (R13):
-- it reads pg_db_role_setting, not a function body or a policy qual.
-- It runs in the existing supabase/tests step by discovery (no CI entry
-- needed). It is not tied to a migration, so it carries no migration
-- number; the name is the guard, not a migration.

begin;

select plan(2);

-- A1: no pgrst.* setting names the `net` schema.
-- A setting names a schema when the schema appears as a token in its
-- value: comma-separated, whitespace and quotes stripped, compared
-- case-insensitively. Substring matching would false-positive on words
-- containing "net"; token matching does not. The check covers every
-- pgrst.* setting on every role and every database, not only
-- pgrst.db_schemas and not only the authenticator role, because the
-- exposed set is whatever any pgrst.* setting names anywhere.
with offenders as (
  select
    case when s.setrole = 0 then 'ALL ROLES'
         else (select rolname from pg_roles where oid = s.setrole) end as role_name,
    case when s.setdatabase = 0 then 'ALL DATABASES'
         else (select datname from pg_database where oid = s.setdatabase) end as db_name,
    split_part(cfg, '=', 1) as setting_name,
    substring(cfg from position('=' in cfg) + 1) as setting_value
  from pg_db_role_setting s,
       unnest(s.setconfig) as cfg
  where split_part(cfg, '=', 1) like 'pgrst.%'
    and exists (
      select 1
      from unnest(string_to_array(substring(cfg from position('=' in cfg) + 1), ',')) as tok
      where btrim(tok, ' "') ilike 'net'
    )
)
select ok(
  (select count(*) from offenders) = 0,
  'A1: no pgrst.* setting in pg_db_role_setting names the net schema'
  || coalesce(
       (select ' — offenders: ' || string_agg(
          format('%s=%s (role %s, db %s)', setting_name, setting_value, role_name, db_name),
          '; ')
        from offenders),
       '')
);

-- A2: no pgrst.* setting names the `realtime` schema. Same shape as A1:
-- the realtime.subscription table carries anon/authenticated SELECT and a
-- claims jsonb column holding other subscribers' JWT claims, and its
-- grants are platform-owned the same way, so the same setting is the
-- only thing keeping it out of the exposed set.
with offenders as (
  select
    case when s.setrole = 0 then 'ALL ROLES'
         else (select rolname from pg_roles where oid = s.setrole) end as role_name,
    case when s.setdatabase = 0 then 'ALL DATABASES'
         else (select datname from pg_database where oid = s.setdatabase) end as db_name,
    split_part(cfg, '=', 1) as setting_name,
    substring(cfg from position('=' in cfg) + 1) as setting_value
  from pg_db_role_setting s,
       unnest(s.setconfig) as cfg
  where split_part(cfg, '=', 1) like 'pgrst.%'
    and exists (
      select 1
      from unnest(string_to_array(substring(cfg from position('=' in cfg) + 1), ',')) as tok
      where btrim(tok, ' "') ilike 'realtime'
    )
)
select ok(
  (select count(*) from offenders) = 0,
  'A2: no pgrst.* setting in pg_db_role_setting names the realtime schema'
  || coalesce(
       (select ' — offenders: ' || string_agg(
          format('%s=%s (role %s, db %s)', setting_name, setting_value, role_name, db_name),
          '; ')
        from offenders),
       '')
);

select * from finish(true);
rollback;
