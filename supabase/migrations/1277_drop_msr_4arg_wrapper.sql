-- 1277: drop the four-argument merchant_stop_remittance, because nothing calls it.
--
-- 907 (907_insurance_reassign_ledger_and_release.sql:855-930) gave merchant_stop_remittance a fifth
-- parameter, p_expected_driver_id, so a merchant whose screen still shows the captain he accepted
-- cannot settle against the captain who holds the order now. It kept the four-argument form as a
-- wrapper that delegates with NULL, in its own words "so today's builds behave exactly as they do
-- now", and left removing it to "the build that starts sending the parameter".
--
-- That build does not exist. Measured at master 1aa43cadb, across every client source in this
-- repository and its whole history:
--   * `grep -rn 'merchant_stop_remittance' lib pos web` finds nothing but a comment naming the
--     settlement kind ('stop_remittance') at lib/features/provider/merchant/data/direct_payments_api.dart:234;
--   * `git log --oneline -S'merchant_stop_remittance' -- lib pos web` returns no commit at all, so no
--     build cut from this repository has ever called it from a client;
--   * no SQL body calls the four-argument form either: 908 uses the identity string to pick which
--     merchant_stop_remittance body to patch and prefers the five-argument form, which exists;
--   * the only caller of the five-argument body is that four-argument wrapper itself.
--
-- So the wrapper is a compatibility shim for a caller that was never written, and it is not free: it
-- is a second SECURITY DEFINER entry point on a money path, reachable by any authenticated caller,
-- which settles an obligation with no captain check at all. Every extra way into that path is a way
-- in that does not enforce the guard the five-argument form carries.
--
-- What this file refuses to do: drop the four-argument form if the five-argument form is missing
-- (that would leave no RPC at all), or drop a four-argument function whose body is not 907's
-- delegating wrapper (that would delete work). Both are checked before the DROP; the postcheck
-- asserts what is left, including that the surviving body still carries 907's guard.
--
-- Residual, stated so nobody reads this as more than it is: a client binary already in a store is
-- not in this repository, so "uncalled" is a claim about every build that can be cut from this
-- source tree. If a deployed binary turns out to call the four-argument form, the rollback in
-- supabase/rollback/1277_drop_msr_4arg_wrapper_rollback.sql restores it exactly as 907 wrote it,
-- grants included.

BEGIN;

DO $msr4$
DECLARE
  v_sig4 text := 'public.merchant_stop_remittance(uuid,numeric,text,text)';
  v_sig5 text := 'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)';
  v_def text;
  v_n int;
BEGIN
  IF to_regprocedure(v_sig4) IS NULL THEN
    RAISE NOTICE '1277: the four-argument merchant_stop_remittance is already absent, nothing to drop';
    RETURN;
  END IF;

  IF to_regprocedure(v_sig5) IS NULL THEN
    RAISE EXCEPTION '1277: the five-argument merchant_stop_remittance is missing; refusing to drop the four-argument form and leave no RPC behind';
  END IF;

  v_def := pg_get_functiondef(v_sig4::regprocedure);
  IF position('merchant_stop_remittance(p_obligation_id, p_actual_amount, p_reason, p_mode, NULL::uuid)' in v_def) = 0 THEN
    RAISE EXCEPTION '1277: the four-argument merchant_stop_remittance is not the delegating wrapper 907 installed; refusing to drop a body that does its own work';
  END IF;

  DROP FUNCTION public.merchant_stop_remittance(uuid,numeric,text,text);

  IF to_regprocedure(v_sig4) IS NOT NULL THEN
    RAISE EXCEPTION '1277 postcheck: the four-argument merchant_stop_remittance survived the drop';
  END IF;
  IF to_regprocedure(v_sig5) IS NULL THEN
    RAISE EXCEPTION '1277 postcheck: the five-argument merchant_stop_remittance is gone';
  END IF;
  SELECT count(*) INTO v_n FROM pg_proc WHERE proname = 'merchant_stop_remittance';
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1277 postcheck: % merchant_stop_remittance functions remain, expected exactly one', v_n;
  END IF;
  IF position('907:EXPECT:START' in pg_get_functiondef(v_sig5::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1277 postcheck: the surviving body has lost the captain guard 907 installed';
  END IF;
  IF NOT has_function_privilege('authenticated', v_sig5, 'EXECUTE') THEN
    RAISE EXCEPTION '1277 postcheck: authenticated lost EXECUTE on the surviving merchant_stop_remittance';
  END IF;
  RAISE NOTICE '1277: dropped %; the five-argument form remains, keeps the 907 captain guard and stays executable by authenticated', v_sig4;
END
$msr4$;

COMMIT;
