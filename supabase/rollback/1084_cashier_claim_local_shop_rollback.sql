-- Rollback for 1084: drops the claim function.
--
-- It refuses while any pending credential is claimed, because dropping the function does not
-- undo a claim - the merchants and device rows it created stay - and a rollback that leaves
-- the work behind while removing the only way to see it is worse than one that stops and
-- says so. Rows that were never claimed are untouched and can be claimed again if this is
-- re-applied.
-- No top-level BEGIN/COMMIT.

DO $guard$
DECLARE
  v_claimed integer;
BEGIN
  IF to_regclass('public.cashier_pending_devices') IS NOT NULL THEN
    EXECUTE 'SELECT count(*) FROM public.cashier_pending_devices WHERE claimed_at IS NOT NULL' INTO v_claimed;
    IF v_claimed > 0 THEN
      RAISE EXCEPTION
        '1084 rollback: % pending credential(s) are already claimed. Dropping the claim function does not undo the merchants and devices it created; deal with those deliberately first.',
        v_claimed;
    END IF;
  END IF;
END
$guard$;

DROP FUNCTION IF EXISTS public.cashier_claim_local_shop(text, uuid, text, text, text);
