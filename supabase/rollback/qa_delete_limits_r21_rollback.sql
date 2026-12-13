-- QA r21 rollback: restore 533 owner_delete_wallet_limits verbatim.
-- Produced by: qa-testing-r21 lane.
CREATE OR REPLACE FUNCTION public.owner_delete_wallet_limits(p_region_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_region_id IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'GLOBAL_REQUIRED'); END IF;
  DELETE FROM public.merchant_wallet_limits WHERE region_id = p_region_id;
  INSERT INTO public.merchant_wallet_changes (actor_id, area, region_id, detail) VALUES (auth.uid(), 'limits_removed', p_region_id, '{}'::jsonb);
  RETURN jsonb_build_object('ok', true);
END;
$function$;
