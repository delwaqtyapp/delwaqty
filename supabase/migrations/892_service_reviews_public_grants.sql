-- 892: close the one anon REFERENCES/TRIGGER grant that is ours to close.
--
-- 449's section 6 sweeps public for anon REFERENCES and TRIGGER. Twelve grant
-- rows survive on six relations. Five of those relations are extension objects
-- owned by supabase_admin, and no migration can revoke them: the applier is
-- postgres with is_superuser off, it is not the owner and not a member of the
-- owner role. 449 names those five as measured residue and asserts the list in
-- both directions.
--
-- The sixth is service_reviews_public: a view created by 587/588 and owned by
-- the role that applies migrations. That one is ours, and this file closes it.
--
-- Why nobody had found it: every sweep in this repo audits INSERT, UPDATE,
-- DELETE, TRUNCATE and MAINTAIN and stops there - 667's default-privilege sweep
-- and 864's relation sweep both do. REFERENCES and TRIGGER are the two
-- privileges nobody has ever looked at, so a view created after the last sweep
-- kept the grants the baseline dump gave it. The next sweep someone writes
-- should start from all seven privileges and not from the five.
--
-- Only this relation. The same two privileges from anon and authenticated on
-- everything else a migration can reach - 116 relations in public, two in
-- supabase_functions, and the applier's default ACL in public - are 906's, which
-- also re-pins the pinned set that a revoke there moves. This file stays about
-- the one view.
--
-- THE RE-PIN RULE. The 471 pin hash covers the view's whole access surface:
-- every policy, the RLS flags, and the table and column privileges of anon and
-- authenticated. A revoke moves that hash, so a database that pins this view
-- needs its pin re-taken. Re-taking it from whatever the database says would
-- launder any other change made to the same view - a concurrent grant, an edited
-- policy - into the approved baseline, and cashier_policy_pin_drift() would stop
-- reporting it. So the re-pin is gated: this file reads the surface before the
-- revoke, computes what the surface must look like after it, and refuses if the
-- live surface differs from that in any way. A mismatch prints the recorded pin,
-- the live pin and both surfaces side by side, and the re-pin only happens when
-- the difference is exactly the two privileges this file removed.
--
-- What the file leaves behind: public._892_revoked records the (grantee,
-- privilege) pairs it actually removed, and public._892_pin_before records the
-- pin row as it stood, so the rollback restores exactly those and recomputes
-- nothing. Both are the applier's alone, both carry RLS as well as the revokes,
-- and neither is ever overwritten: a replay of this file refuses.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ─── replay guard ─────────────────────────────────────────────────────────
-- _892_pin_before is the baseline the rollback restores. A second run would
-- replace it with a snapshot of the already-revoked state, so the rollback would
-- restore a state this file invented. The baseline is written once.
--
-- The guard says so out loud, and the writes below enforce it on their own: the
-- record tables are created IF NOT EXISTS, every record insert is ON CONFLICT DO
-- NOTHING, and the revoke refuses unless its record is already written. A raise
-- only stops the rest of the file when the applier runs it in one transaction, so
-- nothing here relies on that: a hand-run with plain psql that carries on past the
-- raise finds each write already satisfied and changes nothing.
CREATE OR REPLACE FUNCTION public._892_replay_guard()
RETURNS void
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'pg_temp'
AS $guard$
DECLARE
  v_done    int := 0;
  v_rows    int := 0;
