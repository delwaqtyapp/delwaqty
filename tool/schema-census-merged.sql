-- schema census, merged: one statement, one row of jsonb, deterministic order.
--
-- THIS SUPERSEDES schema_census_2026_12_10.sql AND schema-compare-catalogue.sql.
-- It is the union of what both covered, with the gaps the audit found closed. Run
-- this exact text against production and against the database CI builds from the
-- tree at 1290, then diff the two outputs:
--
--   psql "$URL" -X -q -A -t -f schema-census-merged.sql > side.json
--   jq -S . chain.json > chain.norm.json      # belt and braces; the text is already ordered
--   diff -u production.norm.json chain.norm.json
--
-- Read-only: every statement is a SELECT over catalogues. Nothing here writes,
-- creates a temporary object, or takes a lock beyond AccessShare.
--
-- WHAT THE AUDIT OF schema_census_2026_12_10.sql FOUND, and why this file exists:
--   * it had no default-ACL section at all (pg_default_acl appears nowhere), so the
--     category 1294 and 1295 exist for was invisible, and an absent category reads
--     as a clean one;
--   * it was scoped to schema public, and four of the eight default-ACL rows 1295
--     removes are in storage, so half its subject matter was outside the scope;
--   * it read indexes through pg_indexes, which does not expose indisvalid, so an
--     index left invalid by a failed CONCURRENTLY build looked identical to a good one;
--   * it had no extensions, no ownership, no sequences, and no schema-level ACLs.
--
-- WHAT IT DELIBERATELY DOES NOT INCLUDE
--   * Function and procedure BODIES (prosrc). Those are the money lane's 135-function
--     md5 comparison. Here a function is its identity and its properties only -
--     argument types, result, language, volatility, SECURITY DEFINER, owner and
--     proconfig, which is where a search_path lives.
--   * Row data. This is a schema census.
--   * Column-level ACLs (attacl) and per-column statistics targets: neither has ever
--     differed between these two databases, and both add noise. If a diff ever
--     points at a column privilege, add attacl then.
--
-- WHAT WILL DIFFER FOR REASONS THAT ARE NOT DEFECTS, and must be read as such:
--   * the meta block, if the two servers are different major versions (format_type
--     and pg_get_constraintdef are the two that differ in formatting only);
--   * whole schemas that only one side has (a CI stack carries auth, storage,
--     graphql, realtime, vault and cron; a production read may carry fewer);
--   * the extensions section, for the same reason.
--
-- Every list is ordered by a stable key, so a diff is a diff of the schema rather
-- than of the server's row order.
with ns as (
  select n.oid, n.nspname, n.nspowner, n.nspacl
    from pg_namespace n
   where n.nspname not like 'pg\_%'
     and n.nspname <> 'information_schema'
),
meta as (
  select jsonb_build_object(
    'server_version', current_setting('server_version'),
    'census_run_as', current_user,
    'session_user', session_user,
    'database', current_database()) as v
),
sc as (
  select jsonb_agg(jsonb_build_object(
           'schema', n.nspname,
           'owner', pg_get_userbyid(n.nspowner),
           'acl', n.nspacl::text) order by n.nspname) as v
    from ns n
),
ex as (
  select jsonb_agg(jsonb_build_object(
           'name', e.extname,
           'version', e.extversion,
           'schema', n.nspname) order by e.extname) as v
    from pg_extension e
    join pg_namespace n on n.oid = e.extnamespace
),
rel as (
  select jsonb_agg(jsonb_build_object(
           'rel', n.nspname || '.' || c.relname,
           'kind', c.relkind,
           'owner', pg_get_userbyid(c.relowner),
           'rls', c.relrowsecurity,
           'force_rls', c.relforcerowsecurity,
           'acl', c.relacl::text,
           'cols', (select jsonb_agg(jsonb_build_object(
                              'name', a.attname,
                              'type', format_type(a.atttypid, a.atttypmod),
                              'notnull', a.attnotnull,
                              'default', pg_get_expr(d.adbin, d.adrelid),
                              'identity', a.attidentity::text,
                              'generated', a.attgenerated::text,
                              'collation', (select co.collname from pg_collation co
                                             where co.oid = a.attcollation and co.collname <> 'default'))
                           order by a.attnum)
                      from pg_attribute a
                      left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
                     where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped)
         ) order by n.nspname, c.relname) as v
    from pg_class c
    join ns n on n.oid = c.relnamespace
   where c.relkind in ('r','v','m','p','f','S')
),
co as (
  select jsonb_agg(jsonb_build_object(
           'rel', con.conrelid::regclass::text,
           'name', con.conname,
           'type', con.contype::text,
           'validated', con.convalidated,
           'def', pg_get_constraintdef(con.oid)) order by con.conrelid::regclass::text, con.conname) as v
    from pg_constraint con
   where con.connamespace in (select oid from ns)
),
ix as (
  select jsonb_agg(jsonb_build_object(
           'index', n.nspname || '.' || ic.relname,
           'on', n.nspname || '.' || c.relname,
           'valid', i.indisvalid,
           'unique', i.indisunique,
           'primary', i.indisprimary,
           'def', pg_get_indexdef(i.indexrelid)) order by n.nspname, ic.relname) as v
    from pg_index i
    join pg_class c on c.oid = i.indrelid
    join pg_class ic on ic.oid = i.indexrelid
    join ns n on n.oid = c.relnamespace
),
po as (
  select jsonb_agg(jsonb_build_object(
           'rel', n.nspname || '.' || c.relname,
           'name', p.polname,
           'cmd', p.polcmd::text,
           'permissive', p.polpermissive,
           'roles', (select jsonb_agg(case when r = 0 then 'PUBLIC' else pg_get_userbyid(r) end order by 1)
                       from unnest(p.polroles) as r),
           'using', pg_get_expr(p.polqual, p.polrelid),
           'check', pg_get_expr(p.polwithcheck, p.polrelid))
         order by n.nspname, c.relname, p.polname) as v
    from pg_policy p
    join pg_class c on c.oid = p.polrelid
    join ns n on n.oid = c.relnamespace
),
tr as (
  select jsonb_agg(jsonb_build_object(
           'rel', t.tgrelid::regclass::text,
           'name', t.tgname,
           'enabled', t.tgenabled::text,
           'def', pg_get_triggerdef(t.oid)) order by t.tgrelid::regclass::text, t.tgname) as v
    from pg_trigger t
   where not t.tgisinternal
     and t.tgrelid in (select c.oid from pg_class c where c.relnamespace in (select oid from ns))
),
fn as (
  select jsonb_agg(jsonb_build_object(
           'schema', n.nspname,
           'name', p.proname,
           'args', pg_get_function_identity_arguments(p.oid),
           'returns', pg_get_function_result(p.oid),
           'kind', p.prokind::text,
           'lang', l.lanname,
           'secdef', p.prosecdef,
           'volatility', p.provolatile::text,
           'owner', pg_get_userbyid(p.proowner),
           'config', p.proconfig,
           'acl', p.proacl::text)
         order by n.nspname, p.proname, pg_get_function_identity_arguments(p.oid)) as v
    from pg_proc p
    join pg_language l on l.oid = p.prolang
    join ns n on n.oid = p.pronamespace
),
ty as (
  select jsonb_agg(jsonb_build_object(
           'schema', n.nspname,
           'name', t.typname,
           'kind', t.typtype::text,
           'base', case when t.typtype = 'd' then format_type(t.typbasetype, t.typtypmod) end,
           'notnull', case when t.typtype = 'd' then t.typnotnull end,
           'labels', case when t.typtype = 'e'
                          then (select jsonb_agg(e.enumlabel order by e.enumsortorder)
                                  from pg_enum e where e.enumtypid = t.oid) end,
           'attributes', case when t.typtype = 'c'
                              then (select jsonb_agg(jsonb_build_object(
                                            'name', a.attname,
                                            'type', format_type(a.atttypid, a.atttypmod)) order by a.attnum)
                                      from pg_attribute a
                                     where a.attrelid = t.typrelid and a.attnum > 0 and not a.attisdropped) end)
         order by n.nspname, t.typname) as v
    from pg_type t
    join ns n on n.oid = t.typnamespace
   where t.typtype in ('e','d','c')
     and (t.typtype <> 'c' or exists (select 1 from pg_class c
                                       where c.oid = t.typrelid and c.relkind = 'c'))
),
dacl as (
  -- The category the audit found missing. One row per owner, schema, object type,
  -- grantee and privilege, with PUBLIC named as grantee 0 rather than joined away:
  -- no role has oid 0, so a join to pg_roles drops it silently.
  select jsonb_agg(jsonb_build_object(
           'owner', pg_get_userbyid(d.defaclrole),
           'schema', coalesce(n.nspname, '*'),
           'objtype', d.defaclobjtype::text,
           'grantee', case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end,
           'privilege', a.privilege_type,
           'grantable', a.is_grantable)
         order by pg_get_userbyid(d.defaclrole),
                  coalesce(n.nspname, '*'),
                  d.defaclobjtype::text,
                  case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end,
                  a.privilege_type) as v
    from pg_default_acl d
    left join pg_namespace n on n.oid = d.defaclnamespace
    cross join lateral aclexplode(d.defaclacl) a
)
-- coalesce to '[]' rather than letting an empty category come out as null: a null and
-- a section somebody deleted from this file look the same in a diff, and "collected and
-- empty" has to be distinguishable from "not collected" for the answer to mean anything.
select jsonb_pretty(jsonb_build_object(
  'meta', (select v from meta),
  'schemas', coalesce(sc.v, '[]'::jsonb),
  'extensions', coalesce(ex.v, '[]'::jsonb),
  'relations', coalesce(rel.v, '[]'::jsonb),
  'constraints', coalesce(co.v, '[]'::jsonb),
  'indexes', coalesce(ix.v, '[]'::jsonb),
  'policies', coalesce(po.v, '[]'::jsonb),
  'triggers', coalesce(tr.v, '[]'::jsonb),
  'functions', coalesce(fn.v, '[]'::jsonb),
  'types', coalesce(ty.v, '[]'::jsonb),
  'default_acl', coalesce(dacl.v, '[]'::jsonb)))
from sc, ex, rel, co, ix, po, tr, fn, ty, dacl;
