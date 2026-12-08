-- 1206_public_references_grants_revoked.sql
--
-- WHY THIS EXISTS. public still carries REFERENCES grants to anon and authenticated on
-- relations no client needs it on. REFERENCES is not a read privilege, and a reader who stops
-- at that sentence will decide this is cosmetic. It is not, and the three consequences below
-- are the reason this file exists rather than a note in a backlog.
--
--   1. NOTHING, IF THE GRANTEE CANNOT CREATE A TABLE. The grant is inert without CREATE on
--      some schema. That measurement has not been taken, so this file does not claim urgency:
--      it removes a privilege that is either inert or exploitable, and it is correct either way.
--
--   2. AN FK IS A READ ORACLE AGAINST RLS. If the grantee can create tables, it can point a
--      foreign key at a table it cannot select from, and a violating insert returns an error
--      naming the offending key. The constraint check runs as the referenced table's owner, not
--      through the client's row visibility, so the grantee learns whether a value exists in
--      rows RLS would never show it - one bit at a time, by error message.
--
--   3. AN FK IS A PERSISTENCE LEVER. A referencing table blocks DROP and TRUNCATE of the
--      referenced table until the referencing table goes. A grantee that can create tables can
--      pin a relation the operator is trying to change.
--
-- REFERENCES plus TRIGGER on the same relation would be worse than all three: TRIGGER lets the
-- holder attach a trigger function to the table's writes. This file does not claim to close
-- that, because the TRIGGER side has not been measured. It revokes REFERENCES only, which is
-- what was measured, and section 2 asserts only that.
--
-- WHAT IT DOES NOT DO. It leaves service_role and postgres alone: both are server-side roles
-- that need the privilege and neither is reachable from a client. It does not touch SELECT,
-- INSERT, UPDATE or DELETE - those are the product's surface and this file is not the place to
-- relitigate them.
--
-- THE RECORD. Section 0 writes every (relation, grantee) pair it is about to change into
-- supabase_migrations.object_snapshot before changing anything, so the rollback restores what
-- was found rather than what someone assumes was there.

-- 0. Record the pre-state: every public relation anon or authenticated holds REFERENCES on,
--    table-level and column-level, before this file touches anything.
DO $snapshot$
BEGIN
  INSERT INTO supabase_migrations.object_snapshot AS snap
        (version, object_kind, relname, object_name, present, definition)
  SELECT '1206', 'grant', format('%I.%I', n.nspname, c.relname),
         format('references_%s', g.rolname), true, NULL
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN (VALUES ('anon'), ('authenticated')) AS g(rolname)
   WHERE n.nspname = 'public'
     AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
     AND has_table_privilege(g.rolname, c.oid, 'REFERENCES')
  ON CONFLICT (version, object_kind, relname, object_name) DO UPDATE
     SET present = excluded.present, definition = excluded.definition, recorded_at = now();

  INSERT INTO supabase_migrations.object_snapshot AS snap
        (version, object_kind, relname, object_name, present, definition)
  SELECT '1206', 'column_grant', format('%I.%I', n.nspname, c.relname),
         format('%I_references_%s', a.attname, g.rolname), true, NULL
    FROM pg_attribute a
    JOIN pg_class c ON c.oid = a.attrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    CROSS JOIN (VALUES ('anon'), ('authenticated')) AS g(rolname)
   WHERE n.nspname = 'public'
     AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
     AND a.attnum > 0
     AND NOT a.attisdropped
     AND has_column_privilege(g.rolname, c.oid, a.attname, 'REFERENCES')
  ON CONFLICT (version, object_kind, relname, object_name) DO UPDATE
     SET present = excluded.present, definition = excluded.definition, recorded_at = now();
END
$snapshot$;

-- 1. Revoke. Table-level first, then any column-level grant that survives it.
REVOKE REFERENCES ON ALL TABLES IN SCHEMA public FROM anon, authenticated;

DO $columns$
DECLARE r record;
BEGIN
  FOR r IN SELECT format('%I.%I', n.nspname, c.relname) AS rel, a.attname, g.rolname
             FROM pg_attribute a
             JOIN pg_class c ON c.oid = a.attrelid
             JOIN pg_namespace n ON n.oid = c.relnamespace
             CROSS JOIN (VALUES ('anon'), ('authenticated')) AS g(rolname)
            WHERE n.nspname = 'public'
              AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
              AND a.attnum > 0
              AND NOT a.attisdropped
              AND has_column_privilege(g.rolname, c.oid, a.attname, 'REFERENCES')
  LOOP
    EXECUTE format('REVOKE REFERENCES (%I) ON %s FROM %I', r.attname, r.rel, r.rolname);
  END LOOP;
END
$columns$;

-- 2. Postcheck: assert only what this file performed - that no REFERENCES grant to anon or
--    authenticated remains in public, at either level. It names what it finds and refuses;
--    it does not silently pass on a partial revoke.
DO $postcheck$
DECLARE
  v_table text := '';
  v_col   text := '';
  n_table int := 0;
  n_col   int := 0;
  r record;
BEGIN
  FOR r IN SELECT format('%I.%I', n.nspname, c.relname) AS rel, g.rolname
             FROM pg_class c
             JOIN pg_namespace n ON n.oid = c.relnamespace
             CROSS JOIN (VALUES ('anon'), ('authenticated')) AS g(rolname)
            WHERE n.nspname = 'public'
              AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
              AND has_table_privilege(g.rolname, c.oid, 'REFERENCES')
  LOOP
    n_table := n_table + 1;
    v_table := v_table || format(' %s->%s', r.rel, r.rolname);
  END LOOP;

  FOR r IN SELECT format('%I.%I', n.nspname, c.relname) AS rel, a.attname, g.rolname
             FROM pg_attribute a
             JOIN pg_class c ON c.oid = a.attrelid
             JOIN pg_namespace n ON n.oid = c.relnamespace
             CROSS JOIN (VALUES ('anon'), ('authenticated')) AS g(rolname)
            WHERE n.nspname = 'public'
              AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
              AND a.attnum > 0
              AND NOT a.attisdropped
              AND has_column_privilege(g.rolname, c.oid, a.attname, 'REFERENCES')
  LOOP
    n_col := n_col + 1;
    v_col := v_col || format(' %s.%s->%s', r.rel, r.attname, r.rolname);
  END LOOP;

  IF n_table > 0 THEN
    RAISE EXCEPTION '1206: % relation(s) still grant REFERENCES to anon or authenticated:%', n_table, v_table;
  END IF;
  IF n_col > 0 THEN
    RAISE EXCEPTION '1206: % column(s) still grant REFERENCES to anon or authenticated:%', n_col, v_col;
  END IF;
END
$postcheck$;
