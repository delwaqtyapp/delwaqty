-- ===========================================================================
-- PRODUCTION TASK, RUN BY HAND. NOT A MIGRATION.
--
-- Do not move this file into supabase/migrations. The applier runs as
-- `postgres`, and `postgres` does not own these relations, so every REVOKE
-- below would report success and change nothing - which is exactly how the
-- grants survived 448 and 470. This file is the operation those two files
-- could not perform, written down where it can be read without GitHub.
--
-- Repository path: tool/prod_postgis_acl_revoke.sql
-- ===========================================================================
--
-- WHAT IT DOES
--
--   Removes every write-class privilege that anon, authenticated and PUBLIC
--   hold on the three PostGIS relations in public that belong to
--   `supabase_admin`:
--
--     public.geography_columns   (view)
--     public.geometry_columns    (view)
--     public.spatial_ref_sys     (table, 8500 rows, the SRID projection table
--                                 ST_Transform reads)
--
--   Then re-grants SELECT to those three grantees, because SELECT is the read
--   path 470 deliberately left open (470 header: "SELECT stays open, and
--   postgres, service_role and supabase_admin are untouched"). Revoking ALL and
--   re-granting SELECT, rather than naming seven privileges, is deliberate:
--   it is exact on any server version, it cannot miss a privilege added in a
--   later Postgres release, and it is idempotent - a second run leaves the same
--   state.
--
-- WHY THE APPLIER CANNOT DO IT
--
--   The three relations are owned by `supabase_admin`. The applier connects as
--   `postgres`, and `postgres` is not a member of `supabase_admin`:
--   pg_has_role('postgres','supabase_admin','USAGE') is false, and
--   `supabase_admin` is the only superuser in the Supabase image
--   (docs/SECURITY.md, the row for this finding). A REVOKE by a role that
--   neither owns the object nor holds grant option on it raises no error and
--   changes nothing. That is the whole mechanism, and it is why the fix is a
--   role change rather than a better statement.
--
-- WHAT "SILENT NO-OP" LOOKED LIKE WHEN IT WAS MEASURED
--
--   Three statements of exactly this shape are already in the tree:
--   448_db_hardening_anon_surface.sql, lines 711, 712 and 758 -
--       REVOKE INSERT, UPDATE, DELETE, TRUNCATE, TRIGGER ON public."geography_columns" FROM anon;
--       REVOKE INSERT, UPDATE, DELETE, TRUNCATE, TRIGGER ON public."geometry_columns" FROM anon;
--       REVOKE INSERT, UPDATE, DELETE, TRUNCATE, TRIGGER ON public."spatial_ref_sys" FROM anon;
--   They ran. They succeeded. Nothing changed: geography_columns still showed
--   four grant rows afterwards (docs/SECURITY.md, same row), and 470 then chose
--   triggers instead of a revoke for the same reason ("The owner is
--   supabase_admin, so postgres cannot REVOKE (no grant option: a REVOKE is a
--   silent no-op)").
--
--   Note what those three statements also get wrong even when run as the owner:
--   they name `anon` only. `authenticated` holds the same privileges, so a
--   revoke from anon alone leaves every signed-in user able to rewrite the
--   projection table, and the audit afterwards reads "revoked" and moves on.
--   That is the failure mode this file exists to avoid, so it names both roles
--   and PUBLIC.
--
-- THE STATE IT IS REMOVING, MEASURED ON PRODUCTION 2026-12-08
--
--   relacl on all three relations:
--     supabase_admin=arwdDxtm/supabase_admin | postgres=arwdDxtm/supabase_admin
--     | anon=arwdDxtm/supabase_admin | authenticated=arwdDxtm/supabase_admin
--     | service_role=arwdDxtm/supabase_admin | =r/supabase_admin
--
--   arwdDxtm is INSERT, SELECT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
--   and (Postgres 17) MAINTAIN. So anon and authenticated each hold all seven
--   write-class privileges on all three relations: 26 held privileges in total,
--   measured by the verification block below. `=r` is PUBLIC holding SELECT,
--   inherited by every role - the grant 864 warns about, because a per-role ACL
--   listing does not show it and has_table_privilege still says true.
--
--   The m in arwdDxtm is Postgres 17's MAINTAIN. REVOKE ALL is version-proof,
--   which is why the revoke is written that way. The verification has to be
--   version-proof too, and it was not: a privilege list naming MAINTAIN handed
--   to has_table_privilege() raises 'unrecognized privilege type: "MAINTAIN"'
--   on a server before 17, and this file is one transaction, so the whole run
--   aborted and the three REVOKEs rolled back with it - measured on 16.2 on
--   2026-12-08. The list block 4 verifies against is therefore built from
--   server_version_num: seven privileges from 17 on, six before it, where
--   MAINTAIN does not exist to be checked. REVOKE ALL itself is unchanged.
--
-- WHAT IT PROTECTS, AND WHAT IT DOES NOT DO
--
--   Before: anyone holding the public anon key, and any signed-in user, could
--   INSERT, UPDATE, DELETE or TRUNCATE spatial_ref_sys - the table ST_Transform
--   reads - and could write through geometry_columns, whose INSTEAD OF rules
--   swallow the write (measured in CI run 47565735598: anon INSERT, UPDATE and
--   DELETE on geometry_columns were all accepted by the ACL while
--   geography_columns refused with 55000).
--
--   After: those privileges are gone, and 470's triggers
--   (spatial_ref_sys_block_row, spatial_ref_sys_block_trunc) become the second
--   line rather than the only one. 864's residue list, v_residue, shrinks to
--   nothing: its probe stops finding a write path because there is no longer a
--   grant to find.
--
--   It does NOT:
--     * touch postgres, service_role or supabase_admin - they keep arwdDxtm.
--       postgres is the applier, service_role is the service key and bypasses
--       RLS by design, supabase_admin is the owner.
--     * remove SELECT from anyone. That is the read path 470 kept open.
--     * enable RLS on any of the three, or drop 470's triggers, or alter them.
--     * change 448, 470 or 864. Those files are history; this is the operation
--       they pointed at.
--
-- A RESTORE PUTS IT BACK
--
--   000_baseline.sql grants these privileges explicitly: line 23211 grants
--   SELECT on spatial_ref_sys to PUBLIC, and lines 23188-23210 grant the full
--   set to anon, authenticated, service_role, postgres and supabase_admin. So
--   any database rebuilt from the baseline - a restore, a fresh CI database, a
--   rehearsal - comes back with the write grants and this task has to be run
--   again on it. That is recorded here and not solved here: this is a
--   production operation on its own clock, and the restore recipe
--   (tool/restore_recipe.py) links to this file rather than running it.
--
-- HOW TO RUN
--
--   As a role that owns the three relations, with ON_ERROR_STOP on:
--
--     psql "$DB" -v ON_ERROR_STOP=1 -f tool/prod_postgis_acl_revoke.sql
--
--   The Supabase SQL editor connects as `postgres`, which does not own them.
--   Block 1 below refuses there, by name, instead of letting three REVOKEs
--   no-op and the run report success. That refusal is the point: a run that
--   cannot work should say so before it starts, not after it "finishes".
--
--   Blocks 1-4 are one transaction. If block 4 fails, the COMMIT never happens
--   and nothing is revoked - the revokes and the proof of the revokes are the
--   same transaction, so there is no state where the grant is gone and
--   unverified. Block 5 runs after the COMMIT and reads the committed ACL back:
--   a notice emitted before a COMMIT is proof of intent, and only block 5 is
--   proof the change landed. If its after lines are missing, the revoke did not
--   commit, whatever the notices above it said.
--
-- VERIFICATION (block 4), AND THE EVIDENCE IT WORKS
--
--   Block 4 does not describe a check; it is the check, and it has been run
--   both ways before this file was written:
--     * on staging, which was built without the dump's grants, it passes -
--       zero write-class privileges held, read path intact.
--     * on production, on 2026-12-08, it raised with the 26 privileges listed
--       above. A check that has only ever passed is a check nobody has tested;
--       this one has a failing measurement on the target it is about to run
--       against, and the failure names every privilege it intends to remove.
--
--   It also asserts that exactly three relations were found. A query that
--   returns nothing because a name is spelled wrong looks identical to a
--   database with nothing left to revoke, and this file must not be able to
--   confuse the two.
--
--   READING THE RESULT. Every notice block 4 emits is emitted inside the
--   transaction, before the COMMIT, so it proves the revoke would commit - not
--   that it did. The `postgis-acl after:` lines from block 5 are a fresh read
--   of the committed rows and are the only proof the change landed. A run that
--   stops before the COMMIT leaves block 4's success notice on the screen and
--   nothing revoked; a run whose after lines are absent did not commit.
--
-- ROLLBACK
--
--   The inverse is the measured pre-state, exactly - the full arwdDxtm for anon
--   and authenticated on all three. Restoring it re-opens the hole, so it is
--   here as text to be run by hand, not as a second section of this file:
--
--     GRANT INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, MAINTAIN
--       ON TABLE public.geography_columns TO anon, authenticated;
--     GRANT INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, MAINTAIN
--       ON TABLE public.geometry_columns  TO anon, authenticated;
--     GRANT INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, MAINTAIN
--       ON TABLE public.spatial_ref_sys   TO anon, authenticated;
--     GRANT SELECT ON TABLE public.geography_columns TO PUBLIC;
--     GRANT SELECT ON TABLE public.geometry_columns  TO PUBLIC;
--     GRANT SELECT ON TABLE public.spatial_ref_sys   TO PUBLIC;
--
--   (On a server older than 17, drop MAINTAIN from the three GRANTs.)
-- ===========================================================================

BEGIN;

-- ─── 1. precondition: this file's mechanism is ownership ────────────────────
-- A REVOKE from a non-owner is a no-op that reports success. This block asserts
-- the one fact the revokes below depend on, and nothing else.
DO $precondition$
DECLARE
  v_found   int;
  v_foreign text;
BEGIN
  SELECT count(*) INTO v_found
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND c.relname IN ('geography_columns','geometry_columns','spatial_ref_sys');

  IF v_found <> 3 THEN
    RAISE EXCEPTION 'postgis-acl: expected 3 relations in public, found %. Refusing: a missing relation here means a misspelled name or a database without PostGIS, and either one would make block 4 pass for the wrong reason.', v_found;
  END IF;

  SELECT string_agg(format('%s (owner %s)', c.relname, pg_get_userbyid(c.relowner)), ', ')
    INTO v_foreign
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND c.relname IN ('geography_columns','geometry_columns','spatial_ref_sys')
     AND c.relowner <> (SELECT oid FROM pg_roles WHERE rolname = current_user);

  IF v_foreign IS NOT NULL THEN
    RAISE EXCEPTION 'postgis-acl: connected as %, which does not own %. A REVOKE from this role raises nothing and changes nothing, which is how 448 reported success without removing a grant and why 470 closed the same hole with triggers instead. Run this as a role that owns the three relations (supabase_admin); the Supabase SQL editor connects as postgres and cannot do it.', current_user, v_foreign;
  END IF;

  RAISE NOTICE 'postgis-acl: precondition ok - % owns all three relations', current_user;
END
$precondition$;

-- ─── 2. remove the write-class privileges, from both roles and PUBLIC ───────
-- ALL rather than a named list: it is exact on every server version, it cannot
-- miss a privilege added in a later Postgres release, and it is idempotent.
-- PUBLIC is named because the ACL carries `=r` - an inherited grant that no
-- per-role listing shows.
REVOKE ALL ON TABLE public.geography_columns FROM anon, authenticated, PUBLIC;
REVOKE ALL ON TABLE public.geometry_columns  FROM anon, authenticated, PUBLIC;
REVOKE ALL ON TABLE public.spatial_ref_sys   FROM anon, authenticated, PUBLIC;

-- ─── 3. restore the read path 470 deliberately left open ────────────────────
-- spatial_ref_sys is read by ST_Transform as the calling role, so anon and
-- authenticated need SELECT. geography_columns and geometry_columns are
-- PostGIS metadata views; SELECT on them is what PostGIS clients expect.
GRANT SELECT ON TABLE public.geography_columns TO anon, authenticated, PUBLIC;
GRANT SELECT ON TABLE public.geometry_columns  TO anon, authenticated, PUBLIC;
GRANT SELECT ON TABLE public.spatial_ref_sys   TO anon, authenticated, PUBLIC;

-- ─── 4. verification: exactly three relations, no write-class privilege ─────
-- This is the block that was run against production on 2026-12-08 and raised
-- with 26 privileges, and against staging, where it passed. Same text.
DO $verify$
DECLARE
  v_rel_count int;
  v_held      int;
  v_list      text;
  v_read_ok   boolean;
  -- The privilege list this block verifies against, built from the server rather
  -- than written once. MAINTAIN exists from 17 (server_version_num 170000) and
  -- has_table_privilege() raises 'unrecognized privilege type' for it before
  -- that, which aborted this file on 16.2 and rolled the revokes back. A literal
  -- list here made the verification less portable than the REVOKE ALL it checks.
  v_write     text[] := CASE
                          WHEN current_setting('server_version_num')::int >= 170000
                          THEN ARRAY['INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN']
                          ELSE ARRAY['INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']
                        END;
BEGIN
  WITH rel AS (
    SELECT c.oid, c.relname, c.relkind
      FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public'
       AND c.relname IN ('geography_columns','geometry_columns','spatial_ref_sys')
  ), privs AS (
    SELECT rel.relname, rel.relkind, p.priv
      FROM rel
      CROSS JOIN LATERAL (
        SELECT unnest(CASE WHEN rel.relkind = 'r'
                           THEN v_write
                           ELSE ARRAY['INSERT','UPDATE','DELETE'] END) AS priv
      ) p
  ), held AS (
    SELECT privs.relname, r.role, privs.priv
      FROM privs
      CROSS JOIN (VALUES ('anon'), ('authenticated')) AS r(role)
     WHERE has_table_privilege(r.role, format('public.%I', privs.relname), privs.priv)
    UNION ALL
    SELECT rel.relname, 'PUBLIC', a.privilege_type
      FROM rel
      CROSS JOIN LATERAL aclexplode(
        (SELECT relacl FROM pg_class WHERE oid = rel.oid)) a
     WHERE a.grantee = 0
       AND a.privilege_type = ANY(v_write)
  )
  SELECT (SELECT count(*) FROM rel),
         (SELECT count(*) FROM held),
         (SELECT string_agg(format('%s: %s has %s', relname, role, priv), ' | ' ORDER BY relname, role, priv) FROM held)
    INTO v_rel_count, v_held, v_list;

  IF v_rel_count <> 3 THEN
    RAISE EXCEPTION 'postgis-acl: verification saw % relation(s), expected 3. Zero rows because a name is wrong is indistinguishable from nothing left to revoke, so this is a failure.', v_rel_count;
  END IF;

  IF v_held <> 0 THEN
    RAISE EXCEPTION 'postgis-acl: % write-class privilege(s) still held: %', v_held, v_list;
  END IF;

  SELECT bool_and(has_table_privilege('anon', format('public.%I', c.relname), 'SELECT')
              AND has_table_privilege('authenticated', format('public.%I', c.relname), 'SELECT'))
    INTO v_read_ok
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND c.relname IN ('geography_columns','geometry_columns','spatial_ref_sys');

  IF v_read_ok IS NOT TRUE THEN
    RAISE EXCEPTION 'postgis-acl: the read path is gone for anon or authenticated. ST_Transform reads spatial_ref_sys as the calling role; a revoke that takes SELECT with it breaks geography, not just writes.';
  END IF;

  RAISE NOTICE 'postgis-acl: verified inside this transaction - 3 relations, 0 write-class privileges held by anon, authenticated or PUBLIC, SELECT intact for anon and authenticated. Nothing is committed yet: block 5 reads the committed state back after the COMMIT, and that is the evidence that this landed.';
END
$verify$;

COMMIT;

-- ─── 5. read back what was committed ───────────────────────────────────────
-- After the COMMIT, on purpose, and the only evidence in this file that the
-- revoke landed. Everything above this line was emitted inside the transaction:
-- a connection lost before the COMMIT leaves a reader holding proof of a revoke
-- that rolled back. This block cannot run unless the commit happened, and it
-- reads the committed rows rather than restating what the file meant to do.
-- Measured and printed, not asserted: this is the before/after a reader in a
-- year will want, and the file's own text is not evidence of it.
DO $record$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT c.relname, pg_get_userbyid(c.relowner) AS owner,
           array_to_string(c.relacl, ' | ') AS acl
      FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public'
       AND c.relname IN ('geography_columns','geometry_columns','spatial_ref_sys')
     ORDER BY c.relname
  LOOP
    RAISE NOTICE 'postgis-acl after: % (owner %) acl = %', r.relname, r.owner, r.acl;
  END LOOP;
END
$record$;
