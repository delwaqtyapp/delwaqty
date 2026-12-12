-- QA r21 fix (prepared, NOT merged, no migration number chosen -- DB keeper
-- owns numbers): owner_update_wallet_settings range guards for
-- warn_lead_hours, override_hours, unlock_buffer, both commission pcts
-- and lock_enabled.
-- Read on master 6fab14d1 / 533_merchant_commission_wallet.sql:17,20,548-572;
-- body unchanged except the OUT_OF_RANGE guards. Produced by: qa-testing-r21 lane.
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
  -- QA r21: warn_lead_hours outside 0..48 (or non-integer) used to die as a
  -- raw CHECK/cast error; refuse cleanly like owner_set_wallet_limits.
  IF p_settings ? 'warn_lead_hours' AND (
       (p_settings->>'warn_lead_hours') !~ '^-?[0-9]{1,9}$'
       OR (p_settings->>'warn_lead_hours')::integer NOT BETWEEN 0 AND 48) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OUT_OF_RANGE', 'field', 'warn_lead_hours');
  END IF;
  -- QA r21: override_hours outside 1..168 (533:20 CHECK) or non-integer used
  -- to die as a raw CHECK/cast error; the {1,9} cap keeps the cast itself from
  -- overflowing on huge digit strings before BETWEEN can refuse cleanly.
  IF p_settings ? 'override_hours' AND (
       (p_settings->>'override_hours') !~ '^-?[0-9]{1,9}$'
       OR (p_settings->>'override_hours')::integer NOT BETWEEN 1 AND 168) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OUT_OF_RANGE', 'field', 'override_hours');
  END IF;
  -- QA r21: unlock_buffer below 0 (533:17 CHECK), above numeric(10,2), or
  -- non-numeric used to die raw; refuse cleanly. Exponent forms the old cast
  -- accepted (1e2) stay accepted. JSON null still falls through to the
  -- COALESCE no-op, unchanged.
  IF p_settings ? 'unlock_buffer' AND (
       (p_settings->>'unlock_buffer') !~ '^-?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]{1,3})?$'
       OR (p_settings->>'unlock_buffer')::numeric NOT BETWEEN 0 AND 99999999.99) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OUT_OF_RANGE', 'field', 'unlock_buffer');
  END IF;
  -- QA r21: commission pcts outside 0..50 (533:15-16 CHECK, numeric(5,2))
  -- used to die raw (CHECK/overflow) or round silently across the bound
  -- (50.004 -> 50.00, -0.001 -> 0.00); refuse on the raw value, cleanly.
  IF p_settings ? 'merchant_commission_pct' AND (
       (p_settings->>'merchant_commission_pct') !~ '^-?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]{1,3})?$'
       OR (p_settings->>'merchant_commission_pct')::numeric NOT BETWEEN 0 AND 50) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OUT_OF_RANGE', 'field', 'merchant_commission_pct');
  END IF;
  IF p_settings ? 'delivery_commission_pct' AND (
       (p_settings->>'delivery_commission_pct') !~ '^-?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]{1,3})?$'
       OR (p_settings->>'delivery_commission_pct')::numeric NOT BETWEEN 0 AND 50) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'OUT_OF_RANGE', 'field', 'delivery_commission_pct');
  END IF;
  -- QA r21: lock_enabled non-boolean ('maybe') used to die as a raw cast
  -- error; refuse INVALID. Spellings the old cast accepted (yes/1/on...)
  -- stay accepted; JSON null still falls through to the COALESCE no-op.
  IF p_settings ? 'lock_enabled'
     AND (p_settings->>'lock_enabled') IS NOT NULL
     AND lower(p_settings->>'lock_enabled') NOT IN
         ('true','false','t','f','yes','no','y','n','on','off','1','0') THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID', 'field', 'lock_enabled');
  END IF;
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