BEGIN
  IF to_regclass('public._892_revoked') IS NULL AND to_regclass('public._892_baseline') IS NULL THEN
    RETURN;
  END IF;
  -- Each count only over a table that is actually there: a half-dropped record is a
  -- state an operator can leave behind, and it should get a message about the state
  -- rather than a raw "relation does not exist" from inside the guard.
  IF to_regclass('public._892_baseline') IS NOT NULL THEN
    EXECUTE $q$SELECT count(*) FILTER (WHERE marker = 'completed'),
                    count(*) FILTER (WHERE marker <> 'completed')
                 FROM public._892_baseline$q$ INTO v_done, v_rows;
  END IF;
  IF to_regclass('public._892_revoked') IS NOT NULL THEN
    EXECUTE 'SELECT $1 + count(*) FROM public._892_revoked' INTO v_rows USING v_rows;
  END IF;

  -- Finished: the record and the completion marker are both here.
  IF v_done > 0 THEN
    RAISE EXCEPTION '892: this migration has already been applied here - its record of what it changed '
      'and the completion marker it writes at the end are both present. Refusing to replay, because a '
      'replay would overwrite the baseline the rollback restores from.';
  END IF;

  -- Started and did not finish. This is not "already applied", and saying so would
  -- send an operator looking for a migration that never completed: it is a live ACL
  -- that may or may not carry the revoke, plus a record of what the file intended.
  IF v_rows > 0 THEN
    RAISE EXCEPTION '892: a previous attempt stopped part-way here - the baseline marker and % recorded '
      'row(s) are present, but the completion marker this file writes at the end is not, so the change did '
      'not finish. Nothing is re-recorded and nothing is revoked by this run. Reconcile the live grants on '
      'public.service_reviews_public, the pin, and public._892_* by hand; dropping public._892_* '
      'deliberately is the way to start over.', v_rows;
  END IF;
END
$guard$;

-- the guard tells nobody anything, so no client role runs it
REVOKE ALL ON FUNCTION public._892_replay_guard() FROM PUBLIC, anon, authenticated, service_role;

SELECT public._892_replay_guard();

-- ─── precheck: nothing has drifted, so any pin that moves below is ours ────
-- Without this, a pin that had already drifted for someone else's reason would
-- be indistinguishable from the one this file moves.
DO $mig$
DECLARE
  v_drift text;
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RAISE NOTICE '892: no pin table in this database, nothing to assert';
    RETURN;
  END IF;
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  IF NOT (v_drift IS NULL) THEN
    RAISE EXCEPTION '%', '892: a cashier policy pin had already drifted before this migration (' || v_drift
    || '); re-pinning it here would make someone else''s change the new baseline';
  END IF;
END
$mig$;

-- ─── record exactly what this file is about to take ───────────────────────
CREATE TABLE IF NOT EXISTS public._892_revoked (
  schema_name text NOT NULL,
  relname     text NOT NULL,
  grantee     text NOT NULL,
  privilege   text NOT NULL,
  -- The relation as it was: a rollback that finds a different relation under the
  -- same name is looking at a replacement and must not hand it the old grants.
  rel_oid     oid  NOT NULL,
  -- '' for a table-wide grant. A REVOKE REFERENCES ON TABLE also drops the
  -- column-level REFERENCES grants, so those are recorded too; without a row here
  -- the rollback would re-grant the table and leave the column grant gone.
  column_name text NOT NULL DEFAULT '',
  -- A direct grant can carry WITH GRANT OPTION. has_table_privilege does not show
  -- it and the 471 hash does not cover it, so without this the rollback would
  -- restore the privilege and quietly drop the authority to delegate it.
  is_grantable boolean NOT NULL DEFAULT false,
  PRIMARY KEY (schema_name, relname, grantee, privilege, column_name)
);
REVOKE ALL ON public._892_revoked FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE IF NOT EXISTS public._892_pin_before (
  table_name text PRIMARY KEY,
  pin        text NOT NULL,
  pinned_at  timestamptz NOT NULL
);
REVOKE ALL ON public._892_pin_before FROM PUBLIC, anon, authenticated, service_role;

