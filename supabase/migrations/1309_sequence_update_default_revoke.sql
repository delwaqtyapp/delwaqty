-- 1309: the postgres-grantor sequence default in public grants UPDATE, which is setval().
--
-- WHY THIS FILE EXISTS, AND WHERE THE NUMBER CAME FROM. 1313 pins the write-privilege entries
-- in public's default ACLs and refuses on any it does not know. Its pinned set was built from
-- this repository's sweeps, and on 2026-12-10 it was run against production for the first time:
-- 11 write entries for anon or authenticated, from two grantors. Eight are supabase_admin table
-- entries and two are supabase_admin sequence entries - inside the pinned set, and unfixable
-- from postgres, which is why 1313 pins rather than removes them. The eleventh is one row that
-- the tree does not show and only the database did:
--
--     public | sequence | postgres | authenticated | UPDATE
--
-- Run against production with 1313's own predicate, that row is the only one outside the set, so
-- 1313 as first cut would have refused on its first production apply. The fix is here rather
-- than in the pinned set, because of what the guard is for: the supabase_admin rows are the ones
-- nothing we hold can change, and this row is the one we can. A guard that tolerates the only
-- default we can fix is a guard that blesses it.
--
-- MEASURED WHERE. The postgres row and the two supabase_admin sequence rows were measured on
-- production bttnlkmwhorjamzemwda on 2026-12-10, read-only, not read out of the tree. The
-- supabase_admin pair is out of scope here: postgres cannot ALTER DEFAULT PRIVILEGES FOR ROLE
-- supabase_admin (42501, docs/SECURITY.md:40), so 1313 pins it and this file leaves it alone.
--
-- WHY UPDATE IS NOT PRIVILEGE HYGIENE. UPDATE on a sequence is what gates setval(), and setval()
-- writes an arbitrary value into a counter: it is a primary-key collision and a gap primitive,
-- not a read. USAGE is what an INSERT needs, through nextval(), and SELECT is what reads
-- last_value. So the change is narrow on purpose - UPDATE comes off anon and authenticated,
-- SELECT and USAGE stay - and a reader who thinks this is cosmetic should look at what setval()
-- does to a table whose key is that sequence. No setval() call exists anywhere in
-- supabase/migrations: this is a privilege no code in the tree uses and no client should hold.
--
-- TWO HALVES. A default ACL governs objects created AFTER it changes, so revoking the default
-- alone leaves every sequence that already exists exactly as it was created. This file does
-- both: the default for the next sequence, and a sweep of the sequences in public that exist
-- now, revoking UPDATE from anon and authenticated wherever either holds it, and recording each
-- revoke in public._1309_revoked_sequence_grants so the rollback restores what was there rather
-- than a guess at it.
--
-- WHAT IT DOES NOT DO. It does not revoke UPDATE on a sequence owned by a role other than
-- postgres: postgres is not a member of supabase_admin and not a superuser, so that REVOKE
-- would fail 42501. Such a sequence is counted, named in a NOTICE, and the file refuses at the
-- end naming it, because a setval() hole this file cannot close is a decision for a person and
-- not something to pass over in silence.
--
-- ORDER. This file goes BEFORE 1313 in the chain. 1313's pinned set is correct only once the
-- postgres sequence UPDATE default is gone, and its header says so.

CREATE TABLE IF NOT EXISTS public._1309_revoked_sequence_grants (
  id            bigserial PRIMARY KEY,
  sequence_name text        NOT NULL,
  grantee       text        NOT NULL,
  source        text        NOT NULL,
  revoked_at    timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT _1309_source_known CHECK (source IN ('existing_sequence', 'default_acl_preimage'))
);

ALTER TABLE public._1309_revoked_sequence_grants ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public._1309_revoked_sequence_grants FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public._1309_revoked_sequence_grants TO service_role;
GRANT USAGE, SELECT ON SEQUENCE public._1309_revoked_sequence_grants_id_seq TO service_role;

