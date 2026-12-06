-- 864: write-class grants that came in with the baseline dump, on the PostGIS
-- catalog relations in public - and the three that no migration here can take.
--
-- What the dump carried (000_baseline:21457-21497, and the same block again for
-- geometry_columns, raster_columns, raster_overviews and spatial_ref_sys: 75
-- lines in total):
--
--   GRANT INSERT|UPDATE|DELETE|TRUNCATE|TRIGGER ON public.geography_columns
--     TO anon, authenticated, postgres, supabase_admin, service_role
--
-- Those are Supabase's default privileges on anything created in public,
-- captured at dump time. They are not a decision. An anon INSERT there can never
-- succeed, but a signed-out visitor should not hold a write-class grant, and
-- 448 §6 is right to call it a hole.
--
-- FOUR FILES ALREADY KNEW THIS HOLE CANNOT BE CLOSED FROM HERE. Read them before
-- writing the fifth attempt:
--
--   * 448:711-712,758 issue exactly these REVOKEs. They are silent no-ops, which
--     is why 448 §6 never closed the hole it found.
--   * 470 header: "The owner is supabase_admin, so postgres cannot REVOKE (no
--     grant option: a REVOKE is a silent no-op)". So 470 closed spatial_ref_sys
--     behaviourally with triggers instead.
--   * 588 header: "T2 (spatial_ref_sys) is NOT here: owner is supabase_admin,
--     REVOKE by postgres is a silent no-op (see 470 header)."
--   * 667, "Deliberately not in scope": "geography_columns, geometry_columns and
--     spatial_ref_sys: owned by supabase_admin while the applier is postgres and
--     not a superuser, so a revoke there can only fail. 448/449 left them OPEN
--     for the same reason."
--
-- A REVOKE on an object you neither own nor hold grant option for does not
-- raise. It warns and changes nothing. So a sweep can run clean, report nothing,
-- and leave the hole exactly where it was - which is what the first two versions
-- of this file did, twice, in CI, each time behind a guard that correctly
-- reported an ACL nothing had touched.
--
-- NOTICES DO NOT REACH THIS LOG, WITH OR WITHOUT --debug. supabase db start
-- prints the failing statement and nothing else: 667 and 609 raise notices on
-- every apply, ci.yml passes --debug, and not one line of theirs appears in the
-- run log. Do not turn the flag off as noise on the strength of this file, and
-- do not add a notice here and believe it is a check. Do not add a RAISE NOTICE here and believe it is a
-- check. This file snapshots what it touched into public._864_grants_audit, and
-- the "Record grant audit" step in ci.yml prints that table into the job
-- summary, where a person can read it after a run.
--
-- What this file does:
--
--   1. Sweeps write-class grants from anon and PUBLIC on every relation in
--      public this apply can act as owner on, and from authenticated on the five
--      PostGIS catalog relations. Each row it touches is snapshotted with its
--      outcome.
--   2. Leaves the three relations whose ACL belongs to supabase_admin in place,
--      named in v_residue, and probes each one as anon: what a remaining grant can
--      actually do is recorded in the audit table, per relation and per
--      privilege, instead of being asserted in a comment.
--   3. Guards what a person could act on: a write-class grant anon still holds on
--      a relation we own fails the apply; a relation we cannot own that is not on
--      the residue list fails the apply; and a probe showing DELETE or TRUNCATE
--      going through on a table we cannot protect fails the apply, because that
--      is destruction a signed-out visitor can reach. An allowed INSERT or UPDATE
--      on a relation we do not own is recorded and printed, not enforced.
--
-- The prod end state this cannot reach: three REVOKEs, run as supabase_admin, on
-- public.geography_columns, public.geometry_columns and public.spatial_ref_sys.
-- They are in the PR body as a named task with the exact statements. A migration
-- cannot do it; a person holding that role can.
--
-- The rule for whoever writes the next sweep: ask what is EFFECTIVE for a role,
-- not what is LISTED for it - an inherited PUBLIC grant shows nothing in a
-- per-role ACL listing while has_table_privilege says true - and then ask
-- whether this apply can change the object at all.
--
-- Read access is untouched: anon keeps whatever SELECT it had, and nothing here
-- grants anything to anyone.
--
-- To say it once more, because the file's name reads the other way: this file
-- REVOKES; it grants nothing. Every GRANT-shaped line below is either a snapshot
-- row or a REVOKE. "The dump's PostGIS write grants" are the grants it found and
-- swept, not grants it issues.
--
-- WHAT THIS DOES ON PROD WHEN IT APPLIES. Section 2 probes each residue relation
-- by attempting the write as anon. On spatial_ref_sys that is a real INSERT and
-- DELETE against a prod table, inside a subtransaction that is unwound. 470's
-- trigger refuses the write, so nothing lands and the row count is unchanged on
-- either side of it - but the apply does transiently touch prod rows, and that
-- belongs in the apply note rather than in somebody's surprise at 3am.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint); the applier wraps this file.

