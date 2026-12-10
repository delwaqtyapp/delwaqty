-- Rollback for 1288: retire merchant_wallet_settings.delivery_commission_pct
--
-- Restores the column under its original name with NOT NULL DEFAULT 5, drops the
-- retirement comment, and reinstates 533's owner_get_wallet_settings and
-- owner_update_wallet_settings bodies verbatim (pinned by md5(prosrc) and
-- length(prosrc) as 1288 installed them, so a hand edit since is a loud failure).
--
-- What this does not restore: any value other than 5 written to the retired
-- column between the forward apply and this rollback. There was no writer other
-- than owner_update_wallet_settings, which 1288 refuses, so in practice the
-- column holds 5 or NULL everywhere.
--
-- No BEGIN/COMMIT: the apply runner owns the transaction.
--
-- The pin block runs FIRST, before any DDL. It used to run after the rename, so a mismatch
-- raised having already renamed the column back: half the rollback done, and whether that
-- stayed depended on the runner wrapping the file. As a precondition the file either matches
-- and proceeds, or refuses having changed nothing.
--
-- The digests are derived from the bodies 1288 installs. They were first taken from the 1287
-- text and never re-derived at the renumber: both bodies carry their own migration number in
-- a comment ("-- 1287: the retired 5% delivery-quote setting"), so 1287 -> 1288 changed both
-- digests at unchanged length. Same length, different digest is that edit, not a stale pin.
-- Derive them from the file this rollback belongs to, and prove it by running this file: a pin
-- re-derived by the same extractor that produced the wrong one is not proof.
DO $rg1288$
DECLARE v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.owner_get_wallet_settings()'::regprocedure;
  IF md5(v_src) <> 'a9493db32e2a3697d3252c725b0f76e1' OR length(v_src) <> 678 THEN
    RAISE EXCEPTION '1288 rollback: owner_get_wallet_settings is not the body 1288 installed (md5 % length %); refusing to overwrite',
      md5(v_src), length(v_src);
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.owner_update_wallet_settings(jsonb)'::regprocedure;
  IF md5(v_src) <> 'a13f90bf14169352b7510446e20b9276' OR length(v_src) <> 1648 THEN
    RAISE EXCEPTION '1288 rollback: owner_update_wallet_settings is not the body 1288 installed (md5 % length %); refusing to overwrite',
      md5(v_src), length(v_src);
  END IF;
END $rg1288$;

ALTER TABLE public.merchant_wallet_settings
  RENAME COLUMN retired_delivery_commission_pct TO delivery_commission_pct;

-- 1288 dropped NOT NULL, so a row can hold NULL and the rename keeps it. SET NOT NULL below
-- would then fail on that row and stop the rollback before it restored anything else. Fill it
-- with the default the column is about to be given: the only value any writer ever wrote.
UPDATE public.merchant_wallet_settings
   SET delivery_commission_pct = 5
 WHERE delivery_commission_pct IS NULL;

ALTER TABLE public.merchant_wallet_settings
  ALTER COLUMN delivery_commission_pct SET DEFAULT 5,
  ALTER COLUMN delivery_commission_pct SET NOT NULL;
COMMENT ON COLUMN public.merchant_wallet_settings.delivery_commission_pct IS NULL;

DO $rc1288$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conrelid = 'public.merchant_wallet_settings'::regclass
                AND conname = 'merchant_wallet_settings_retired_delivery_commission_pct_check') THEN
    ALTER TABLE public.merchant_wallet_settings
      RENAME CONSTRAINT merchant_wallet_settings_retired_delivery_commission_pct_check
      TO merchant_wallet_settings_delivery_commission_pct_check;
  END IF;
END $rc1288$;

CREATE OR REPLACE FUNCTION public.owner_update_wallet_settings(p_settings jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE k text; allowed text[] := ARRAY['merchant_commission_pct','delivery_commission_pct','unlock_buffer','warn_lead_hours','lock_enabled','override_hours'];
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_settings IS NULL OR jsonb_typeof(p_settings) <> 'object' THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID'); END IF;
  FOR k IN SELECT jsonb_object_keys(p_settings) LOOP
    IF NOT (k = ANY (allowed)) THEN RETURN jsonb_build_object('ok', false, 'code', 'UNKNOWN_KEY'); END IF;
  END LOOP;
  UPDATE public.merchant_wallet_settings SET
    merchant_commission_pct = COALESCE((p_settings->>'merchant_commission_pct')::numeric, merchant_commission_pct),
    delivery_commission_pct = COALESCE((p_settings->>'delivery_commission_pct')::numeric, delivery_commission_pct),
    unlock_buffer = COALESCE((p_settings->>'unlock_buffer')::numeric, unlock_buffer),
    warn_lead_hours = COALESCE((p_settings->>'warn_lead_hours')::integer, warn_lead_hours),
    lock_enabled = COALESCE((p_settings->>'lock_enabled')::boolean, lock_enabled),
    override_hours = COALESCE((p_settings->>'override_hours')::integer, override_hours),
    updated_by = auth.uid(), updated_at = now()
   WHERE id = 1;
  INSERT INTO public.merchant_wallet_changes (actor_id, area, detail) VALUES (auth.uid(), 'settings', p_settings);
  RETURN jsonb_build_object('ok', true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_get_wallet_settings()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN jsonb_build_object('ok', true,
    'settings', (SELECT to_jsonb(s) - 'id' FROM public.merchant_wallet_settings s WHERE id = 1),
    'limits', COALESCE((SELECT jsonb_agg(jsonb_build_object('region_id', region_id, 'grace_hours', grace_hours, 'debt_cap', debt_cap) ORDER BY region_id NULLS FIRST)
                          FROM public.merchant_wallet_limits), '[]'::jsonb));
END;
$function$;

DO $rp1288$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema='public' AND table_name='merchant_wallet_settings'
                AND column_name='retired_delivery_commission_pct') THEN
    RAISE EXCEPTION '1288 rollback postcheck: the retired column still exists';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema='public' AND table_name='merchant_wallet_settings'
                    AND column_name='delivery_commission_pct'
                    AND is_nullable='NO' AND column_default::numeric = 5) THEN
    RAISE EXCEPTION '1288 rollback postcheck: delivery_commission_pct is not back as NOT NULL DEFAULT 5';
  END IF;
  IF position('RETIRED_DELIVERY_COMMISSION' in pg_get_functiondef('public.owner_update_wallet_settings(jsonb)'::regprocedure)) > 0 THEN
    RAISE EXCEPTION '1288 rollback postcheck: owner_update_wallet_settings still refuses the retired key';
  END IF;
END $rp1288$;

