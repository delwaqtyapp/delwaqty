-- QA r21 rollback: restore 533 owner_update_wallet_settings verbatim.
-- Produced by: qa-testing-r21 lane.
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