-- ─── 1. snapshot every write-class grant, and revoke the ones we can ──────
DO $sweep$
DECLARE
  r record;
BEGIN
  CREATE TABLE IF NOT EXISTS public._864_grants_audit (
    rel       text NOT NULL,
    grantee   text NOT NULL,
    privilege text NOT NULL,
    owner     text NOT NULL,
    outcome   text NOT NULL,
    detail    text
  );
  -- Every table in public carries row level security (redteam_pgtap_negative_rls
  -- asserts it schema-wide) and this one is no exception. It holds no policy, so
  -- only the owner - this apply, the rollback, and the CI audit step - can read
  -- it.
  ALTER TABLE public._864_grants_audit ENABLE ROW LEVEL SECURITY;

  IF EXISTS (SELECT 1 FROM public._864_grants_audit) THEN
    RAISE NOTICE '864: already applied';
    RETURN;
  END IF;

  FOR r IN
    SELECT c.oid::regclass::text AS rel, c.relname, c.relkind,
           a.privilege_type AS priv,
           CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE ro.rolname END AS grantee,
           pg_get_userbyid(c.relowner) AS owner,
           pg_has_role(current_user, c.relowner, 'USAGE') AS can_act
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(c.relacl) a
      LEFT JOIN pg_roles ro ON ro.oid = a.grantee
     WHERE n.nspname = 'public'
       AND c.relkind IN ('r','v','m','f','p')
       AND a.privilege_type IN ('INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER')
       AND (a.grantee = 0
            OR ro.rolname = 'anon'
            OR (ro.rolname = 'authenticated'
                AND c.relname IN ('geography_columns','geometry_columns',
                                  'raster_columns','raster_overviews','spatial_ref_sys')))
  LOOP
    IF NOT r.can_act THEN
      -- The silent no-op, named. Recording it is the whole point: the next person
      -- reads this row instead of writing a fourth REVOKE that does nothing.
      INSERT INTO public._864_grants_audit (rel, grantee, privilege, owner, outcome, detail)
      VALUES (r.rel, r.grantee, r.priv, r.owner, 'left in place',
              format('relkind %s; owner %s is not a role this apply can act as, so REVOKE here is a silent no-op', r.relkind, r.owner));
      CONTINUE;
    END IF;

    EXECUTE format('REVOKE %s ON %s FROM %s', r.priv, r.rel, r.grantee);

    INSERT INTO public._864_grants_audit (rel, grantee, privilege, owner, outcome, detail)
    VALUES (r.rel, r.grantee, r.priv, r.owner, 'revoked',
            CASE WHEN r.grantee = 'PUBLIC'
                 THEN 'taken from PUBLIC, so from every role that inherited it'
                 ELSE 'taken from the role' END);
  END LOOP;
END
$sweep$;

