-- 840_search_path_hardening_rollback.sql
--
-- Puts back the config these four functions had before 840: `search_path=public`,
-- with no pg_temp. Same four statements as the migration, one clause different.
-- Bodies are untouched in both directions.
--
-- The guard refuses if any of the four is not in the 840 state, so a rollback
-- cannot quietly undo a later change to the same config.

SET lock_timeout = '5s';

DO $guard$
DECLARE
  v_cfg text;
  v_sig text;
BEGIN
  FOREACH v_sig IN ARRAY ARRAY[
    'public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)',
    'public._wallet_credit(uuid,numeric,text,text,uuid)',
    'public.deliveries_view_update()',
    'public.verify_whatsapp_otp(text,text)'
  ] LOOP
    v_cfg := NULL;
    SELECT coalesce(array_to_string(p.proconfig, ' | '), '(none)') INTO v_cfg
      FROM pg_proc p WHERE p.oid = to_regprocedure(v_sig);
    IF v_cfg IS NULL THEN
      RAISE EXCEPTION '840 rollback: % is missing', v_sig;
    END IF;
    IF v_cfg NOT LIKE '%pg_temp%' THEN
      RAISE EXCEPTION '840 rollback: % is not in the 840 state (config %), refusing to revert it', v_sig, v_cfg;
    END IF;
  END LOOP;
END $guard$;

ALTER FUNCTION public._finalize_order_cancel(uuid, text, text, boolean, boolean, boolean, text)
  SET search_path TO 'public';

ALTER FUNCTION public._wallet_credit(uuid, numeric, text, text, uuid)
  SET search_path TO 'public';

ALTER FUNCTION public.deliveries_view_update()
  SET search_path TO 'public';

ALTER FUNCTION public.verify_whatsapp_otp(text, text)
  SET search_path TO 'public';