DO $m1309$
DECLARE
  v_rec      record;
  v_pre      record;
  v_skipped  text;
  v_left     text;
  v_n_seq    integer := 0;
  v_n_def    integer := 0;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon')
     OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    RAISE EXCEPTION '1309: role anon or authenticated is absent, so this migration cannot state what it changed';
  END IF;

  -- Pre-image of the default, one row per grantee that holds UPDATE today. The rollback re-grants
  -- exactly these, which is why the record is taken before the revoke rather than after.
  FOR v_pre IN
    SELECT r.rolname AS grantee
      FROM pg_default_acl d
      JOIN pg_namespace n ON n.oid = d.defaclnamespace
      CROSS JOIN LATERAL aclexplode(d.defaclacl) a
      JOIN pg_roles r ON r.oid = a.grantee
     WHERE pg_get_userbyid(d.defaclrole) = 'postgres'
       AND d.defaclobjtype = 'S'
       AND n.nspname = 'public'
       AND a.privilege_type = 'UPDATE'
       AND r.rolname IN ('anon', 'authenticated')
  LOOP
    INSERT INTO public._1309_revoked_sequence_grants (sequence_name, grantee, source)
    VALUES ('(default: postgres sequences in public)', v_pre.grantee, 'default_acl_preimage');
    v_n_def := v_n_def + 1;
  END LOOP;

  -- Half one: the default for sequences created from here on.
  EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public REVOKE UPDATE ON SEQUENCES FROM anon, authenticated';

  -- Half two: the sequences that already exist. A default never reaches backwards.
  -- The relkind filter sits in a MATERIALIZED CTE on purpose. has_sequence_privilege() raises
  -- '"x" is not a sequence' when it is handed a relation that is not one, and a plain WHERE does
  -- not protect it: the planner is free to evaluate the function on rows the filter would have
  -- excluded, which it did on the first draft of this file, on a database that has a view named
  -- branches. Materializing the sequence list is what guarantees the function only sees sequences.
  FOR v_rec IN
    WITH seqs AS MATERIALIZED (
      SELECT c.oid AS seq_oid,
             format('%I.%I', n.nspname, c.relname) AS seq_name,
             pg_get_userbyid(c.relowner) AS owner
        FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
       WHERE n.nspname = 'public'
         AND c.relkind = 'S'
    )
    SELECT s.seq_oid, s.seq_name, s.owner, g.grantee
      FROM seqs s
      CROSS JOIN (VALUES ('anon'), ('authenticated')) AS g(grantee)
     WHERE has_sequence_privilege(g.grantee, s.seq_oid, 'UPDATE')
     ORDER BY s.seq_name, g.grantee
  LOOP
    IF v_rec.owner <> 'postgres' THEN
      v_skipped := concat_ws(', ', v_skipped, format('%s (%s)', v_rec.seq_name, v_rec.owner));
      CONTINUE;
    END IF;
    EXECUTE format('REVOKE UPDATE ON SEQUENCE %s FROM %I', v_rec.seq_name, v_rec.grantee);
    INSERT INTO public._1309_revoked_sequence_grants (sequence_name, grantee, source)
    VALUES (v_rec.seq_name, v_rec.grantee, 'existing_sequence');
    v_n_seq := v_n_seq + 1;
  END LOOP;

  -- Post-checks. Both are computed from the catalogs after the change, not asserted from what the
  -- statements above were supposed to do.
  WITH seqs AS MATERIALIZED (
    SELECT c.oid AS seq_oid, c.relname
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public'
       AND c.relkind = 'S'
  )
  SELECT string_agg(format('%s (%s)', s.relname, g.grantee), ', ' ORDER BY s.relname)
    INTO v_left
    FROM seqs s
    CROSS JOIN (VALUES ('anon'), ('authenticated')) AS g(grantee)
   WHERE has_sequence_privilege(g.grantee, s.seq_oid, 'UPDATE');

  IF v_left IS NOT NULL THEN
    RAISE EXCEPTION '1309: after the revoke, anon or authenticated can still setval() these public sequences: %. Sequence UPDATE is the setval primitive; a sequence this file cannot change is a decision for a person, not a line to pass over. Sequences it could not touch because they are not owned by postgres: %.', v_left, coalesce(v_skipped, 'none');
  END IF;

  IF EXISTS (
    SELECT 1
      FROM pg_default_acl d
      JOIN pg_namespace n ON n.oid = d.defaclnamespace
      CROSS JOIN LATERAL aclexplode(d.defaclacl) a
      LEFT JOIN pg_roles r ON r.oid = a.grantee
     WHERE pg_get_userbyid(d.defaclrole) = 'postgres'
       AND d.defaclobjtype = 'S'
       AND n.nspname = 'public'
       AND a.privilege_type = 'UPDATE'
       AND (a.grantee = 0 OR r.rolname IN ('anon', 'authenticated'))
  ) THEN
    RAISE EXCEPTION '1309: the postgres sequence default in public still grants UPDATE to anon, authenticated or PUBLIC';
  END IF;

  IF v_skipped IS NOT NULL THEN
    RAISE NOTICE '1309: sequence UPDATE was left in place on sequences not owned by postgres, named here for a decision: %', v_skipped;
  END IF;

  RAISE NOTICE '1309: revoked sequence UPDATE from % existing public sequence grant(s); the postgres sequence default in public no longer grants UPDATE; % pre-image row(s) recorded for the rollback.', v_n_seq, v_n_def;
END
$m1309$;
