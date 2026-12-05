-- 788: a delivery cannot be created without a recipient phone and a name.
--
-- Finding (simulation lab 2026-12-05, confirmed on prod): a fresh account is
-- created with full_name 'User' and no phone, nothing asks for one, and nothing
-- stops an order without one. A real order was placed by a phone-less user and
-- merchant_dispatch_order_driver built the ride with recipient_phone NULL and
-- recipient_name 'User'. On prod 24 of 37 users have no phone and 30 of 34
-- delivery rides carry a null recipient_phone, so a captain routinely reaches a
-- door with nobody to call.
--
-- Owner rule (main, 2026-12-05): a delivery order cannot be created without a
-- recipient phone and a name.
--
-- What this file does
--   1. orders.recipient_name / orders.recipient_phone: the contact belongs to
--      the DELIVERY, not to the account. users.phone carries a UNIQUE index on
--      the normalized number (388), so a number shared by a family cannot be
--      written onto two accounts by design. A per-delivery number keeps the
--      captain reachable without breaking that binding, and it covers the
--      ordinary village case of ordering for a neighbour or a parent.
--   2. create_order takes p_recipient_name / p_recipient_phone. Resolution is
--      explicit: what the customer typed, else the profile phone, else the
--      contact phone collected at sign-up (472). The number is normalized with
--      _normalize_egypt_phone and must be an Egyptian mobile, otherwise
--      RECIPIENT_PHONE_REQUIRED. The name must be present and must not be the
--      'User' placeholder, otherwise RECIPIENT_NAME_REQUIRED. Both are raised as
--      plain codes (P0001) so the customer app maps them to Arabic.
--   3. merchant_dispatch_order_driver puts the order's recipient on the ride,
--      falling back to the customer profile for orders created before 788.
--   4. request_delivery and request_courier_delivery (the direct-delivery
--      paths, where the rider is the recipient) refuse with the same code when
--      the caller has no usable contact.
--   5. The 10-arg create_order is dropped and a 12-arg one takes its place:
--      PostgREST must never see two overloads. Named-argument calls that send
--      only the old ten still resolve, because the new parameters are
--      defaulted, so published builds keep working.
--
-- Existing rows are untouched: no phone is invented and no historical ride is
-- rewritten. A phone-less account is asked for a number at its next checkout,
-- prefilled from the contact phone it already gave at sign-up.
--
-- Apply order: after 673 (the 10-arg create_order is its shape), 672 (its
-- platform reach fallback is preserved by the anchor patch below) and 613/617
-- (the dispatch function this file re-points). No top-level BEGIN/COMMIT: the
-- applier wraps the batch.
--
-- Rollback: supabase/rollback/788_delivery_recipient_contact_rollback.sql

-- ─── 1. the contact lives on the order ───────────────────────────────────
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS recipient_name text;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS recipient_phone text;

-- ─── 2. one place that answers "can this caller be reached at the door?" ──
CREATE OR REPLACE FUNCTION public.delivery_contact_reason(p_user_id uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_name text;
  v_phone text;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN 'RECIPIENT_PHONE_REQUIRED';
  END IF;
  SELECT u.full_name,
         COALESCE(NULLIF(btrim(u.phone), ''), NULLIF(btrim(u.contact_phone), ''))
    INTO v_name, v_phone
    FROM public.users u
   WHERE u.id = p_user_id;
  IF NOT FOUND THEN
    RETURN 'RECIPIENT_PHONE_REQUIRED';
  END IF;
  IF public._normalize_egypt_phone(v_phone) !~ '^\+201[0-9]{9}$' THEN
    RETURN 'RECIPIENT_PHONE_REQUIRED';
  END IF;
  IF v_name IS NULL OR btrim(v_name) = '' OR lower(btrim(v_name)) = 'user' THEN
    RETURN 'RECIPIENT_NAME_REQUIRED';
  END IF;
  RETURN NULL;
END
$fn$;
REVOKE ALL ON FUNCTION public.delivery_contact_reason(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_contact_reason(uuid) TO authenticated, service_role;

-- ─── 3. create_order: the recipient is a parameter, and it is required ────
DO $apply$
DECLARE
  v_oid10 oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)');
  v_oid12 oid := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)');
  v_def   text;
  v_new   text;
  v_hits  int;
  v_sig_old text := 'p_checkout_group_id uuid DEFAULT NULL::uuid)';
  v_sig_new text := 'p_checkout_group_id uuid DEFAULT NULL::uuid, p_recipient_name text DEFAULT NULL::text, p_recipient_phone text DEFAULT NULL::text)';
  v_decl_anchor text := E'  v_credit numeric := 0;\n';
  v_decl_add text := E'  v_recipient_name text;\n  v_recipient_phone text;\n';
  v_guard_anchor text := E'  select * into v_merchant from public.merchants where id = p_merchant_id;\n';
  v_cols_old text := E'      stock_decremented, checkout_group_id\n    ) values (';
  v_cols_new text := E'      stock_decremented, checkout_group_id, recipient_name, recipient_phone\n    ) values (';
  v_vals_old text := E'      v_stock_touched, p_checkout_group_id\n    )\n    returning id into v_order_id;';
  v_vals_new text := E'      v_stock_touched, p_checkout_group_id, v_recipient_name, v_recipient_phone\n    )\n    returning id into v_order_id;';
  v_guard text;
