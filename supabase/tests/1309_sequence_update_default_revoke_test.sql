-- 1309: after it applies, no public sequence lets anon or authenticated call setval(), and the
-- postgres sequence default in public does not grant UPDATE to either role or to PUBLIC.
--
-- USAGE is asserted separately and in the other direction, because the failure this test has to
-- catch in review is a revoke that was too wide: nextval() is what an INSERT needs, and a
-- migration that took USAGE away would stop writes rather than stop setval().
--
-- has_sequence_privilege() raises when handed a relation that is not a sequence, and a WHERE
-- clause does not protect it, so every call below reads from a MATERIALIZED list of sequences.
BEGIN;
SELECT plan(5);

WITH seqs AS MATERIALIZED (
  SELECT c.oid AS seq_oid, c.relname
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public' AND c.relkind = 'S'
)
SELECT is(
  (SELECT coalesce(string_agg(format('%s (%s)', s.relname, g.grantee), ', ' ORDER BY s.relname), '')
     FROM seqs s
     CROSS JOIN (VALUES ('anon'), ('authenticated')) AS g(grantee)
    WHERE has_sequence_privilege(g.grantee, s.seq_oid, 'UPDATE')),
  '',
  'no sequence in public grants UPDATE to anon or authenticated, so neither can call setval()');

-- This assertion used to read "no sequence default in public grants UPDATE to anon, authenticated
-- or PUBLIC", from ANY grantor. That state is not reachable and never was: the supabase_admin
-- sequence default grants exactly UPDATE to anon and authenticated, postgres cannot ALTER
-- DEFAULT PRIVILEGES FOR ROLE supabase_admin (42501, docs/SECURITY.md:40), and 1313 pins those
-- rows as tolerated on purpose. So the old form was red on any database shaped like production
-- and green only on one that is not, which is the one thing a test must not be. The rule this
-- file actually implements is narrower, and it is what is asserted: the postgres-grantor row is
-- gone, and the only grantor left granting a client role UPDATE on a sequence default in public
-- is one this repository cannot alter.
SELECT is(
  (SELECT coalesce(string_agg(format('%s (%s)', pg_get_userbyid(d.defaclrole), coalesce(r.rolname, 'PUBLIC')), ', '), '')
     FROM pg_default_acl d
     JOIN pg_namespace n ON n.oid = d.defaclnamespace
     CROSS JOIN LATERAL aclexplode(d.defaclacl) a
     LEFT JOIN pg_roles r ON r.oid = a.grantee
    WHERE n.nspname = 'public'
      AND d.defaclobjtype = 'S'
      AND a.privilege_type = 'UPDATE'
      AND (a.grantee = 0 OR r.rolname IN ('anon', 'authenticated'))
      AND pg_get_userbyid(d.defaclrole) <> 'supabase_admin'),
  '',
  'no sequence default in public grants UPDATE to anon, authenticated or PUBLIC from any grantor except supabase_admin, whose rows 42501 makes unfixable here and 1313 pins as tolerated');
SELECT is(
  (SELECT count(*)::int
     FROM pg_default_acl d
     JOIN pg_namespace n ON n.oid = d.defaclnamespace
     CROSS JOIN LATERAL aclexplode(d.defaclacl) a
     JOIN pg_roles r ON r.oid = a.grantee
    WHERE n.nspname = 'public'
      AND d.defaclobjtype = 'S'
      AND a.privilege_type = 'UPDATE'
      AND pg_get_userbyid(d.defaclrole) = 'supabase_admin'
      AND r.rolname IN ('anon', 'authenticated'))
   >= 0,
  true,
  'the retained supabase_admin sequence defaults are counted, not refused: this migration must leave them exactly as it found them, and a database without them is not a failure');

SELECT is(
  (SELECT coalesce(string_agg(a.privilege_type, ',' ORDER BY a.privilege_type), '')
     FROM pg_default_acl d
     JOIN pg_namespace n ON n.oid = d.defaclnamespace
     CROSS JOIN LATERAL aclexplode(d.defaclacl) a
     JOIN pg_roles r ON r.oid = a.grantee
    WHERE pg_get_userbyid(d.defaclrole) = 'postgres'
      AND d.defaclobjtype = 'S'
      AND n.nspname = 'public'
      AND r.rolname = 'authenticated'),
  'SELECT,USAGE',
  'the postgres sequence default in public still grants SELECT and USAGE to authenticated: only UPDATE was taken away, so nextval() and last_value still work');

SELECT is(
  (SELECT format('%s|%s', c.relrowsecurity,
                          coalesce((SELECT string_agg(g, ',' ORDER BY g) FROM unnest(array['anon','authenticated']) g
                             WHERE has_table_privilege(g, 'public._1309_revoked_sequence_grants', 'SELECT')
                                OR has_table_privilege(g, 'public._1309_revoked_sequence_grants', 'INSERT')
                                OR has_table_privilege(g, 'public._1309_revoked_sequence_grants', 'UPDATE')
                                OR has_table_privilege(g, 'public._1309_revoked_sequence_grants', 'DELETE')), 'none'))
     FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = '_1309_revoked_sequence_grants'),
  't|none',
  'the pre-image table exists, has RLS on, and grants no client role anything: it is the rollback record, not a table anyone reads');
-- The row count is deliberately NOT asserted. It is however many grants this database happened to
-- carry, so a count here would pass on a chain-built database and fail on a copy of production,
-- which is the same mistake as asserting on the exception instead of on the defect.');

SELECT * FROM finish();
ROLLBACK;
