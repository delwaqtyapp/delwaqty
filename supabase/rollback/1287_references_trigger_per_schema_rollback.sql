-- Rollback for migration 1287: put back exactly what 1287 recorded, and nothing else.
--
-- 1287 wrote five small tables before it changed anything:
--   _1287_revoked         the (schema, relation, grantee, privilege, column) rows it revoked,
--                         with each relation's oid as it was
--   _1287_pin_before      the pin rows as they stood before the re-pin
--   _1287_default_before  the applier's default ACL rows in public it dropped
--   _1287_surface_before  the access surface each pinned table had to read like
--   _1287_applier         the role that applied 1287
--
-- The rollback restores those rows and only those rows, with the same three refusals 906's
-- rollback carries, because each means the state being reversed is no longer the state 1287
-- created: a pin that had already drifted, a session that is not the role that applied 1287, and
-- a record that does not agree with the live surface.
--
-- ONE THING TO KNOW BEFORE RUNNING IT, and it is the difference between this file and 906's: on a
-- database where 906 ran first - every fresh install, including CI - 1287 found nothing to revoke,
-- recorded nothing, and moved no pin. Rolling 1287 back there has nothing of its own to restore, and
-- the grant block says so with a NOTICE and lets the rollback succeed. That is deliberate in both
-- directions: a rollback that fails when there is nothing to do is a broken rollback, and operators
-- who learn to ignore rollback failures ignore the ones that matter. What it must not do is claim a
-- restore it did not make, so the NOTICE names where the surface actually went: the privileges in
-- that database were removed by 906, and 906's own rollback is what puts them back. Rolling back
-- 1287 does not reverse 906 and does not pretend to. On production, where 906 is unapplied and 1287
-- did the work, this rollback is the whole reversal.
--
-- Refusals here are RAISE EXCEPTION, never ASSERT. plpgsql.check_asserts is a session setting, so an
-- ASSERT-based refusal is a comment in any session that has it off, and the file would then report
-- success having refused nothing. The eleven refusals below were ASSERT until 2026-12-09.
--
-- Proved is not the same as safe to run: rolling this back on production re-opens the client
-- REFERENCES/TRIGGER surface on every relation 1287 closed.

DO $reset$
BEGIN
  IF pg_catalog.pg_my_temp_schema() <> 0 THEN
    EXECUTE 'DROP TABLE IF EXISTS pg_temp._1287_rb_pre';
    EXECUTE 'DROP TABLE IF EXISTS pg_temp._1287_rb_complete';
  END IF;
END
$reset$;

DO $pre$
DECLARE
  v_drift    text;
  v_applier  text;
  v_replaced text;
BEGIN
  IF to_regclass('public._1287_revoked') IS NULL
     OR to_regclass('public._1287_pin_before') IS NULL
     OR to_regclass('public._1287_applier') IS NULL THEN
    RAISE EXCEPTION '1287 rollback: the 1287 records are missing, so there is no recorded state to restore';
  END IF;

  -- the function returns SETOF text: alias it before aggregating
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  IF v_drift IS NOT NULL THEN
    RAISE EXCEPTION '1287 rollback: a cashier policy pin had already drifted before this rollback (%); '
      'restoring the recorded pins would hide that change', v_drift;
  END IF;

  SELECT role_name INTO v_applier FROM public._1287_applier;
  IF v_applier IS NULL THEN
    RAISE EXCEPTION '1287 rollback: _1287_applier is empty, so the role whose default ACL 1287 dropped is unknown';
  END IF;
  IF current_user::text <> v_applier THEN
    RAISE EXCEPTION '1287 rollback: this session runs as %, and 1287 was applied by %. ALTER DEFAULT '
      'PRIVILEGES would restore the wrong role''s defaults and leave %''s revoked. Run the rollback '
      'as % or not at all.', current_user, v_applier, v_applier, v_applier;
  END IF;

  SELECT string_agg(DISTINCT r.schema_name || '.' || r.relname, ', ')
    INTO v_replaced
    FROM public._1287_revoked r
   WHERE to_regclass(format('%I.%I', r.schema_name, r.relname)) IS DISTINCT FROM r.rel_oid;
  IF v_replaced IS NOT NULL THEN
    RAISE EXCEPTION '1287 rollback: these relations are no longer the ones 1287 acted on, so they must '
      'not be given its grants: %', v_replaced;
  END IF;

  -- Every block below restores something. A refusal above raises, which aborts this block; a
  -- hand-run in psql then carries on to the next statement, so each later block checks this flag
  -- instead of trusting that the prechecks passed. After a refusal nothing is restored, and the
  -- records stay.
  EXECUTE 'CREATE TEMP TABLE IF NOT EXISTS _1287_rb_pre (ok boolean)';
  INSERT INTO _1287_rb_pre VALUES (true);
