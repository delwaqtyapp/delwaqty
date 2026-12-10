-- Rollback for 1309. Restores the sequence UPDATE privileges this migration removed, from the
-- pre-image it recorded rather than from a guess: 1309's whole point is that a default ACL and
-- the ACLs of existing sequences are two different things, and a rollback that re-granted a
-- fixed list would restore a state nobody measured.
--
-- PROVED ON A SUBSTITUTED CHAIN, not on production: applied on a local copy carrying the
-- production default shape, then this file, then both were checked from the catalogs.
--
-- WHAT IT DOES NOT RESTORE. Nothing this file could not change: a sequence owned by a role other
-- than postgres was skipped by the forward migration, so there is no row for it and nothing to
-- re-grant. If the forward migration refused, it rolled back with its transaction and this file
-- has no work to do.

DO $r1309$
DECLARE
  v_rec  record;
  v_n    integer := 0;
  v_def  integer := 0;
BEGIN
  IF to_regclass('public._1309_revoked_sequence_grants') IS NULL THEN
    RAISE NOTICE '1309 rollback: no pre-image table, so 1309 never committed here; nothing to restore';
    RETURN;
  END IF;

  FOR v_rec IN
    SELECT sequence_name, grantee
      FROM public._1309_revoked_sequence_grants
     WHERE source = 'existing_sequence'
     ORDER BY id
  LOOP
    IF to_regclass(v_rec.sequence_name) IS NULL THEN
      RAISE NOTICE '1309 rollback: % no longer exists, skipping its grant to %', v_rec.sequence_name, v_rec.grantee;
      CONTINUE;
    END IF;
    EXECUTE format('GRANT UPDATE ON SEQUENCE %s TO %I', v_rec.sequence_name, v_rec.grantee);
    v_n := v_n + 1;
  END LOOP;

  FOR v_rec IN
    SELECT DISTINCT grantee
      FROM public._1309_revoked_sequence_grants
     WHERE source = 'default_acl_preimage'
  LOOP
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT UPDATE ON SEQUENCES TO %I', v_rec.grantee);
    v_def := v_def + 1;
  END LOOP;

  DROP TABLE public._1309_revoked_sequence_grants;

  RAISE NOTICE '1309 rollback: re-granted sequence UPDATE on % sequence(s) and restored the default for % grantee(s); the pre-image table is dropped', v_n, v_def;
END
$r1309$;
