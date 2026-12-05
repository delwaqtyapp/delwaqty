-- Rollback of 818: restores the pre-818 reject_settlement_request body verbatim (the baseline body).
-- No schema change to undo; the notification type and the audit action are values, not objects, so a
-- row written before a rollback stays readable.
-- After a rollback, a rejected payout strands its commissions again. Only roll back if 818's repair
-- itself is the problem, and say so in the incident note.
CREATE OR REPLACE FUNCTION public.reject_settlement_request(p_settlement_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  s public.platform_settlements;
BEGIN
  IF auth.uid() IS NULL OR NOT public._is_owner_uid(auth.uid()) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  SELECT * INTO s FROM public.platform_settlements
   WHERE id = p_settlement_id FOR UPDATE;
  IF s IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF s.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'ALREADY_PROCESSED', 'status', s.status);
  END IF;
  UPDATE public.platform_settlements
     SET status = 'rejected', reviewed_at = now(), reviewed_by = auth.uid(),
         rejection_reason = p_reason
   WHERE id = s.id;
  RETURN jsonb_build_object('ok', true, 'code', 'OK');
END;
$function$;