END
$pre$;

-- ─── the before dump: the ACL of every recorded relation as found ──────────
DROP TABLE IF EXISTS pg_temp._1287_acl_before;
CREATE TABLE pg_temp._1287_acl_before AS
SELECT format('%I.%I', r.schema_name, r.relname) AS rel,
       g.rolname AS grantee,
       p.privilege_type AS privilege
  FROM public._1287_revoked r
  JOIN pg_class c ON c.oid = to_regclass(format('%I.%I', r.schema_name, r.relname))
  CROSS JOIN LATERAL aclexplode(c.relacl) p
  JOIN pg_roles g ON g.oid = p.grantee;

-- the same dump for column-level ACLs, which relacl does not carry
DROP TABLE IF EXISTS pg_temp._1287_colacl_before;
CREATE TABLE pg_temp._1287_colacl_before AS
SELECT DISTINCT format('%I.%I', r.schema_name, r.relname) || '.' || a.attname AS col,
       g.rolname AS grantee,
       p.privilege_type AS privilege
  FROM (SELECT DISTINCT schema_name, relname FROM public._1287_revoked) r
  JOIN pg_class c ON c.oid = to_regclass(format('%I.%I', r.schema_name, r.relname))
  JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
  CROSS JOIN LATERAL aclexplode(a.attacl) p
  JOIN pg_roles g ON g.oid = p.grantee;

