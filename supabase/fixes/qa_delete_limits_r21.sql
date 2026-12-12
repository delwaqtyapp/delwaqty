-- QA r21 fix (prepared, NOT merged, no migration number chosen -- DB keeper
-- owns numbers): owner_delete_wallet_limits NO_REGION + nothing-deleted guard.
-- Read on 533_merchant_commission_wallet.sql:593-606 (delete) vs 578-591
-- (set, which already refuses NO_REGION). Body unchanged except the two
-- guards. No GET DIAGNOSTICS ROW_COUNT (AGENTS R11 money-path rule):
-- DELETE ... RETURNING is the atomic nothing-deleted check, so a concurrent
-- second delete cannot write a false limits_removed audit row either.
-- Produced by: qa-testing-r21 lane.
CREATE OR REPLACE FUNCTION public.owner_delete_wallet_limits(p_region_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_deleted uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_region_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'GLOBAL_REQUIRED'); END IF;
  -- QA r21: unknown region used to return ok:true and write a
  -- limits_removed audit row although nothing could be deleted;
  -- refuse NO_REGION exactly like owner_set_wallet_limits.
  IF NOT EXISTS (SELECT 1 FROM public.regions WHERE id = p_region_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NO_REGION');
  END IF;
  DELETE FROM public.merchant_wallet_limits WHERE region_id = p_region_id
   RETURNING region_id INTO v_deleted;
  -- QA r21: known region with no limits row (incl. repeat delete) used to
  -- return ok:true + false audit; refuse NOT_FOUND, write no audit row.
  IF v_deleted IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  INSERT INTO public.merchant_wallet_changes (actor_id, area, region_id, detail) VALUES (auth.uid(), 'limits_removed', p_region_id, '{}'::jsonb);
  RETURN jsonb_build_object('ok', true);
END;
$function$;
