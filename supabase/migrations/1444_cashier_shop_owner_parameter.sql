-- 1444: a shop created through the cashier belongs to the merchant it was created for, not to whoever
-- pressed the button.
--
-- The defect, on this base: cashier_create_shop (1387:793-900) inserts owner_user_id = auth.uid(), and
-- cashier_create_shop_with_type_request (1381:258-330) does the same. Payout approval is owner-only (1022) and
-- SELF_REVIEW refuses an owner approving his own shop (610:745-749, kept by 971), so a shop the platform owner
-- creates for a merchant is owned by him and cannot be paid out; worse, its earnings are his. In the closed trial
-- the platform owner creates shops for villagers on their behalf, so every such shop routes its money to him.
--
-- WHAT THIS MIGRATION DOES. Both creation doors take p_owner_user_id.
--   * Null keeps today's behaviour for every caller EXCEPT the platform owner, who is refused with
--     OWNER_REQUIRED: he must name the merchant he is creating the shop for.
--   * A named owner is honoured only for the platform owner (_is_owner_uid) and only when that users row exists
--     and is active; otherwise OWNER_NOT_PERMITTED or OWNER_NOT_FOUND. Nothing invents an owner.
--   * The shop's email and phone come from the owner's users row, not the operator's.
--   * The idempotency lock and the one-shop-per-account lookup are keyed on the OWNER, so a retry by the operator
--     returns the merchant's existing shop instead of creating a second one.
--   * The two-argument signatures stay, because the shipped cashier and the tree's tests call them, and their
--     bodies DELEGATE to the three-argument implementation. One writer of owner_user_id, not two at different
--     behaviours: that split is the defect this family of work is about.
--
-- WHAT IT DOES NOT DO.
--   * It does not touch a shop that already exists. No merchants row is updated, closed, reassigned or orphaned,
--     and no staff row is written. Shops the platform owner already owns stay exactly as they are: undoing those
--     is a data correction someone decides, not a migration doing it silently.
--   * It does not change SELF_REVIEW, 1022, or any approval path.
--   * It does not change a merchant's own path: an account creating a shop for itself still owns it, as before.
--   * It does NOT make the operator able to keep running the till after creating a shop for someone else. That is
--     deliberate and it is a KNOWN GAP, not an oversight. merchant_staff refuses the platform owner outright
--     (442_shop_staff_core.sql:66-80, "the shop owner and platform admins are not staff", with is_admin true for
--     role='owner' through _is_active_admin_uid), and relaxing that guard to spare ourselves this inconvenience
--     in the same week as closing this family of holes is not a trade worth making. DURING SETUP THE MERCHANT
--     SIGNS IN ON THEIR OWN DEVICE AND RUNS THE TILL THEMSELVES. The operator's till will refuse to sell on a
--     shop it does not own (_cashier_actor, 471:30-50) - that refusal is the intended state after this change and
--     the test below pins it. A setup-operator mechanism for the trial is a separate ticket, to be built only if
--     the trial needs the operator to run a villager's till himself.
--
-- No table, policy, grant or ACL change on any existing object. No top-level BEGIN/COMMIT (the applier wraps the
-- batch). Rollback: rollback/1444_cashier_shop_owner_parameter_rollback.sql

-- ─── 1. the implementation: the owner is a parameter, and it is checked ─────────────────────────────────
--
-- KNOWN GAP, and it is the closed-trial flow: the shipped Windows cashier (pos/Delwaqty.Pos.Wpf/AccountContext.cs)
-- sends only p_name and p_type, so it lands on the two-argument door, which passes NULL::uuid. A platform-owner
-- account calling that door is then refused OWNER_REQUIRED. That is the rule working and it fails closed, but it
-- means the create-a-shop-for-a-villager flow from the shipped POS stops until the client passes an owner. Either
-- the POS changes in the same landing or that flow waits; this header says so rather than leaving it to be found.

