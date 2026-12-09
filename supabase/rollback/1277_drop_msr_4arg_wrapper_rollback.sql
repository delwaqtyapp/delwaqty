-- Rollback for 1277: restore the four-argument merchant_stop_remittance exactly as 907 left it.
--
-- 907 (907_insurance_reassign_ledger_and_release.sql:920-923) wrote it as a one-line SQL wrapper that
-- delegates to the five-argument body with NULL, SECURITY DEFINER, search_path pinned, and it copied
-- the four-argument grants onto the five-argument form. This restores that body and gives it the
-- access it had: EXECUTE to authenticated, nothing to PUBLIC or anon.
--
-- No BEGIN;/COMMIT; in this file on purpose: the runner applies a rollback inside one transaction
-- with ON_ERROR_STOP set, and a file that opens or closes its own defeats that.

DO $rb$
DECLARE
  v_sig4 text := 'public.merchant_stop_remittance(uuid,numeric,text,text)';
  v_sig5 text := 'public.merchant_stop_remittance(uuid,numeric,text,text,uuid)';
BEGIN
  IF to_regprocedure(v_sig5) IS NULL THEN
    RAISE EXCEPTION '1277 rollback: the five-argument merchant_stop_remittance is missing; a wrapper delegating to it cannot be restored';
  END IF;
  IF to_regprocedure(v_sig4) IS NOT NULL THEN
    RAISE NOTICE '1277 rollback: the four-argument merchant_stop_remittance is already present, leaving it as it is';
    RETURN;
  END IF;

  CREATE OR REPLACE FUNCTION public.merchant_stop_remittance(p_obligation_id uuid, p_actual_amount numeric, p_reason text, p_mode text)
   RETURNS jsonb LANGUAGE sql SECURITY DEFINER
   SET search_path TO 'public', 'pg_temp'
  AS $wrapper$ SELECT public.merchant_stop_remittance(p_obligation_id, p_actual_amount, p_reason, p_mode, NULL::uuid) $wrapper$;

  REVOKE ALL ON FUNCTION public.merchant_stop_remittance(uuid,numeric,text,text) FROM PUBLIC;
  REVOKE ALL ON FUNCTION public.merchant_stop_remittance(uuid,numeric,text,text) FROM anon;
  GRANT EXECUTE ON FUNCTION public.merchant_stop_remittance(uuid,numeric,text,text) TO authenticated;

  IF position('merchant_stop_remittance(p_obligation_id, p_actual_amount, p_reason, p_mode, NULL::uuid)'
              in pg_get_functiondef(v_sig4::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1277 rollback: the restored four-argument form does not delegate to the five-argument form';
  END IF;
  RAISE NOTICE '1277 rollback: restored % as the delegating wrapper', v_sig4;
END
$rb$;
