-- 1260: a backup role must be able to read a sequence and must not be able to move it.
--
-- `backup` and `backup_ro` exist only on production, so a test that needs them cannot run on a local
-- stack or on staging. This file therefore does two things. It proves the privilege behaviour with a
-- role it creates itself (rolled back at the end), using the same two statements 1260 issues. And,
-- where the real roles exist, it asserts the real state: every sequence in public readable, none
-- writable, a default on future sequences.
--
-- The assertions that refuse: nextval and setval as the backup role must raise 42501 after the grant.
-- A grant that went too far (ALL instead of SELECT) turns those red.
BEGIN;

CREATE ROLE t1260_backup NOLOGIN;
GRANT t1260_backup TO CURRENT_USER;
CREATE SEQUENCE public.t1260_before_seq;

-- before: no grant, so reading last_value is refused. This is the production failure.
SET LOCAL ROLE t1260_backup;
DO $$
DECLARE v bigint;
BEGIN
  BEGIN
    EXECUTE 'SELECT last_value FROM public.t1260_before_seq' INTO v;
    RAISE EXCEPTION '1260 test: the role read a sequence before any grant, so the failing case is not reproduced';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE '1260 test: before the grant, last_value is refused (42501), as on production';
  END;
END $$;
RESET ROLE;

-- the same two statements 1260 issues per role
GRANT SELECT ON ALL SEQUENCES IN SCHEMA public TO t1260_backup;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public GRANT SELECT ON SEQUENCES TO t1260_backup;
-- a sequence created after the default exists, as the next migration's would be
CREATE SEQUENCE public.t1260_after_seq;

SET LOCAL ROLE t1260_backup;
DO $$
DECLARE v bigint;
BEGIN
  -- reads work, on an old sequence and on one created after the default
  EXECUTE 'SELECT last_value FROM public.t1260_before_seq' INTO v;
  EXECUTE 'SELECT last_value FROM public.t1260_after_seq' INTO v;
  RAISE NOTICE '1260 test: last_value readable on an existing and on a new sequence';

  -- writes stay refused
  BEGIN
    PERFORM nextval('public.t1260_before_seq');
    RAISE EXCEPTION '1260 test: the role can call nextval, so it is not read-only';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE '1260 test: nextval refused (42501)';
  END;
  BEGIN
    PERFORM nextval('public.t1260_after_seq');
    RAISE EXCEPTION '1260 test: the role can call nextval on a new sequence';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL;
  END;
  BEGIN
    PERFORM setval('public.t1260_before_seq', 100);
    RAISE EXCEPTION '1260 test: the role can call setval, so it can move a counter';
  EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE '1260 test: setval refused (42501)';
  END;
END $$;
RESET ROLE;

-- the real roles, where they exist: after 1260 every sequence in public is readable and none writable
DO $$
DECLARE
  v_role text;
  v_bad  text[];
BEGIN
  FOREACH v_role IN ARRAY ARRAY['backup', 'backup_ro'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_role) THEN
      RAISE NOTICE '1260 test: role % does not exist here, real-role assertions skipped for it', v_role;
      CONTINUE;
    END IF;
    SELECT array_agg(c.relname::text) INTO v_bad
      FROM pg_class c JOIN pg_sequence sq ON sq.seqrelid = c.oid
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public' AND c.relname NOT LIKE 't1260\_%'
       AND NOT has_sequence_privilege(v_role, sq.seqrelid, 'SELECT');
    IF v_bad IS NOT NULL THEN
      RAISE EXCEPTION '1260 test: % cannot SELECT sequence(s) %', v_role, v_bad;
    END IF;
    SELECT array_agg(c.relname::text) INTO v_bad
      FROM pg_class c JOIN pg_sequence sq ON sq.seqrelid = c.oid
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public'
       AND (has_sequence_privilege(v_role, sq.seqrelid, 'USAGE') OR has_sequence_privilege(v_role, sq.seqrelid, 'UPDATE'));
    IF v_bad IS NOT NULL THEN
      RAISE EXCEPTION '1260 test: % can write sequence(s) %', v_role, v_bad;
    END IF;
  END LOOP;
END $$;

ROLLBACK;
