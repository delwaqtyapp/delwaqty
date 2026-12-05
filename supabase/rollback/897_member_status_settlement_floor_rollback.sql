-- Rollback for 897: put the pre-897 _enforce_member_status() back, verbatim from 000_baseline.sql.
-- After this an Ops recompute reads sanctions only again, and can lift a live settlement hold.

CREATE OR REPLACE FUNCTION public._enforce_member_status(p_member_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_best text := 'active';
  v_deactivated boolean;
  r record;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM public.users WHERE id = p_member_id AND account_status = 'deactivated'
  ) INTO v_deactivated;
  IF v_deactivated THEN
    RETURN;
  END IF;
  FOR r IN
    SELECT s.sanction_type
    FROM public.sanctions s
    WHERE s.target_user_id = p_member_id
      AND s.is_active
      AND s.action_status = 'active'
      AND (s.end_date IS NULL OR s.end_date >= now())
      AND public._valid_member_sanction_type(s.sanction_type)
  LOOP
    IF public._sanction_strictness(public._sanction_status_for(r.sanction_type))
       > public._sanction_strictness(v_best) THEN
      v_best := public._sanction_status_for(r.sanction_type);
    END IF;
  END LOOP;
  UPDATE public.users SET account_status = v_best WHERE id = p_member_id;
END;
$function$
;
