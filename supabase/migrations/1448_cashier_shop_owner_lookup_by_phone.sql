-- 1448: the platform owner creates a shop for a merchant by naming the merchant's phone, and the
-- server turns that phone into the owner the shop belongs to.
--
-- WHY. 1444 gave both creation doors a p_owner_user_id and made the platform owner refuse a null
-- owner with OWNER_REQUIRED - so a shop created for a villager is owned by the villager and its money
-- goes to him, not to whoever pressed the button. What 1444 could not do is tell the operator how to
-- name the villager: the only identifier he has is the phone number, and there is no phone -> users.id
-- lookup anywhere in the tree. admin_search_pricing_merchants searches shop names; auth_login_resolve_email
-- is the sign-in resolver and borrowing it would put a sign-in path on a shop-creation surface.
--
-- WHAT THIS ADDS. One function, cashier_lookup_merchant_by_phone(text). Nothing else: no second creation
-- door, no change to 1444's implementation, no table, policy, grant or ACL change on any existing object.
--
-- WHO MAY CALL IT. The platform owner, and only him (_is_owner_uid, the same predicate 1444 uses). Every
-- other authenticated account gets OWNER_NOT_PERMITTED, which the POS reads as "you are creating your own
-- shop" and answers by sending a null owner - the path a merchant's own signup already takes. An
-- unauthenticated caller is refused; an account that is not active is refused.
--
-- WHAT IT MATCHES. users.phone, normalized with _normalize_egypt_phone, and only where phone_verified_at
-- is set - 472's rule, for 472's reason: an unverified number must never become a handle for a
-- security-relevant decision, and this one decides whose money a shop earns. The cost of that choice is
-- real and is stated rather than hidden: a merchant who signed up with an unverified number does not
-- resolve here, and the fix is for him to verify the number through the existing WhatsApp flow, not for
-- the operator to guess. contact_phone is NOT read, by 472's rule that no security-relevant path reads it;
-- the postcheck below asserts the body does not name it.
--
-- EXACTLY ONE. Zero matches and more than one match are different refusals with different sentences,
-- because they are different situations for the operator: nobody has that number, or the number is on more
-- than one account and a human has to decide. Neither returns a row, and neither picks one the way 472's
-- login resolver refuses to pick.
--
-- WHAT IT DOES NOT DO. It does not create, update or reassign anything; it is a read. It does not check
-- that the merchant has no shop yet - 1444's replay already answers with the existing shop when he does.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).
-- Rollback: rollback/1448_cashier_shop_owner_lookup_by_phone_rollback.sql

CREATE OR REPLACE FUNCTION public.cashier_lookup_merchant_by_phone(p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_norm text;
  v_n integer;
  v_owner uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ACCOUNT_NOT_ACTIVE');
  END IF;

  -- Only the platform owner creates a shop for somebody else. Everyone else is told plainly, and the
  -- POS reads this as "create your own shop" rather than as a failure.
  IF NOT public._is_owner_uid(v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'OWNER_NOT_PERMITTED');
  END IF;

  v_norm := public._normalize_egypt_phone(COALESCE(p_phone, ''));
  -- The canonical shape the rest of the tree tests against (472:402): +201XXXXXXXXX. An input that does
  -- not reach it is a typo or an empty box, and it is refused before any query runs.
  IF v_norm = '' OR v_norm !~ '^\+201[0-9]{9}$' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'PHONE_REQUIRED');
  END IF;

  SELECT count(*), min(u.id::text)::uuid
    INTO v_n, v_owner
    FROM public.users u
   WHERE u.account_status = 'active'
     AND u.phone_verified_at IS NOT NULL
     AND public._normalize_egypt_phone(u.phone) = v_norm;

  IF v_n = 0 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'MERCHANT_NOT_FOUND');
  END IF;
  IF v_n > 1 THEN
    -- Two accounts, one number. A machine must not pick: the operator is told to get a human involved.
    RETURN jsonb_build_object('ok', false, 'reason', 'MERCHANT_AMBIGUOUS', 'matches', v_n);
  END IF;

  RETURN jsonb_build_object('ok', true, 'owner_user_id', v_owner);
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_lookup_merchant_by_phone(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_lookup_merchant_by_phone(text) TO authenticated;

-- ─── postchecks: the shape is what the header says it is ───────────────────────────────────────────────
DO $post$
DECLARE
  v_fn text := 'public.cashier_lookup_merchant_by_phone(text)';
  v_src text;
BEGIN
  IF to_regprocedure(v_fn) IS NULL THEN
    RAISE EXCEPTION '1448 postcheck: the lookup is missing';
  END IF;

  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_fn::regprocedure) THEN
    RAISE EXCEPTION '1448 postcheck: the lookup is not SECURITY DEFINER';
  END IF;

  IF has_function_privilege('anon', v_fn, 'EXECUTE') THEN
    RAISE EXCEPTION '1448 postcheck: anon can execute the lookup';
  END IF;
  IF NOT has_function_privilege('authenticated', v_fn, 'EXECUTE') THEN
    RAISE EXCEPTION '1448 postcheck: authenticated cannot execute the lookup';
  END IF;

  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_fn::regprocedure;

  -- Every refusal in the header must be in the body: prose that describes a refusal the function does
  -- not carry is how a file claims a rule it does not have.
  IF position('OWNER_NOT_PERMITTED' IN v_src) = 0
     OR position('ACCOUNT_NOT_ACTIVE' IN v_src) = 0
     OR position('PHONE_REQUIRED' IN v_src) = 0
     OR position('MERCHANT_NOT_FOUND' IN v_src) = 0
     OR position('MERCHANT_AMBIGUOUS' IN v_src) = 0 THEN
    RAISE EXCEPTION '1448 postcheck: the lookup does not carry every refusal the header names';
  END IF;

  -- 472: no security-relevant path reads contact_phone. This one must not, and saying so in a comment is
  -- not the same as checking it.
  IF position('contact_phone' IN v_src) > 0 THEN
    RAISE EXCEPTION '1448 postcheck: the lookup reads contact_phone, which is contact-only (472)';
  END IF;

  -- The match must be on the verified column, not on an unverified one that happens to be nearby.
  IF position('phone_verified_at IS NOT NULL' IN v_src) = 0 THEN
    RAISE EXCEPTION '1448 postcheck: the lookup matches unverified numbers';
  END IF;

  -- The owner-gate must be the shared predicate, not a second copy of it.
  IF position('_is_owner_uid' IN v_src) = 0 THEN
    RAISE EXCEPTION '1448 postcheck: the lookup does not gate on _is_owner_uid';
  END IF;
END $post$;