BEGIN
  IF v_oid12 IS NOT NULL AND v_oid10 IS NULL THEN
    RAISE NOTICE '788: already applied';
    RETURN;
  END IF;
  IF v_oid10 IS NULL THEN
    RAISE EXCEPTION '788 A0: create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) missing';
  END IF;

  v_guard := E'  -- 788: a delivery needs a reachable recipient. The typed value wins,\n'
          || E'  -- then the profile phone, then the contact phone collected at sign-up (472).\n'
          || E'  select coalesce(nullif(btrim(p_recipient_name), \'\'), nullif(btrim(u.full_name), \'\')),\n'
          || E'         coalesce(nullif(btrim(p_recipient_phone), \'\'), nullif(btrim(u.phone), \'\'), nullif(btrim(u.contact_phone), \'\'))\n'
          || E'    into v_recipient_name, v_recipient_phone\n'
          || E'    from public.users u\n'
          || E'   where u.id = v_uid;\n'
          || E'  v_recipient_phone := public._normalize_egypt_phone(v_recipient_phone);\n'
          || E'  if v_recipient_phone !~ \'^\\+201[0-9]{9}$\' then\n'
          || E'    raise exception \'RECIPIENT_PHONE_REQUIRED\';\n'
          || E'  end if;\n'
          || E'  if v_recipient_name is null or lower(v_recipient_name) = \'user\' then\n'
          || E'    raise exception \'RECIPIENT_NAME_REQUIRED\';\n'
          || E'  end if;\n';

  v_def := pg_get_functiondef(v_oid10);
  IF position('788: a delivery needs a reachable recipient' in v_def) > 0 THEN
    RAISE EXCEPTION '788: the 10-arg create_order already carries the recipient guard';
  END IF;
  -- exact-count anchors: the body must be the shape this file patches
  v_hits := (length(v_def) - length(replace(v_def, v_sig_old, ''))) / length(v_sig_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 A0: create_order signature anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_decl_anchor, ''))) / length(v_decl_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 A0: create_order declare anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_guard_anchor, ''))) / length(v_guard_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 A0: create_order merchant-lookup anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_cols_old, ''))) / length(v_cols_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 A0: create_order insert-columns anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_vals_old, ''))) / length(v_vals_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 A0: create_order insert-values anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;

  v_new := replace(v_def, v_sig_old, v_sig_new);
  v_new := replace(v_new, v_decl_anchor, v_decl_anchor || v_decl_add);
  v_new := replace(v_new, v_guard_anchor, v_guard || v_guard_anchor);
  v_new := replace(v_new, v_cols_old, v_cols_new);
  v_new := replace(v_new, v_vals_old, v_vals_new);
  IF v_new = v_def THEN
    RAISE EXCEPTION '788: create_order body was not changed';
  END IF;

  -- One function, one signature: the 10-arg goes away so PostgREST can never
  -- see two overloads. Grants do not survive a DROP, so they are re-set here.
  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)';
  EXECUTE v_new;
  REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text) TO authenticated;

  -- ─── postchecks ────────────────────────────────────────────────────────
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '788: the 10-arg create_order survived the drop';
  END IF;
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '788: the 12-arg create_order was not created';
  END IF;
  v_def := pg_get_functiondef('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)'::regprocedure);
  IF position('RECIPIENT_PHONE_REQUIRED' in v_def) = 0
     OR position('RECIPIENT_NAME_REQUIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '788: create_order lost the recipient guard';
  END IF;
  IF position('recipient_name, recipient_phone' in v_def) = 0 THEN
    RAISE EXCEPTION '788: create_order does not store the recipient on the order';
  END IF;
  -- the earlier rules must still be there
  IF position('672: platform-wide fallback' in v_def) = 0
     OR position('DELIVERY_OUT_OF_ZONE' in v_def) = 0 THEN
    RAISE EXCEPTION '788: create_order lost the 672 reach gate';
  END IF;
  IF position('checkout_group_id' in v_def) = 0
     OR position('INVALID_IDEMPOTENCY_KEY' in v_def) = 0 THEN
    RAISE EXCEPTION '788: create_order lost the 673 group / 566 key guards';
  END IF;
  IF NOT has_function_privilege('authenticated',
        'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '788: authenticated lost EXECUTE on create_order';
  END IF;
  IF has_function_privilege('anon',
        'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '788: create_order is executable by anon';
  END IF;
END
$apply$;

-- ─── 4. dispatch: the ride carries the order's recipient ─────────────────
DO $apply$
DECLARE
  v_oid oid := to_regprocedure('public.merchant_dispatch_order_driver(uuid)');
  v_def text;
  v_new text;
  v_hits int;
  v_old text := E'      v_customer.full_name,\n      v_customer.phone,\n';
  v_rep text;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '788 A0: merchant_dispatch_order_driver(uuid) missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('788: the recipient on the order wins' in v_def) > 0 THEN
    RAISE NOTICE '788: dispatch already patched';
    RETURN;
  END IF;
  v_rep := E'      -- 788: the recipient on the order wins; the profile is the fallback\n'
        || E'      -- for orders created before this migration.\n'
        || E'      coalesce(nullif(btrim(v_order.recipient_name), \'\'), v_customer.full_name),\n'
        || E'      coalesce(nullif(btrim(v_order.recipient_phone), \'\'), v_customer.phone),\n';
  v_hits := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '788 A0: dispatch recipient anchor appears % times (expected 1) - body drifted', v_hits;
  END IF;
  v_new := replace(v_def, v_old, v_rep);
  IF v_new = v_def THEN
    RAISE EXCEPTION '788: dispatch body was not changed';
  END IF;
  EXECUTE v_new;
  v_def := pg_get_functiondef(v_oid);
  IF position('788: the recipient on the order wins' in v_def) = 0 THEN
    RAISE EXCEPTION '788: dispatch lost the order recipient';
  END IF;
  IF position('order_id' in v_def) = 0 THEN
    RAISE EXCEPTION '788: dispatch lost its order link';
  END IF;
END
$apply$;

-- ─── 5. the direct-delivery RPCs: the rider is the recipient ─────────────
DO $apply$
DECLARE
  v_sigs text[] := ARRAY[
    'public.request_delivery(numeric,numeric,text,numeric,numeric,text,text,numeric,text,text,text,boolean,text)',
    'public.request_courier_delivery(numeric,numeric,text,numeric,numeric,text,text,text,text)'
  ];
  v_sig text;
  v_oid oid;
  v_def text;
  v_new text;
  v_hits int;
  v_old text := E'  IF v_uid IS NULL THEN\n    RETURN jsonb_build_object(\'ok\', false, \'reason\', \'UNAUTHENTICATED\');\n  END IF;\n';
  v_add text := E'  -- 788: these paths deliver to the rider, so the rider must be reachable.\n'
             || E'  IF public.delivery_contact_reason(v_uid) IS NOT NULL THEN\n'
             || E'    RETURN jsonb_build_object(\'ok\', false, \'reason\', public.delivery_contact_reason(v_uid));\n'
             || E'  END IF;\n';
BEGIN
  FOREACH v_sig IN ARRAY v_sigs LOOP
    v_oid := to_regprocedure(v_sig);
    IF v_oid IS NULL THEN
      RAISE EXCEPTION '788 A0: % missing', v_sig;
    END IF;
    v_def := pg_get_functiondef(v_oid);
    IF position('788: these paths deliver to the rider' in v_def) > 0 THEN
      RAISE NOTICE '788: % already patched', v_sig;
      CONTINUE;
    END IF;
    v_hits := (length(v_def) - length(replace(v_def, v_old, ''))) / length(v_old);
    IF v_hits <> 1 THEN
      RAISE EXCEPTION '788 A0: % unauthenticated anchor appears % times (expected 1) - body drifted', v_sig, v_hits;
    END IF;
    v_new := replace(v_def, v_old, v_old || v_add);
    EXECUTE v_new;
    v_def := pg_get_functiondef(v_oid);
    IF position('788: these paths deliver to the rider' in v_def) = 0 THEN
      RAISE EXCEPTION '788: % lost the recipient guard', v_sig;
    END IF;
  END LOOP;
END
$apply$;

NOTIFY pgrst, 'reload schema';