-- ─── 1. the privileges 1287 removed, one recorded privilege at a time ───────
DO $grant$
DECLARE
  r        record;
  v_count  int := 0;
  v_oid    oid;
  v_attnum int;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class
                  WHERE relnamespace = pg_catalog.pg_my_temp_schema()
                    AND relname = '_1287_rb_pre' AND relpersistence = 't') THEN
    RETURN;
  END IF;

  FOR r IN SELECT schema_name, relname, grantee, privilege, column_name, attnum, is_grantable, rel_oid
             FROM public._1287_revoked ORDER BY 1, 2, 3, 4, 5
  LOOP
    -- The relation has to be the one 1287 acted on at the moment the grant is made, not at
    -- the moment this file checked. A DROP and a CREATE under the same name between the
    -- two would hand the privilege to a relation 1287 never touched, and the preflight
    -- above cannot see that. So: read the oid, take ACCESS SHARE on the name, read it
    -- again under that lock, and grant only if it is still the recorded relation. ACCESS
    -- SHARE is what a SELECT takes and it conflicts with the ACCESS EXCLUSIVE that a DROP
    -- or an ALTER needs, so the name cannot be swapped between the second read and the
    -- GRANT. A zero-row SELECT is used rather than LOCK TABLE because the recorded set
    -- includes a view.
    v_oid := to_regclass(format('%I.%I', r.schema_name, r.relname));
    IF v_oid IS DISTINCT FROM r.rel_oid THEN
      RAISE EXCEPTION '1287 rollback: %.% is no longer the relation 1287 acted on (recorded oid %, now %), so '
        'the recovery records are kept and this rollback has not completed.',
        r.schema_name, r.relname, r.rel_oid, coalesce(v_oid::text, '(absent)');
    END IF;
    EXECUTE format('SELECT 1 FROM %I.%I LIMIT 0', r.schema_name, r.relname);
    v_oid := to_regclass(format('%I.%I', r.schema_name, r.relname));
    IF v_oid IS DISTINCT FROM r.rel_oid THEN
      RAISE EXCEPTION '1287 rollback: %.% was replaced while this rollback was granting on it (recorded oid '
        '%, now %), so the recovery records are kept and this rollback has not completed.',
        r.schema_name, r.relname, r.rel_oid, coalesce(v_oid::text, '(absent)');
    END IF;

    IF r.column_name = '' THEN
      EXECUTE format('GRANT %s ON TABLE %I.%I TO %I%s',
                     r.privilege, r.schema_name, r.relname, r.grantee,
                     CASE WHEN r.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
    ELSE
      -- a column-level grant the table-level revoke took with it. The column has to be
      -- the one 1287 acted on, not a column that carries the same name now: a table can be
      -- rebuilt with the columns in another order, or the recorded column dropped and a
      -- new one given its name, and granting on that one would give a privilege to
      -- something 1287 never touched. Checked under the same lock as the grant.
      SELECT a.attnum INTO v_attnum
        FROM pg_attribute a
       WHERE a.attrelid = v_oid AND a.attname = r.column_name
         AND a.attnum > 0 AND NOT a.attisdropped;
      IF v_attnum IS DISTINCT FROM r.attnum THEN
        RAISE EXCEPTION '1287 rollback: the recorded column %.% is no longer the one 1287 acted on (recorded '
          'attnum %, live %), so the recovery records are kept and this rollback has not completed.',
          r.relname, r.column_name, r.attnum, coalesce(v_attnum::text, '(absent)');
      END IF;
      EXECUTE format('GRANT %s (%I) ON TABLE %I.%I TO %I%s',
                     r.privilege, r.column_name, r.schema_name, r.relname, r.grantee,
                     CASE WHEN r.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
    END IF;
    v_count := v_count + 1;
  END LOOP;
  RAISE NOTICE '1287 rollback: re-granted % recorded grant rows', v_count;
  -- An apply that changed only the applier's default ACL leaves the relation record
  -- empty and is still reversible: the defaults block below restores it. Nothing
  -- recorded at all is a NOTICE, not a refusal - there is nothing to undo. Recorded
  -- rows of which none came back is the failure, and only that is.
  IF NOT EXISTS (SELECT 1 FROM public._1287_revoked)
     AND NOT EXISTS (SELECT 1 FROM public._1287_default_before) THEN
    -- Nothing of 1287's own to undo. That is the expected state on every database where 906 ran
    -- first, and it is not a failure: the surface those relations lost was removed by 906.
    RAISE NOTICE '1287 rollback: nothing of 1287''s own to restore - _1287_revoked is empty and no '
      'default ACL rows were recorded. On a database where 906 ran first that is the expected state: '
      '906 removed the surface, and 906''s rollback is what puts it back.';
  ELSIF EXISTS (SELECT 1 FROM public._1287_revoked) AND v_count = 0 THEN
    -- Rows were recorded and not one of them came back: the restore did not do its work.
    RAISE EXCEPTION '1287 rollback: _1287_revoked holds % recorded row(s) and none was granted back, '
      'so the restore did not do its work', (SELECT count(*) FROM public._1287_revoked);
  END IF;
END
$grant$;

-- ─── the after dump ────────────────────────────────────────────────────────
DROP TABLE IF EXISTS pg_temp._1287_acl_after;
CREATE TABLE pg_temp._1287_acl_after AS
SELECT format('%I.%I', r.schema_name, r.relname) AS rel,
       g.rolname AS grantee,
       p.privilege_type AS privilege
  FROM public._1287_revoked r
  JOIN pg_class c ON c.oid = to_regclass(format('%I.%I', r.schema_name, r.relname))
  CROSS JOIN LATERAL aclexplode(c.relacl) p
  JOIN pg_roles g ON g.oid = p.grantee;

DROP TABLE IF EXISTS pg_temp._1287_colacl_after;
CREATE TABLE pg_temp._1287_colacl_after AS
SELECT DISTINCT format('%I.%I', r.schema_name, r.relname) || '.' || a.attname AS col,
       g.rolname AS grantee,
       p.privilege_type AS privilege
  FROM (SELECT DISTINCT schema_name, relname FROM public._1287_revoked) r
  JOIN pg_class c ON c.oid = to_regclass(format('%I.%I', r.schema_name, r.relname))
  JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
  CROSS JOIN LATERAL aclexplode(a.attacl) p
  JOIN pg_roles g ON g.oid = p.grantee;

-- ─── 2. the default ACL rows 1287 dropped, for the role that applied it ─────
DO $defaults$
DECLARE
  r         record;
  v_applier text;
  v_count   int := 0;
  v_missing text;
  v_plain   text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class
                  WHERE relnamespace = pg_catalog.pg_my_temp_schema()
                    AND relname = '_1287_rb_pre' AND relpersistence = 't') THEN
    RETURN;
  END IF;

  SELECT role_name INTO v_applier FROM public._1287_applier;
  FOR r IN SELECT grantee, privileges, grantable FROM public._1287_default_before ORDER BY grantee LOOP
    IF array_length(r.privileges, 1) > 0 THEN
      EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA public GRANT %s ON TABLES TO %I',
                     v_applier, array_to_string(r.privileges, ', '), r.grantee);
    END IF;
    -- The grant option is part of what 1287 dropped. Without this the defaults come back
    -- one authority short, and nothing in the rest of the rollback would notice.
    IF array_length(r.grantable, 1) > 0 THEN
      EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA public GRANT %s ON TABLES TO %I WITH GRANT OPTION',
                     v_applier, array_to_string(r.grantable, ', '), r.grantee);
    END IF;
    v_count := v_count + 1;
  END LOOP;
  RAISE NOTICE '1287 rollback: restored % default ACL rows in public for %', v_count, v_applier;

  -- Proven, not assumed: every recorded privilege is back for that grantee, and every
  -- one that carried the grant option carries it again. Two checks, because they ask
  -- different questions and one of them used to be missing: `privileges` holds every
  -- privilege type and `grantable` only the ones with the grant option, so a check that
  -- unnests `grantable` alone never looks at a plain privilege. The plain check accepts a
  -- row whether or not it carries the grant option - a privilege granted WITH GRANT OPTION
  -- is the privilege - so it cannot refuse a correct restore.
  SELECT string_agg(d.grantee || ':' || gp, ', ' ORDER BY 1) INTO v_plain
    FROM public._1287_default_before d
    CROSS JOIN LATERAL unnest(d.privileges) AS gp
   WHERE NOT EXISTS (
           SELECT 1
             FROM pg_default_acl a
             LEFT JOIN pg_namespace n ON n.oid = a.defaclnamespace
             CROSS JOIN LATERAL aclexplode(a.defaclacl) p
             JOIN pg_roles g ON g.oid = p.grantee
            WHERE pg_get_userbyid(a.defaclrole) = v_applier
              AND n.nspname = 'public'
              AND g.rolname = d.grantee
              AND p.privilege_type = gp);
  IF v_plain IS NOT NULL THEN
    RAISE EXCEPTION '1287 rollback: these default ACL privileges did not come back: %', v_plain;
  END IF;

  SELECT string_agg(d.grantee || ':' || gp, ', ' ORDER BY 1) INTO v_missing
    FROM public._1287_default_before d
    CROSS JOIN LATERAL unnest(d.grantable) AS gp
   WHERE NOT EXISTS (
           SELECT 1
             FROM pg_default_acl a
             LEFT JOIN pg_namespace n ON n.oid = a.defaclnamespace
             CROSS JOIN LATERAL aclexplode(a.defaclacl) p
             JOIN pg_roles g ON g.oid = p.grantee
            WHERE pg_get_userbyid(a.defaclrole) = v_applier
              AND n.nspname = 'public'
              AND g.rolname = d.grantee
              AND p.privilege_type = gp
              AND p.is_grantable);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '1287 rollback: these default ACL grants did not come back with the grant option '
      '1287 dropped: %', v_missing;
  END IF;
