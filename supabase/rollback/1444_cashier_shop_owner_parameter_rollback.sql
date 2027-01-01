-- 1444 rollback: restore both creation doors to their pre-images and drop the three-argument implementations.
--
-- The pre-images are copied verbatim from the tree at this migration's base: cashier_create_shop from
-- 1387_shop_types_registry.sql (the registry validation is the live behaviour) and
-- cashier_create_shop_with_type_request from 1381_shop_types_alignment.sql (nothing has rewritten it since).
-- Rolling back therefore restores the defect as well: a shop created through the cashier belongs to whoever
-- pressed the button again. That is what a rollback of this file means, and it is written here so nobody
-- discovers it after the fact.
--
-- No BEGIN;/COMMIT; (the applier wraps the batch).

DROP FUNCTION IF EXISTS public.cashier_create_shop(text, text, uuid);
DROP FUNCTION IF EXISTS public.cashier_create_shop_with_type_request(text, text, uuid);

CREATE OR REPLACE FUNCTION public.cashier_create_shop(p_name text, p_type text DEFAULT 'general'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
  v_type text;
  v_shop uuid;
  v_email text;
  v_phone text;
  v_st public.shop_types%ROWTYPE;
  v_hint text;
  v_bundle jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id = v_uid AND u.account_status = 'active') THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ACCOUNT_NOT_ACTIVE');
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

  -- One cashier shop per account. The lock makes two concurrent taps (or a
  -- retry after a lost answer) return the same row instead of two shops.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_shop:' || v_uid::text)::bigint);
  -- _cashier_grant() serializes on the per-user license key, not on this one, so
  -- a payment and a creation for the same account could each read before the
  -- other committed: the grant's merchant loop would see no shop, this insert's
  -- license trigger would see no active user license, and both would commit with
  -- the shop unlicensed and LICENSE_REQUIRED forever after. Take that key too,
  -- always after the shop key, so the two paths run in one order. The grant never
  -- takes the shop key, so this order cannot deadlock.
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_user_lic:' || v_uid::text)::bigint);
  SELECT m.id INTO v_shop
    FROM public.merchants m
   WHERE m.owner_user_id = v_uid
   ORDER BY m.created_at
   LIMIT 1;
  IF FOUND THEN
    -- A replay answers with the bundle of the type the shop actually
    -- carries, which may differ from the type the retry sent.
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
    RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', false,
                              'shop_type', v_bundle);
  END IF;

  -- No shop to replay: only now does deactivation refuse, so it
  -- stops genuinely new shops and never strands a running one.
  -- v_st still holds the requested type here (the replay branch
  -- above returns before reaching this line).
  IF NOT v_st.is_active THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SHOP_TYPE_INACTIVE');
  END IF;

  SELECT u.email, u.phone INTO v_email, v_phone FROM public.users u WHERE u.id = v_uid;

  INSERT INTO public.merchants (owner_user_id, name, type, status, is_open, email, phone)
  VALUES (v_uid, v_name, v_type, 'pending', false, v_email, v_phone)
  RETURNING id INTO v_shop;

  -- Same label cashier_register_account() writes, so the account is a cashier
  -- account whichever call comes first.
  INSERT INTO public.cashier_accounts (user_id) VALUES (v_uid) ON CONFLICT DO NOTHING;

  RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', true,
                            'shop_type', v_bundle);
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
DECLARE
  v_uid uuid := auth.uid();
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
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_shop:' || v_uid::text)::bigint);
  PERFORM pg_catalog.pg_advisory_xact_lock(hashtext('cashier_user_lic:' || v_uid::text)::bigint);
  SELECT m.id INTO v_shop
    FROM public.merchants m
   WHERE m.owner_user_id = v_uid
   ORDER BY m.created_at
   LIMIT 1;
  IF NOT FOUND THEN
    SELECT u.email, u.phone INTO v_email, v_phone FROM public.users u WHERE u.id = v_uid;

    -- 'general' is a cashier type: the shop sells and passes the staff
    -- gates while its real type waits for the admin. Storing the written
    -- activity as the type is not an option - merchants_type_check does
    -- not know it - and 'other' would strand the shop at the staff gates.
    INSERT INTO public.merchants (owner_user_id, name, type, status, is_open, email, phone)
    VALUES (v_uid, v_name, 'general', 'pending', false, v_email, v_phone)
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
                            'type_request_id', v_req, 'type_request_status', 'pending');
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_create_shop_with_type_request(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_create_shop_with_type_request(text, text) TO authenticated;

-- The record, so the registry is not the only place that says this fix is gone: the registry row stays after a
-- rollback. Guarded for a database that predates the table, and an upsert because this file is written to
-- survive a second run.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('1444', 'cashier shop creation back to owner_user_id = auth.uid() on both doors')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