-- ─── 2. guard: nothing we own keeps a write-class grant, residue is inert ──
DO $guard$
DECLARE
  -- The three relations this repo cannot fix, and why each grant is harmless
  -- while it stands. Someone reading this in a year should not have to go and
  -- look:
  --
  --   geography_columns, geometry_columns
  --     PostGIS defines these as joins over its own metadata catalogs, so an
  --     INSERT through them should be refused by Postgres itself (55000, "cannot
  --     insert into view") whatever the ACL says. "Should" is doing work in that
  --     sentence, and for geometry_columns the truth is stranger. Measured in CI
  --     (run 47565735598): anon INSERT, UPDATE and DELETE on
  --     public.geometry_columns were all accepted by the ACL, while
  --     geography_columns refused all three with 55000. What makes those writes
  --     harmless is not the ACL but the view's own write path. PostGIS defines
  --     the three write rules on that view as DO INSTEAD NOTHING, so an anon
  --     DELETE succeeds, affects zero rows, and the rule swallows it (prod:
  --     relkind v, owner supabase_admin, no INSTEAD OF triggers,
  --     pg_relation_is_updatable = 28). The grant is inert: nobody can lose data
  --     through it, and nobody we can reach can revoke it, because the applier is
  --     not a member of supabase_admin and prod's postgres is not either. The
  --     row-count diagnostic in the ci.yml audit step is the check on that
  --     reasoning, and it is expected to print the same count before and after.
  --     That is why the probe below measures each relation instead of this
  --     comment asserting what it does.
  --
  --   spatial_ref_sys
  --     A real table, so the grant is the dangerous one - except that 470 closed
  --     it behaviourally, because it hit the same ownership wall this file does:
  --     trigger spatial_ref_sys_block_row (BEFORE INSERT OR UPDATE OR DELETE,
  --     row) and trigger spatial_ref_sys_block_trunc (BEFORE TRUNCATE,
  --     statement) both run public.spatial_ref_sys_block_writes(), which raises
  --     SQLSTATE 42501 for anon and authenticated. The grants stand; the writes
  --     do not.
  --
  -- If a REVOKE is ever run as supabase_admin, these relations simply stop
  -- appearing and the residue shrinks to nothing. Nothing here needs editing for
  -- that; the guard only asks that a grant which is present is also inert.
  v_residue constant text[] := ARRAY['geography_columns','geometry_columns','spatial_ref_sys'];
  -- Installed by supabase/tests/vendor/supabase_test_helpers_0_0_6.sql, which runs
  -- after the database starts, so they do not exist when this file applies and the
  -- sweep cannot have touched them. They are harness objects: no app code reads
  -- them and they exist only in a test database. Named rather than pattern-matched,
  -- so no real relation can hide behind them.
  v_harness constant text[] := ARRAY['tap_funky','pg_all_foreign_keys'];
  r record;
  v_bad text;
  v_role text;
  v_priv text;
  v_trunc boolean;
  v_privs text[];
  v_state text;
BEGIN
  FOR r IN
    SELECT c.oid::regclass::text AS rel, c.relname, c.relkind, c.oid,
           pg_get_userbyid(c.relowner) AS owner,
           pg_has_role(current_user, c.relowner, 'USAGE') AS can_act
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relkind IN ('r','v','m','f','p')
  LOOP
    -- Effective, not listed: an inherited PUBLIC grant has no anon row to read.
    -- TRUNCATE is resolved in its own statement: asking for it on a view raises
    -- rather than answering false, and an AND chain inside the IF can be reordered.
    v_trunc := CASE WHEN r.relkind IN ('r','m','p')
                    THEN has_table_privilege('anon', r.rel, 'TRUNCATE')
                    ELSE false END;
    IF has_table_privilege('anon', r.rel, 'INSERT')
       OR has_table_privilege('anon', r.rel, 'UPDATE')
       OR has_table_privilege('anon', r.rel, 'DELETE')
       OR v_trunc THEN
      IF r.can_act AND NOT (r.relname = ANY (v_harness)) THEN
        v_bad := coalesce(v_bad || ', ', '') || r.rel;
      ELSIF NOT (r.relname = ANY (v_residue)) THEN
        RAISE EXCEPTION '864: % holds a write-class grant for anon that this apply cannot revoke (owner %). Either add it to v_residue with the proof that the grant is inert, or get the owner to revoke it.', r.rel, r.owner;
      END IF;
    END IF;
  END LOOP;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION '864: anon still holds write-class grants on relations this apply owns: %', v_bad;
  END IF;

  -- The residue has to be measured, not assumed. CI proved that here: the probe
  -- below found that an anon INSERT on public.geometry_columns was NOT refused,
  -- which contradicted the "not auto-updatable" line this file first carried. So
  -- the probe records what actually happens, per relation and per privilege, in
  -- the audit table, and the guard blocks only on what a person could act on:
  --
  --   * a write-class grant anon holds on a relation this apply owns - fixed by
  --     the sweep above, so its survival is a bug in this file;
  --   * an un-ownable relation outside v_residue - a new dump artifact nobody has
  --     looked at;
  --   * a probe that shows DELETE or TRUNCATE going through on a table this apply
  --     cannot protect - that is destruction available to a signed-out visitor,
  --     and it is worth stopping the apply for.
  --
  -- An allowed INSERT or UPDATE on a relation whose owner we are not is recorded
  -- and printed in the job summary, not enforced. Blocking the whole suite on a
  -- grant no migration can revoke would cost more than it protects; the prod task
  -- in the PR body is what closes it.
  v_role := current_setting('role');
  PERFORM set_config('role', 'anon', true);
  FOR r IN
    SELECT c.oid::regclass::text AS rel, c.relname, c.relkind, c.oid,
           pg_get_userbyid(c.relowner) AS owner,
           (SELECT a.attname FROM pg_attribute a
             WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped
             ORDER BY a.attnum LIMIT 1) AS col
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relname = ANY (v_residue)
  LOOP
    v_privs := CASE WHEN r.relkind IN ('r','m','p')
                    THEN ARRAY['INSERT','UPDATE','DELETE','TRUNCATE']
                    ELSE ARRAY['INSERT','UPDATE','DELETE'] END;
    FOREACH v_priv IN ARRAY v_privs LOOP
      CONTINUE WHEN r.col IS NULL AND v_priv IN ('UPDATE','DELETE');
      v_state := NULL;
      BEGIN
        -- No WHERE clause anywhere: a probe that is allowed must not be able to
        -- touch a row. Every branch below ends in a raise, and a raise inside
        -- this block unwinds the subtransaction, so nothing it wrote survives.
        EXECUTE CASE v_priv
                  WHEN 'INSERT'   THEN format('INSERT INTO %s DEFAULT VALUES', r.rel)
                  WHEN 'TRUNCATE' THEN format('TRUNCATE %s', r.rel)
                  WHEN 'UPDATE'   THEN format('UPDATE %s SET %I = %I', r.rel, r.col, r.col)
                  ELSE                 format('DELETE FROM %s', r.rel)
                END;
        v_state := 'ALLOWED';
        RAISE EXCEPTION '864 probe sentinel' USING ERRCODE = 'ZZ001';
      EXCEPTION
        WHEN SQLSTATE 'ZZ001' THEN
          NULL;   -- the write went through; v_state says so
        WHEN OTHERS THEN
          v_state := 'refused ' || SQLSTATE;
      END;
      -- Back to the applier before writing the row: the audit table has RLS on and
      -- no policy, so anon cannot insert into it, and the probe is still anon here.
      PERFORM set_config('role', v_role, true);
      INSERT INTO public._864_grants_audit (rel, grantee, privilege, owner, outcome, detail)
      VALUES (r.rel, 'anon (probe)', v_priv, r.owner, v_state,
              format('relkind %s; the write ran as anon in a subtransaction that was unwound either way', r.relkind));
      PERFORM set_config('role', 'anon', true);
      IF v_state = 'ALLOWED' AND v_priv IN ('DELETE','TRUNCATE') AND r.relkind IN ('r','m','p') THEN
        RAISE EXCEPTION '864: anon can % public.% (relkind %, owner %), and this file cannot revoke the grant that allows it. That is the prod task in the PR body, and it is destructive, so the apply stops here.', v_priv, r.relname, r.relkind, r.owner;
      END IF;
    END LOOP;
  END LOOP;
  PERFORM set_config('role', v_role, true);
END
$guard$;