END
$defaults$;

-- ─── 3. the pins, copied from the dump rather than recomputed ─────────────
DO $pin$
DECLARE
  v_rows   int;
  v_bad    text;
  v_absent text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class
                  WHERE relnamespace = pg_catalog.pg_my_temp_schema()
                    AND relname = '_1287_rb_pre' AND relpersistence = 't') THEN
    RETURN;
  END IF;

  UPDATE public.cashier_policy_pins p
     SET pin = b.pin, pinned_at = b.pinned_at
    FROM public._1287_pin_before b
   WHERE p.table_name = b.table_name
     AND (p.pin IS DISTINCT FROM b.pin OR p.pinned_at IS DISTINCT FROM b.pinned_at);
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RAISE NOTICE '1287 rollback: restored % pin rows from the pre-1287 dump', v_rows;

  -- Driven from the dump, not from the live table. A recorded row that is no longer in
  -- cashier_policy_pins produces nothing in a join that starts from the live table, so the
  -- check passed over a pin it had not restored. 1287 only UPDATEs pins, which is why the
  -- restore above is an UPDATE and not an INSERT; the missing row is therefore something
  -- that happened after 1287, this rollback cannot put it back, and it says so.
  SELECT string_agg(b.table_name, ', ' ORDER BY b.table_name) INTO v_absent
    FROM public._1287_pin_before b
   WHERE NOT EXISTS (SELECT 1
                       FROM public.cashier_policy_pins p
                      WHERE p.table_name = b.table_name);
  IF v_absent IS NOT NULL THEN
    RAISE EXCEPTION '1287 rollback: these recorded pins are no longer in cashier_policy_pins, '
      'so this rollback cannot restore them: %', v_absent;
  END IF;

  -- Both columns, because the restore above writes both. Comparing only `pin` passed a
  -- restore that put the value back and not the timestamp.
  SELECT string_agg(b.table_name, ', ' ORDER BY b.table_name) INTO v_bad
    FROM public._1287_pin_before b
    JOIN public.cashier_policy_pins p USING (table_name)
   WHERE p.pin IS DISTINCT FROM b.pin
      OR p.pinned_at IS DISTINCT FROM b.pinned_at;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '1287 rollback: these pins do not match the pre-1287 dump (pin or pinned_at): %', v_bad;
  END IF;