CREATE OR REPLACE FUNCTION public.cashier_create_shop(
  p_name text,
  p_type text,
  p_owner_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_owner uuid;
  v_owner_status text;
  v_name text;
  v_type text;
  v_shop uuid;
  v_email text;
  v_phone text;
  -- record, not shop_types%ROWTYPE: %ROWTYPE is resolved when this function is CREATED, so on a database
  -- that has not run 1387 the whole migration would die at CREATE rather than at call. The registry is
  -- optional here; see the two guarded reads below.
  v_st record;
  -- Whether this database has 1387's registry at all. Every read of v_st is behind this flag, because an
  -- unassigned record cannot even be compared to NULL: touching it where the table is absent raises
  -- 55000 "record is not assigned yet" instead of falling back.
  v_has_st boolean := (to_regclass('public.shop_types') IS NOT NULL);
  v_hint text;
  v_bundle jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ACCOUNT_NOT_ACTIVE');
  END IF;

  -- 1444: whose shop this is. Null keeps today's behaviour for everyone except the platform owner,
  -- who must name the merchant; a named owner is honoured only for the platform owner, and only for a
  -- users row that exists and is active. Nothing here reads or writes an existing shop.
  IF p_owner_user_id IS NULL THEN
    IF public._is_owner_uid(v_uid) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'OWNER_REQUIRED');
    END IF;
    v_owner := v_uid;
  ELSE
    IF NOT public._is_owner_uid(v_uid) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'OWNER_NOT_PERMITTED');
    END IF;
    SELECT u.account_status INTO v_owner_status FROM public.users u WHERE u.id = p_owner_user_id;
    IF v_owner_status IS DISTINCT FROM 'active' THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'OWNER_NOT_FOUND');
    END IF;
    v_owner := p_owner_user_id;
  END IF;

  v_name := btrim(COALESCE(p_name, ''));
  IF length(v_name) < 2 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NAME_REQUIRED');
  END IF;
  v_name := left(v_name, 80);

  -- The registry is the whitelist now. An unknown spelling is refused
  -- as UNKNOWN_SHOP_TYPE and, when it differs from a real key only by
  -- case, the hint names that key ('petshop' -> 'petShop'): a client
  -- typo surfaces in words, it never stores 'general' and it is never
  -- silently corrected. A known simple-service type keeps 1381's
  -- TYPE_NOT_CASHIER. Those two refusals stay first; the replay below
  -- runs before the SHOP_TYPE_INACTIVE refusal, because deactivation
  -- stops new shops only - an owner who already has a shop and
  -- retries after their type was deactivated gets their shop back
  -- (1381's retry-after-lost-answer contract), never a refusal.
  v_type := btrim(COALESCE(p_type, ''));
  -- 1387 owns public.shop_types. Where it exists, the registry is the authority and an unknown key is
  -- UNKNOWN_SHOP_TYPE - the guard is for an ABSENT TABLE, never for an absent row. Where it does not exist
  -- (production today: 1387 is one of the 31 held chain files), the type is validated exactly as 1381
  -- validated it, against merchants_type_check, and no bundle is returned. Note what this does NOT give:
  -- production has no UNKNOWN_SHOP_TYPE refusal today, and this file does not add one - the day the pharmacy
  -- block lands and the registry arrives, that refusal starts applying with no further change to this file.
  IF v_has_st THEN
    SELECT * INTO v_st FROM public.shop_types st WHERE st.key = v_type;
    IF NOT FOUND THEN
      SELECT st.key INTO v_hint FROM public.shop_types st
       WHERE lower(st.key) = lower(v_type)
       ORDER BY st.key
       LIMIT 1;
      RETURN jsonb_build_object('ok', false, 'reason', 'UNKNOWN_SHOP_TYPE',
                                'did_you_mean', v_hint);
    END IF;
    IF v_st.surface <> 'cashier' THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'TYPE_NOT_CASHIER');
    END IF;
    v_bundle := jsonb_build_object(
      'key', v_st.key, 'surface', v_st.surface,
      'name_ar', v_st.name_ar, 'name_en', v_st.name_en,
      'icon_name', v_st.icon_name, 'color_code', v_st.color_code,
      'gate_kind', v_st.gate_kind,
      'default_unit_kinds', v_st.default_unit_kinds,
      'preset_key', v_st.preset_key,
      'pos_known_units', v_st.pos_known_units,
      'customer_visible', v_st.customer_visible);
  ELSE
    -- No registry on this database: no whitelist refusal and no bundle, which is exactly what 1381 did.
    -- merchants_type_check still validates the type at INSERT, so a bad type still fails loudly.
    v_bundle := NULL;
  END IF;

  -- One cashier shop per account. The lock makes two concurrent taps (or a
  -- retry after a lost answer) return the same row instead of two shops.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_shop:' || v_owner::text)::bigint);
  -- _cashier_grant() serializes on the per-user license key, not on this one, so
  -- a payment and a creation for the same account could each read before the
  -- other committed: the grant's merchant loop would see no shop, this insert's
  -- license trigger would see no active user license, and both would commit with
  -- the shop unlicensed and LICENSE_REQUIRED forever after. Take that key too,
  -- always after the shop key, so the two paths run in one order. The grant never
  -- takes the shop key, so this order cannot deadlock.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_user_lic:' || v_owner::text)::bigint);
  SELECT m.id INTO v_shop
    FROM public.merchants m
   WHERE m.owner_user_id = v_owner
   ORDER BY m.created_at
   LIMIT 1;
  IF FOUND THEN
    -- A replay answers with the bundle of the type the shop actually
    -- carries, which may differ from the type the retry sent.
    IF v_has_st THEN
      SELECT * INTO v_st FROM public.shop_types st
       WHERE st.key = (SELECT m.type FROM public.merchants m WHERE m.id = v_shop);
      IF FOUND THEN
        v_bundle := jsonb_build_object(
          'key', v_st.key, 'surface', v_st.surface,
          'name_ar', v_st.name_ar, 'name_en', v_st.name_en,
          'icon_name', v_st.icon_name, 'color_code', v_st.color_code,
          'gate_kind', v_st.gate_kind,
          'default_unit_kinds', v_st.default_unit_kinds,
          'preset_key', v_st.preset_key,
          'pos_known_units', v_st.pos_known_units,
          'customer_visible', v_st.customer_visible);
      END IF;
    END IF;
    RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', false,
                              'owner_user_id', v_owner, 'shop_type', v_bundle);
  END IF;

  -- No shop to replay: only now does deactivation refuse, so it
  -- stops genuinely new shops and never strands a running one.
  -- v_st still holds the requested type here (the replay branch
  -- above returns before reaching this line) - but only where the registry
  -- exists. Without it there is no active flag to consult and no refusal:
  -- that is 1381's behaviour, and merchants_type_check still validates the type.
  IF v_has_st THEN
    -- Nested, not "v_has_st AND NOT v_st.is_active": the planner may evaluate both sides of an AND in any
    -- order, so the flat form still dereferences an unassigned record and dies 55000.
    IF NOT v_st.is_active THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'SHOP_TYPE_INACTIVE');
    END IF;
  END IF;

  SELECT u.email, u.phone INTO v_email, v_phone FROM public.users u WHERE u.id = v_owner;

  INSERT INTO public.merchants (owner_user_id, name, type, status, is_open, email, phone)
  VALUES (v_owner, v_name, v_type, 'pending', false, v_email, v_phone)
  RETURNING id INTO v_shop;

  -- Same label cashier_register_account() writes, so the account is a cashier
  -- account whichever call comes first.
  INSERT INTO public.cashier_accounts (user_id) VALUES (v_uid) ON CONFLICT DO NOTHING;

  RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', true,
                            'owner_user_id', v_owner, 'shop_type', v_bundle);
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_create_shop(text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_create_shop(text, text, uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.cashier_create_shop_with_type_request(
  p_name text,
  p_requested_type text,
  p_owner_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_owner uuid;
  v_owner_status text;
  v_name text;
  v_requested text;
  v_shop uuid;
  v_req uuid;
  v_created boolean := false;
  v_email text;
  v_phone text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ACCOUNT_NOT_ACTIVE');
  END IF;

  -- 1444: whose shop this is. Null keeps today's behaviour for everyone except the platform owner,
  -- who must name the merchant; a named owner is honoured only for the platform owner, and only for a
  -- users row that exists and is active. Nothing here reads or writes an existing shop.
  IF p_owner_user_id IS NULL THEN
    IF public._is_owner_uid(v_uid) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'OWNER_REQUIRED');
    END IF;
    v_owner := v_uid;
  ELSE
    IF NOT public._is_owner_uid(v_uid) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'OWNER_NOT_PERMITTED');
    END IF;
    SELECT u.account_status INTO v_owner_status FROM public.users u WHERE u.id = p_owner_user_id;
    IF v_owner_status IS DISTINCT FROM 'active' THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'OWNER_NOT_FOUND');
    END IF;
    v_owner := p_owner_user_id;
  END IF;

  v_name := btrim(COALESCE(p_name, ''));
  IF length(v_name) < 2 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'NAME_REQUIRED');
  END IF;
  v_name := left(v_name, 80);

  v_requested := btrim(COALESCE(p_requested_type, ''));
  IF length(v_requested) < 2 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'REQUESTED_TYPE_REQUIRED');
  END IF;
  v_requested := left(v_requested, 80);

  -- Same lock pair, same order as cashier_create_shop: the two creation
  -- paths serialize against each other and against _cashier_grant().
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_shop:' || v_owner::text)::bigint);
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_user_lic:' || v_owner::text)::bigint);
  SELECT m.id INTO v_shop
    FROM public.merchants m
   WHERE m.owner_user_id = v_owner
   ORDER BY m.created_at
   LIMIT 1;
  IF NOT FOUND THEN
    SELECT u.email, u.phone INTO v_email, v_phone FROM public.users u WHERE u.id = v_owner;

    -- 'general' is a cashier type: the shop sells and passes the staff
    -- gates while its real type waits for the admin. Storing the written
    -- activity as the type is not an option - merchants_type_check does
    -- not know it - and 'other' would strand the shop at the staff gates.
    INSERT INTO public.merchants (owner_user_id, name, type, status, is_open, email, phone)
    VALUES (v_owner, v_name, 'general', 'pending', false, v_email, v_phone)
    RETURNING id INTO v_shop;
    v_created := true;

    INSERT INTO public.cashier_accounts (user_id) VALUES (v_uid) ON CONFLICT DO NOTHING;
  END IF;

  -- Idempotent: a retry after a lost answer returns the pending request
  -- already before the admin, whatever text the retry carried.
  SELECT r.id INTO v_req
    FROM public.shop_type_requests r
   WHERE r.merchant_id = v_shop AND r.status = 'pending';
  IF NOT FOUND THEN
    INSERT INTO public.shop_type_requests (user_id, merchant_id, requested_name)
    VALUES (v_uid, v_shop, v_requested)
    RETURNING id INTO v_req;
  END IF;

  RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', v_created,
                            'owner_user_id', v_owner,
                            'type_request_id', v_req, 'type_request_status', 'pending');
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_create_shop_with_type_request(text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_create_shop_with_type_request(text, text, uuid) TO authenticated;

-- ─── 2. the two-argument doors delegate, so there is one implementation ────────────────────────────────
CREATE OR REPLACE FUNCTION public.cashier_create_shop(p_name text, p_type text DEFAULT 'general'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 1444: the shipped cashier calls this signature, which carries no owner. It lands on the three-argument
  -- implementation with a null owner: every caller keeps today's behaviour, and the platform owner is refused
  -- there (OWNER_REQUIRED) instead of acquiring the shop.
  RETURN public.cashier_create_shop(p_name, p_type, NULL::uuid);
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_create_shop(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_create_shop(text, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.cashier_create_shop_with_type_request(p_name text, p_requested_type text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- 1444: same rule on the type-request door.
  RETURN public.cashier_create_shop_with_type_request(p_name, p_requested_type, NULL::uuid);
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_create_shop_with_type_request(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_create_shop_with_type_request(text, text) TO authenticated;


-- ─── 3. postchecks: the shape is what the header says it is ────────────────────────────────────────────
DO $post$
DECLARE
  v_shop3 text := 'public.cashier_create_shop(text,text,uuid)';
  v_shop2 text := 'public.cashier_create_shop(text,text)';
  v_req3  text := 'public.cashier_create_shop_with_type_request(text,text,uuid)';
  v_req2  text := 'public.cashier_create_shop_with_type_request(text,text)';
BEGIN
  IF to_regprocedure(v_shop3) IS NULL OR to_regprocedure(v_req3) IS NULL THEN
    RAISE EXCEPTION '1444 postcheck: the three-argument implementations are missing';
  END IF;
  IF to_regprocedure(v_shop2) IS NULL OR to_regprocedure(v_req2) IS NULL THEN
    RAISE EXCEPTION '1444 postcheck: a two-argument door was dropped, which breaks the shipped cashier';
  END IF;

  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_shop3::regprocedure)
     OR NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_req3::regprocedure)
     OR NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_shop2::regprocedure)
     OR NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_req2::regprocedure) THEN
    RAISE EXCEPTION '1444 postcheck: a creation door is not SECURITY DEFINER';
  END IF;

  IF has_function_privilege('anon', v_shop3, 'EXECUTE') OR has_function_privilege('anon', v_req3, 'EXECUTE')
     OR has_function_privilege('anon', v_shop2, 'EXECUTE') OR has_function_privilege('anon', v_req2, 'EXECUTE') THEN
    RAISE EXCEPTION '1444 postcheck: anon can execute a creation door';
  END IF;
  IF NOT has_function_privilege('authenticated', v_shop3, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_req3, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_shop2, 'EXECUTE')
     OR NOT has_function_privilege('authenticated', v_req2, 'EXECUTE') THEN
    RAISE EXCEPTION '1444 postcheck: authenticated cannot execute a creation door';
  END IF;

  -- The refusals must be IN the implementation, not only in the header prose.
  IF position('OWNER_REQUIRED' IN (SELECT prosrc FROM pg_proc WHERE oid = v_shop3::regprocedure)) = 0
     OR position('OWNER_NOT_PERMITTED' IN (SELECT prosrc FROM pg_proc WHERE oid = v_shop3::regprocedure)) = 0
     OR position('OWNER_NOT_FOUND' IN (SELECT prosrc FROM pg_proc WHERE oid = v_shop3::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1444 postcheck: cashier_create_shop does not carry the owner refusals';
  END IF;
  IF position('OWNER_REQUIRED' IN (SELECT prosrc FROM pg_proc WHERE oid = v_req3::regprocedure)) = 0
     OR position('OWNER_NOT_PERMITTED' IN (SELECT prosrc FROM pg_proc WHERE oid = v_req3::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1444 postcheck: cashier_create_shop_with_type_request does not carry the owner refusals';
  END IF;

  -- The owner, not the operator, is what the insert and the lookup use. A body that still keys on auth.uid()
  -- for those two would pass every check above and leak exactly the same money.
  IF position('WHERE m.owner_user_id = v_owner' IN (SELECT prosrc FROM pg_proc WHERE oid = v_shop3::regprocedure)) = 0
     OR position('VALUES (v_owner,' IN (SELECT prosrc FROM pg_proc WHERE oid = v_shop3::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1444 postcheck: cashier_create_shop still keys the shop on the operator';
  END IF;
  IF position('WHERE m.owner_user_id = v_owner' IN (SELECT prosrc FROM pg_proc WHERE oid = v_req3::regprocedure)) = 0
     OR position('VALUES (v_owner,' IN (SELECT prosrc FROM pg_proc WHERE oid = v_req3::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1444 postcheck: cashier_create_shop_with_type_request still keys the shop on the operator';
  END IF;

  -- The two-argument doors must be wrappers, not the old bodies.
  IF position('NULL::uuid' IN (SELECT prosrc FROM pg_proc WHERE oid = v_shop2::regprocedure)) = 0
     OR position('NULL::uuid' IN (SELECT prosrc FROM pg_proc WHERE oid = v_req2::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1444 postcheck: a two-argument door is not delegating';
  END IF;
END $post$;
