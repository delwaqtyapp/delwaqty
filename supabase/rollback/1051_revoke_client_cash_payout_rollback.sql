-- Rollback of 1051: give authenticated the reach back and take service_role's
-- grant away, so the ACL is what 749 left: PUBLIC and anon revoked, authenticated
-- granted, service_role not granted.
--
-- Run it only through scripts/run_rollback.sh; this file carries no BEGIN/COMMIT
-- and applied by hand it has no all-or-nothing behaviour.
--
-- What this puts back is a client-reachable, uncapped payout request. It exists so
-- that a rollback of the pair is possible, not because that state is safe.

REVOKE ALL ON FUNCTION public.merchant_request_cash_payout(numeric, text, uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.merchant_request_cash_payout(numeric, text, uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.owner_review_merchant_cash_payout(uuid, boolean, text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.owner_review_merchant_cash_payout(uuid, boolean, text) TO authenticated;

DO $post$
DECLARE
  v_targets text[] := ARRAY['public.merchant_request_cash_payout(numeric,text,uuid)',
                            'public.owner_review_merchant_cash_payout(uuid,boolean,text)'];
  v_t text;
BEGIN
  FOREACH v_t IN ARRAY v_targets LOOP
    IF NOT has_function_privilege('authenticated', v_t::regprocedure, 'EXECUTE') THEN
      RAISE EXCEPTION '1051 rollback postcheck: authenticated still cannot execute %', v_t;
    END IF;
    IF has_function_privilege('service_role', v_t::regprocedure, 'EXECUTE') THEN
      RAISE EXCEPTION '1051 rollback postcheck: service_role still holds EXECUTE on %', v_t;
    END IF;
  END LOOP;
END
$post$;