-- One row, written at the start of the first successful run. The record is taken
-- once: a replay finds this row and records nothing, so a grant made after the
-- original apply can never join the baseline. It goes in before the records on
-- purpose. A run that dies half way leaves the marker and an incomplete record, and
-- the next attempt then refuses to revoke (the coverage check below) instead of
-- quietly recording a different baseline.
-- Two markers, and the difference between them is the whole point:
--   'applied'   written before the first record, so a later run records nothing
--   'completed' written by the last statement of the file, so a run that stopped
--               part-way can be told apart from one that finished. Without it a
--               half-run leaves state that cannot be told apart from "no marker at
--               all", and the guard below would report it as an applied migration.
CREATE TABLE IF NOT EXISTS public._892_baseline (
  marker     text PRIMARY KEY CHECK (marker IN ('applied', 'completed')),
  applied_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON public._892_baseline FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE public._892_baseline ENABLE ROW LEVEL SECURITY;

-- RLS as well as the revokes. The revokes alone keep every client role out today;
-- the repo's public-table policy requires RLS on every table in public, and
-- "nobody can reach it" should not rest on one GRANT line being right.
ALTER TABLE public._892_revoked   ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._892_pin_before ENABLE ROW LEVEL SECURITY;

DO $mig$
DECLARE
  v_pairs int;
  v_first int;
BEGIN
  IF to_regclass('public.service_reviews_public') IS NULL THEN
    RAISE NOTICE '892: service_reviews_public is absent, nothing to record or revoke';
    RETURN;
  END IF;

  -- The baseline is taken once. The marker goes in first: on a first run it is new,
  -- on any later run it is already there and nothing below re-records. A grant made
  -- after the original apply therefore cannot join the baseline, and the revoke
  -- refuses to take it (the coverage check below) rather than absorbing it.
  INSERT INTO public._892_baseline (marker) VALUES ('applied')
  ON CONFLICT (marker) DO NOTHING;
  GET DIAGNOSTICS v_first = ROW_COUNT;

  IF v_first = 0 THEN
    RAISE NOTICE '892: the baseline was already taken here; nothing is re-recorded';
    RETURN;
  END IF;

  -- The grants as they stand, read one way and used three times: for the baseline
  -- record here, and for the two reads that bracket the revoke below. One row per
  -- (grantee, privilege, column), whatever the number of grantors: a grantee can hold
  -- the same privilege from two of them, and aclexplode returns one row per grantor.
  -- Those rows differ only in is_grantable, so DISTINCT keeps both and the second one
  -- violates the primary key, stopping the migration on a state it could have
  -- recorded. bool_or is the grant option as the grantee held it: if any grantor gave
  -- it, the rollback has to give it back.
  CREATE OR REPLACE TEMP VIEW _892_grants AS
  SELECT 'public'::text AS schema_name, 'service_reviews_public'::text AS relname,
         g.rolname::text AS grantee, p.privilege_type::text AS privilege,
         to_regclass('public.service_reviews_public') AS rel_oid, ''::text AS column_name,
         bool_or(p.is_grantable) AS is_grantable
    FROM pg_class c
    CROSS JOIN LATERAL aclexplode(c.relacl) p
    JOIN pg_roles g ON g.oid = p.grantee
   WHERE c.oid = to_regclass('public.service_reviews_public')
     AND p.privilege_type IN ('REFERENCES', 'TRIGGER')
     AND g.rolname IN ('anon', 'authenticated')
   GROUP BY g.rolname, p.privilege_type
  UNION ALL
  -- Column-level REFERENCES: recorded so the rollback can put them back, because the
  -- table-level revoke below removes them as well.
  SELECT 'public', 'service_reviews_public', g.rolname, 'REFERENCES',
         to_regclass('public.service_reviews_public'), a.attname, bool_or(p.is_grantable)
    FROM pg_class c
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
    CROSS JOIN LATERAL aclexplode(a.attacl) p
    JOIN pg_roles g ON g.oid = p.grantee
   WHERE c.oid = to_regclass('public.service_reviews_public')
     AND p.privilege_type = 'REFERENCES'
     AND g.rolname IN ('anon', 'authenticated')
   GROUP BY g.rolname, a.attname;

  -- This run took the baseline, and the block below may now change things. The flag is
  -- what keeps a hand-run that carries on past the guard from rewriting the record or
  -- revoking anything: it did not take the baseline, so it changes nothing.
  CREATE TEMP TABLE _892_this_run AS SELECT true AS ran;

  INSERT INTO public._892_revoked (schema_name, relname, grantee, privilege, rel_oid, column_name, is_grantable)
  SELECT schema_name, relname, grantee, privilege, rel_oid, column_name, is_grantable
    FROM pg_temp._892_grants
  ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS v_pairs = ROW_COUNT;
  RAISE NOTICE '892: recorded % table-wide pair(s) and % column-level REFERENCES grant(s) on public.service_reviews_public',
    v_pairs,
    (SELECT count(*) FROM public._892_revoked WHERE column_name <> '');

  -- The pin this file is about to move, as it stands now, so the rollback can put
  -- back the value that matches the surface it restores instead of recomputing one.
  IF to_regclass('public.cashier_policy_pins') IS NOT NULL THEN
    INSERT INTO public._892_pin_before (table_name, pin, pinned_at)
    SELECT table_name, pin, pinned_at FROM public.cashier_policy_pins
     WHERE table_name = 'service_reviews_public'
    ON CONFLICT (table_name) DO NOTHING;
    RAISE NOTICE '892: recorded % pin row(s) for service_reviews_public',
      (SELECT count(*) FROM public._892_pin_before);
  END IF;
END
$mig$;

-- ─── revoke, prove the only change is the revoke, then re-pin ─────────────
-- The surface below is the same set of facts the 471 hash covers, so a pin that
-- moves here can only have moved because of these two privileges. $2 asks for the
-- surface as it would read with REFERENCES and TRIGGER gone for anon and
-- authenticated; computed before the revoke, it is what the surface must look
-- like afterwards. Column REFERENCES follows the table grant, so it is masked
-- too.
DO $mig$
DECLARE
  v_sql        text := $q$
    SELECT array_agg(x ORDER BY x) FROM (
      SELECT 'priv:' || r || '.' || p || '=' ||
             (CASE WHEN $2 AND p IN ('REFERENCES', 'TRIGGER') THEN false
                   ELSE has_table_privilege(r, $1, p) END)::text AS x
        FROM unnest(ARRAY['anon', 'authenticated']) AS r,
             unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) AS p
      UNION ALL
      -- Column privileges from the column's own ACL, so an explicit column grant is
      -- a fact of its own rather than something the table grant implies. Column
      -- REFERENCES goes away with the table-level revoke, so $2 masks it; what the
      -- revoke removes is recorded above and restored by the rollback.
      SELECT 'col:' || r || '.' || a.attname || '.' || p || '=' ||
             (CASE WHEN $2 AND p = 'REFERENCES' THEN false
                   ELSE EXISTS (SELECT 1 FROM aclexplode(a.attacl) x
                                  JOIN pg_roles gg ON gg.oid = x.grantee
                                 WHERE gg.rolname = r AND x.privilege_type = p) END)::text
        FROM unnest(ARRAY['anon', 'authenticated']) AS r, pg_attribute a,
             unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'REFERENCES']) AS p
       WHERE a.attrelid = $1 AND a.attnum > 0 AND NOT a.attisdropped
      UNION ALL
      SELECT 'pol:' || policyname || ':' || cmd || ':' || permissive || ':' || roles::text || ':'
             || coalesce(qual, '<null>') || ':' || coalesce(with_check, '<null>')
        FROM pg_policies WHERE schemaname = 'public' AND tablename = 'service_reviews_public'
      UNION ALL
      SELECT 'rls:' || relrowsecurity::text || ':' || relforcerowsecurity::text
        FROM pg_class WHERE oid = $1
    ) AS s
  $q$;
  v_oid        oid := to_regclass('public.service_reviews_public');
  v_after      text[];
  v_expected   text[];
  v_delta      text[];
  v_pin_old    text;
  v_pin_new    text;
  v_moved      text[] := '{}';
  v_other      text[] := '{}';
  v_has_pins   boolean := to_regclass('public.cashier_policy_pins') IS NOT NULL;
  v_unrecorded text;
  v_pruned     int := 0;
  r            record;
