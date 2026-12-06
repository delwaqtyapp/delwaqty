-- 961: a merchant cannot create a payout request while their region is
-- unresolved. Migration number assigned by Main. No top-level BEGIN/COMMIT.
--
-- Why: 610 (M2) scoped payout review, list, mark-paid and reverse to the
-- merchant's region and kept it fail-closed on purpose: "an unresolvable
-- region must not silently mean every region". A merchant with no
-- user_region_preferences row could still create a request, which then
-- sat reviewable by the owner only (REGION_UNKNOWN). Nothing server-side
-- writes a merchant's preference, so that state is current behaviour, not a
-- historical accident. This migration fixes the cause at the request: the
-- state "payout request exists and the merchant region is unknown" can no
-- longer be created through the client path.
--
-- Deliberately NOT done: no fallback to the root region in the payout
-- gates (that would widen the approver set to country-scope admins to
-- compensate for a missing field), and admin_review_payout /
-- merchant_request_payout bodies are not touched (so no body md5 pin is
-- needed). The gate is a BEFORE INSERT trigger on merchant_payout_requests,
-- the single choke point, resolving the region with the same function the
-- review gate uses (_member_region_id on the merchant owner).
--
-- Scope: fires only when auth.uid() is set (a client session through
-- merchant_request_payout). Inserts by postgres/service_role with no JWT
-- (fixtures, back-office repair) are not gated, and the owner path of the
-- review RPCs is unchanged.
--
-- Client surface: the refusal is an exception whose message starts with
-- REGION_UNRESOLVED, not the jsonb {ok:false,code} shape the other refusals
-- use, because producing that needs merchant_request_payout's body replaced
-- (pre-image pin). Mapping the message to a "set your location" prompt in
-- the app is a separate item.
DO $pre961$
BEGIN
  IF to_regprocedure('public._member_region_id(uuid)') IS NULL THEN
    RAISE EXCEPTION '961 precondition: _member_region_id missing';
  END IF;
  IF to_regclass('public.merchant_payout_requests') IS NULL
     OR to_regclass('public.merchants') IS NULL THEN
    RAISE EXCEPTION '961 precondition: merchants or merchant_payout_requests missing';
  END IF;
END
$pre961$;

CREATE OR REPLACE FUNCTION public._961_payout_request_region_gate()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  SELECT m.owner_user_id INTO v_owner FROM public.merchants m WHERE m.id = NEW.merchant_id;
  IF public._member_region_id(v_owner) IS NULL THEN
    RAISE EXCEPTION 'REGION_UNRESOLVED: set your location before requesting a payout'
      USING HINT = 'Detect or choose a region in the app, then request again.';
  END IF;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._961_payout_request_region_gate() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS merchant_payout_requests_961_region_gate ON public.merchant_payout_requests;
CREATE TRIGGER merchant_payout_requests_961_region_gate
  BEFORE INSERT ON public.merchant_payout_requests
  FOR EACH ROW EXECUTE FUNCTION public._961_payout_request_region_gate();
