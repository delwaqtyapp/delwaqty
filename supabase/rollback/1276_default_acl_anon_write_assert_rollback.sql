-- Rollback for 1276: drop the assert function. This file creates nothing else.
--
-- 1276 creates one function, public.assert_no_anon_default_acl_writes(), grants it to nobody, and
-- calls it. The call itself leaves no state behind: it reads pg_default_acl and raises or notices.
-- So the whole of the rollback is dropping the function, and the proof is an empty end-state diff
-- against a chain that never applied this file.
--
-- Guarded on existence, and it says what it did: a rollback that silently matches nothing is the
-- failure mode this repository has paid for more than once.
--
-- No BEGIN;/COMMIT; in this file on purpose: the runner applies a rollback inside one transaction
-- with ON_ERROR_STOP set, and a file that opens or closes its own transaction defeats that.

DO $rb$
DECLARE
  v_oid oid := to_regprocedure('public.assert_no_anon_default_acl_writes()');
BEGIN
  IF v_oid IS NULL THEN
    RAISE NOTICE '1276 rollback: public.assert_no_anon_default_acl_writes() is already absent, nothing to drop';
    RETURN;
  END IF;
  DROP FUNCTION public.assert_no_anon_default_acl_writes();
  IF to_regprocedure('public.assert_no_anon_default_acl_writes()') IS NOT NULL THEN
    RAISE EXCEPTION '1276 rollback: the function survived the drop';
  END IF;
  RAISE NOTICE '1276 rollback: dropped public.assert_no_anon_default_acl_writes()';
END
$rb$;
