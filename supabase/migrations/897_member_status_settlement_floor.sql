-- 897: an Ops recompute must not lift a live settlement hold.
--
-- 882 made settlement a second writer of users.account_status: _settlement_expiry_recheck() sets a
-- captain back to 'active' when his hold has expired and nothing else holds him. But the Ops side
-- already had a writer, public._enforce_member_status(), which every moderation RPC calls after it
-- touches a sanction. It recomputes account_status from public.sanctions alone and knows nothing
-- about drivers.settlement_suspended_until, so any unrelated sanction action on a captain who is
-- suspended for settlement recomputed him to 'active' (or 'restricted') while the hold still stood.
-- The captain could then take orders with cash he has not remitted, and the settlement sweep would
-- not put him back until its next run found him again.
--
-- The fix is one predicate: a live settlement hold is a floor in that function. A sanction stricter
-- than a suspension (temporary_ban, permanent_ban) still wins over it, a deactivated account still
-- returns early, and an expired hold does not hold anyone up.
--
-- Landed after 882 and 883 on purpose: this is an Ops-path fix and does not belong inside the
-- captain-onboarding migrations, so a reviewer is never asked to approve two unrelated things at
-- once.
--
-- Rollback: supabase/rollback/897_member_status_settlement_floor_rollback.sql puts the pre-897 body
-- back verbatim.

CREATE OR REPLACE FUNCTION public._enforce_member_status(p_member_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_best text := 'active';
  v_deactivated boolean;
  v_hold boolean;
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
  -- A live settlement hold is a floor, not a cap. Settlement writes account_status too (882), so a
  -- recompute triggered by some unrelated sanction must not lift a hold that is still standing, and
  -- a sanction stricter than a suspension still wins over it.
  SELECT EXISTS (
    SELECT 1 FROM public.drivers d
     WHERE d.user_id = p_member_id
       AND d.settlement_suspended_until IS NOT NULL
       AND d.settlement_suspended_until > now()
  ) INTO v_hold;
  IF v_hold
     AND public._sanction_strictness(public._sanction_status_for('suspension'))
         > public._sanction_strictness(v_best) THEN
    v_best := public._sanction_status_for('suspension');
  END IF;

  UPDATE public.users SET account_status = v_best WHERE id = p_member_id;
END;
$function$
;