END
$pin$;

-- ─── 4. postcheck, then drop the bookkeeping ──────────────────────────────
DO $chk$
DECLARE
  v_missing  text;
  v_added    text[];
  v_removed  text[];
  v_coladded text[];
  v_colremoved text[];
  v_colrecorded text[];
  v_recorded text[];
  v_drift    text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class
                  WHERE relnamespace = pg_catalog.pg_my_temp_schema()
                    AND relname = '_1287_rb_pre' AND relpersistence = 't') THEN
    RETURN;
  END IF;

  -- every recorded privilege is held again
  SELECT string_agg(r.schema_name || '.' || r.relname
                    || CASE WHEN r.column_name = '' THEN '' ELSE '.' || r.column_name END
                    || ':' || r.grantee || ':' || r.privilege,
                    ', ' ORDER BY 1)
    INTO v_missing
    FROM public._1287_revoked r
   WHERE NOT (CASE WHEN r.column_name = ''
                   THEN has_table_privilege(r.grantee, format('%I.%I', r.schema_name, r.relname), r.privilege)
                   ELSE has_column_privilege(r.grantee, format('%I.%I', r.schema_name, r.relname),
                                             r.column_name, r.privilege)
              END);
  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION '1287 rollback: these recorded privileges did not come back: %', v_missing;
  END IF;

  -- the before/after dump, both directions: what the rollback added must be
  -- exactly the recorded rows, and it must have removed nothing.
  SELECT array_agg(x ORDER BY x) INTO v_added FROM (
    SELECT rel || ':' || grantee || ':' || privilege AS x FROM pg_temp._1287_acl_after
    EXCEPT
    SELECT rel || ':' || grantee || ':' || privilege FROM pg_temp._1287_acl_before) s;

  SELECT array_agg(x ORDER BY x) INTO v_recorded FROM (
    SELECT format('%I.%I', schema_name, relname) || ':' || grantee || ':' || privilege AS x
      FROM public._1287_revoked WHERE column_name = '') s;

  IF v_added IS DISTINCT FROM v_recorded THEN
    RAISE EXCEPTION '1287 rollback: the privileges this rollback added are not exactly the recorded '
      'rows; added: %; recorded: %', coalesce(array_to_string(v_added, ', '), '(none)'),
      coalesce(array_to_string(v_recorded, ', '), '(none)');
  END IF;

  -- the column-level grants, the same two-directional proof
  SELECT array_agg(x ORDER BY x) INTO v_coladded FROM (
    SELECT col || ':' || grantee || ':' || privilege AS x FROM pg_temp._1287_colacl_after
    EXCEPT
    SELECT col || ':' || grantee || ':' || privilege FROM pg_temp._1287_colacl_before) s;
  SELECT array_agg(x ORDER BY x) INTO v_colrecorded FROM (
    SELECT format('%I.%I', schema_name, relname) || '.' || column_name || ':' || grantee || ':' || privilege AS x
      FROM public._1287_revoked WHERE column_name <> '') s;
  IF v_coladded IS DISTINCT FROM v_colrecorded THEN
    RAISE EXCEPTION '1287 rollback: the column-level grants this rollback added are not exactly the '
      'recorded ones; added: %; recorded: %', coalesce(array_to_string(v_coladded, ', '), '(none)'),
      coalesce(array_to_string(v_colrecorded, ', '), '(none)');
  END IF;

  SELECT array_agg(x ORDER BY x) INTO v_colremoved FROM (
    SELECT col || ':' || grantee || ':' || privilege AS x FROM pg_temp._1287_colacl_before
    EXCEPT
    SELECT col || ':' || grantee || ':' || privilege FROM pg_temp._1287_colacl_after) s;
  IF v_colremoved IS NOT NULL THEN
    RAISE EXCEPTION '1287 rollback: the rollback removed column-level grants it did not record: %',
      array_to_string(v_colremoved, ', ');
  END IF;

  SELECT array_agg(x ORDER BY x) INTO v_removed FROM (
    SELECT rel || ':' || grantee || ':' || privilege AS x FROM pg_temp._1287_acl_before
    EXCEPT
    SELECT rel || ':' || grantee || ':' || privilege FROM pg_temp._1287_acl_after) s;
  IF v_removed IS NOT NULL THEN
    RAISE EXCEPTION '1287 rollback: the rollback removed privileges it did not record: %',
      array_to_string(v_removed, ', ');
  END IF;

  -- the function returns SETOF text: alias it before aggregating
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  IF v_drift IS NOT NULL THEN
    RAISE EXCEPTION '1287 rollback: a pin still drifts after the restore: %', v_drift;
  END IF;

  -- Reached only when every refusal above stayed silent. The cleanup below removes the
  -- records, and a hand-run without ON_ERROR_STOP carries on past a raised refusal to the
  -- next statement, so the cleanup needs a fact of its own to check rather than the
  -- absence of an error.
  EXECUTE 'CREATE TEMP TABLE IF NOT EXISTS _1287_rb_complete (done boolean)';
  INSERT INTO _1287_rb_complete VALUES (true);