BEGIN
  -- Only the run that took the baseline changes anything. A hand-run that carried on
  -- past the guard finds this flag absent and stops here instead of rewriting the
  -- record with the delta of its own no-op.
  IF to_regclass('pg_temp._892_this_run') IS NULL THEN
    IF v_oid IS NULL THEN
      -- nothing to revoke is a completed run
      INSERT INTO public._892_baseline (marker) VALUES ('completed') ON CONFLICT DO NOTHING;
      RAISE NOTICE '892: no view in this database, nothing to revoke; recorded as complete';
    ELSE
      RAISE NOTICE '892: this run did not take the baseline, so it records nothing, revokes nothing and re-pins nothing';
    END IF;
    RETURN;
  END IF;

  IF v_oid IS NULL THEN
    -- nothing to revoke is a completed run
    INSERT INTO public._892_baseline (marker) VALUES ('completed') ON CONFLICT DO NOTHING;
    RETURN;
  END IF;

  EXECUTE v_sql INTO v_expected USING v_oid, true;

  -- The revoke runs only when the record covers every grant it is about to take.
  -- That is checked here rather than assumed from the order of the file, so a
  -- hand-run that carried on past the replay guard cannot revoke something the
  -- rollback has no row for. Nothing held means nothing to check: the revoke is
  -- then a no-op and the empty record is the truth.
  SELECT string_agg(t.role || '.' || p.priv, ', ' ORDER BY t.role, p.priv) INTO v_unrecorded
    FROM unnest(ARRAY['anon', 'authenticated']) AS t(role),
         unnest(ARRAY['REFERENCES', 'TRIGGER']) AS p(priv)
   WHERE has_table_privilege(t.role, v_oid, p.priv)
     AND NOT EXISTS (SELECT 1 FROM public._892_revoked x
                      WHERE x.schema_name = 'public' AND x.relname = 'service_reviews_public'
                        AND x.grantee = t.role AND x.privilege = p.priv AND x.column_name = '');
  IF NOT (v_unrecorded IS NULL) THEN
    RAISE EXCEPTION '%', '892: these grants are held but not recorded, so the revoke is not run: ' || coalesce(v_unrecorded, '');
  END IF;

  SELECT string_agg(DISTINCT t.role || '.' || a.attname, ', ' ORDER BY t.role || '.' || a.attname)
    INTO v_unrecorded
    FROM unnest(ARRAY['anon', 'authenticated']) AS t(role), pg_attribute a
   WHERE a.attrelid = v_oid AND a.attnum > 0 AND NOT a.attisdropped
     AND EXISTS (SELECT 1 FROM aclexplode(a.attacl) x JOIN pg_roles gg ON gg.oid = x.grantee
                  WHERE gg.rolname = t.role AND x.privilege_type = 'REFERENCES')
     AND NOT EXISTS (SELECT 1 FROM public._892_revoked x
                      WHERE x.schema_name = 'public' AND x.relname = 'service_reviews_public'
                        AND x.grantee = t.role AND x.privilege = 'REFERENCES'
                        AND x.column_name = a.attname);
  IF NOT (v_unrecorded IS NULL) THEN
    RAISE EXCEPTION '%', '892: these column-level REFERENCES grants are held but not recorded, so the revoke is not run: '
    || coalesce(v_unrecorded, '');
  END IF;

  -- The grants immediately before the change. The record written above is a snapshot
  -- taken earlier, and between the two an authorized session can revoke a grant
  -- itself: a record from that snapshot would claim this file removed something it
  -- did not, and the rollback would re-grant it, undoing that revocation. So what is
  -- recorded below is the difference between this read and the one after the revoke -
  -- the change, not a picture of the state around it.
  DROP TABLE IF EXISTS pg_temp._892_before;
  CREATE TEMP TABLE _892_before AS SELECT * FROM pg_temp._892_grants;

  REVOKE REFERENCES, TRIGGER ON TABLE public.service_reviews_public FROM anon, authenticated;
  RAISE NOTICE '892: revoked REFERENCES/TRIGGER on public.service_reviews_public from anon and authenticated';

  DROP TABLE IF EXISTS pg_temp._892_after;
  CREATE TEMP TABLE _892_after AS SELECT * FROM pg_temp._892_grants;

  DELETE FROM public._892_revoked
   WHERE schema_name = 'public' AND relname = 'service_reviews_public';
  INSERT INTO public._892_revoked (schema_name, relname, grantee, privilege, rel_oid, column_name, is_grantable)
  SELECT schema_name, relname, grantee, privilege, rel_oid, column_name, is_grantable
    FROM (SELECT * FROM pg_temp._892_before EXCEPT SELECT * FROM pg_temp._892_after) d;
  GET DIAGNOSTICS v_pruned = ROW_COUNT;
  RAISE NOTICE '892: recorded % grant(s) this revoke actually removed', v_pruned;

  EXECUTE v_sql INTO v_after USING v_oid, false;

  IF v_after IS DISTINCT FROM v_expected THEN
    IF v_has_pins THEN
      SELECT pin INTO v_pin_old FROM public.cashier_policy_pins
       WHERE table_name = 'service_reviews_public';
    END IF;

    -- Name the entries that differ, one per line, so whoever reads this at 3am
    -- sees what moved without opening the diff. Entries read key=value, except a
    -- policy or RLS line, which carries no '=': those are compared whole and
    -- reported as present or absent.
    WITH e AS (SELECT CASE WHEN position('=' in x) > 0 THEN split_part(x, '=', 1) ELSE x END AS k,
                      CASE WHEN position('=' in x) > 0 THEN split_part(x, '=', 2) ELSE '(present)' END AS v
                 FROM unnest(v_expected) AS x),
         l AS (SELECT CASE WHEN position('=' in x) > 0 THEN split_part(x, '=', 1) ELSE x END AS k,
                      CASE WHEN position('=' in x) > 0 THEN split_part(x, '=', 2) ELSE '(present)' END AS v
                 FROM unnest(v_after) AS x)
    SELECT array_agg(format('%s: expected %s, live %s',
                            coalesce(e.k, l.k), coalesce(e.v, '(absent)'), coalesce(l.v, '(absent)'))
                     ORDER BY coalesce(e.k, l.k))
      INTO v_delta
      FROM e FULL JOIN l USING (k)
     WHERE e.v IS DISTINCT FROM l.v;

    RAISE EXCEPTION E'892: the access surface of public.service_reviews_public changed in a way this revoke does not explain, so its pin is not re-taken.\n'
      'recorded pin: %\nlive pin:     %\nwhat changed:\n  %',
      coalesce(v_pin_old, '(not pinned)'),
      public._cashier_policy_set_md5('service_reviews_public'),
      array_to_string(v_delta, E'\n  ');
  END IF;

  IF NOT v_has_pins THEN
    RAISE NOTICE '892: no pin table in this database, nothing to re-take';
    INSERT INTO public._892_baseline (marker) VALUES ('completed') ON CONFLICT DO NOTHING;
    RETURN;
  END IF;

  -- The proof above holds for this view only. Every other pin must be exactly
  -- where it was, or this migration is not the reason it moved.
  FOR r IN SELECT table_name, pin FROM public.cashier_policy_pins ORDER BY table_name LOOP
    v_pin_new := public._cashier_policy_set_md5(r.table_name);
    IF v_pin_new IS DISTINCT FROM r.pin THEN
      IF r.table_name = 'service_reviews_public' THEN
        UPDATE public.cashier_policy_pins SET pin = v_pin_new, pinned_at = now()
         WHERE table_name = r.table_name;
        v_moved := v_moved || r.table_name;
        RAISE NOTICE '892: re-pinned % from % to % (surface delta proven to be the revoke)', r.table_name, r.pin, v_pin_new;
      ELSE
        v_other := v_other || r.table_name;
      END IF;
    END IF;
  END LOOP;

  IF NOT (v_other = '{}') THEN
    RAISE EXCEPTION '%', '892: these pins moved for a reason this migration did not cause: '
    || array_to_string(v_other, ', ');
  END IF;
  RAISE NOTICE '892: re-pinned %', coalesce(nullif(array_to_string(v_moved, ', '), ''), '(none)');

  -- The completion marker, written by the block that makes the change. As a separate
  -- statement at the end of the file it survived a refusal: a hand-run carries on past
  -- the raise, writes the marker, and the next attempt reads a half-run as finished.
  -- Here a refusal anywhere above rolls it back with the rest of the block.
  INSERT INTO public._892_baseline (marker) VALUES ('completed') ON CONFLICT DO NOTHING;
END
$mig$;
