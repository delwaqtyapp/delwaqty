\echo ==A_START
select 'T|'||c.relname||'|'||c.relkind::text||'|'||coalesce(nullif(a.grantee,0)::regrole::text,'PUBLIC')||'|'||a.privilege_type||'|'||a.is_grantable::text as line
from pg_class c
join pg_namespace n on n.oid=c.relnamespace and n.nspname='public'
cross join lateral aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a
where c.relkind in ('r','v','m','p','f','S') and a.grantee<>c.relowner
order by 1;
\echo ==A_END
\echo ==B_START
select 'C|'||c.relname||'|'||att.attname||'|'||coalesce(nullif(a.grantee,0)::regrole::text,'PUBLIC')||'|'||a.privilege_type as line
from pg_attribute att
join pg_class c on c.oid=att.attrelid
join pg_namespace n on n.oid=c.relnamespace and n.nspname='public'
cross join lateral aclexplode(att.attacl) a
where att.attacl is not null and not att.attisdropped
order by 1;
\echo ==B_END
\echo ==C_START
select 'F|'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||')|'||coalesce(nullif(a.grantee,0)::regrole::text,'PUBLIC')||'|'||a.privilege_type as line
from pg_proc p
join pg_namespace n on n.oid=p.pronamespace and n.nspname='public'
cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
where a.grantee<>p.proowner
order by 1;
\echo ==C_END
\echo ==D_START
select 'R|'||c.relname||'|rls='||c.relrowsecurity::text||'|force='||c.relforcerowsecurity::text as line
from pg_class c join pg_namespace n on n.oid=c.relnamespace and n.nspname='public' where c.relkind in ('r','p')
union all
select 'P|'||tablename||'|'||policyname||'|'||cmd||'|'||coalesce(roles::text,'')||'|'||md5(coalesce(qual,'')||'~'||coalesce(with_check,'')) from pg_policies where schemaname='public'
order by 1;
\echo ==D_END
\echo ==E_START
select 'D|'||defaclrole::regrole::text||'|'||defaclobjtype::text||'|'||defaclacl::text as line from pg_default_acl order by 1;
\echo ==E_END