END
$chk$;

-- The reader the record is built from is 1287's, not the schema's: pre-1287 there was
-- no such function, so the rollback takes it back out. Its EXECUTE is already
-- revoked from every client role, so nothing can have started depending on it.
-- The records are the only way back for a rollback that stopped short, so they go only
-- after a restore that actually finished. Under ON_ERROR_STOP a refusal never reaches
-- this point; a hand-run does, and dropping the records there would leave the operator
-- with a half-restored schema and nothing recording what 1287 had revoked.
DO $cleanup$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_class
                  WHERE relnamespace = pg_catalog.pg_my_temp_schema()
                    AND relname = '_1287_rb_complete' AND relpersistence = 't') THEN
    RAISE EXCEPTION '1287 rollback: the restore above did not complete, so public._1287_* and '
      'public._1287_live_grants() are kept: fix what it refused on and run it again. Dropping them by hand '
      'loses the record of what 1287 revoked.';
  END IF;

  DROP FUNCTION IF EXISTS public._1287_live_grants(oid);
  DROP TABLE public._1287_revoked;
  DROP TABLE public._1287_pin_before;
  DROP TABLE public._1287_default_before;
  DROP TABLE public._1287_surface_before;
  DROP TABLE public._1287_applier;
  DROP TABLE public._1287_acl_set_before;
END
$cleanup$;
