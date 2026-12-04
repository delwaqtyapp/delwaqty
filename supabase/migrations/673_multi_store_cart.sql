-- 673: multi-store cart, phase 1 (server). Owner decision 2026-12-03
-- (owner WhatsApp 21:51):
-- delivery-type merchants can share one checkout; every store after the
-- first adds a flat +5 EGP to its delivery fee, computed HERE (the client
-- is never trusted with money). One order per store (existing dispatch,
-- coupons, settlements and merchant dashboards keep working per order).
-- Shipping merchants (fulfillment_type 'shipping', e.g. stores that ship
-- to governorates) can never be mixed: the server rejects MIXED_FULFILLMENT
-- even if a buggy client asks. Gated by the platform flag
-- multi_store_cart (platform_settings.feature_flags, default OFF until the
-- owner flips it after the trial build).
--
-- A. merchants.fulfillment_type ('delivery' default, zero change for
--    existing merchants) + ShowMasr backfill as the known shipping store.
-- B. merchants_public exposes fulfillment_type so the customer app can
--    tell mixable stores apart (the live view carries 22 columns incl.
--    busy_until; append-only: 22 -> 23).
-- B2. merchants_guard_sensitive_fields now also blocks direct client
--     writes to fulfillment_type (security review 2026-12-03: a merchant
--     owner could otherwise make a shipping store mixable).
-- C. orders.checkout_group_id links the orders of one multi-store checkout.
-- D. create_order: the 9-arg signature is DROPPED and a single 10-arg
--    function (adds p_checkout_group_id uuid DEFAULT NULL) takes over -
--    one function, so no PostgREST overload ambiguity, and existing
--    9-param named-arg calls match through the default. The body is
--    rebuilt by anchored surgery on the post-672 body, accepting either
--    known pre-image (the live pin len 12798 / md5 4518feb3... per the
--    migrations keeper, or the fresh-chain replay body), so
--    550/566/617/623/672 survive byte-identical; any drift aborts
--    BEFORE any change. EXECUTE goes to authenticated only (PUBLIC/anon
--    keep nothing).
--
-- Rollback: supabase/rollback/673_multi_store_cart_rollback.sql.
-- Security reviewer GO is required before this is applied to prod.

ALTER TABLE public.merchants
  ADD COLUMN IF NOT EXISTS fulfillment_type text NOT NULL DEFAULT 'delivery';
ALTER TABLE public.merchants
  DROP CONSTRAINT IF EXISTS merchants_fulfillment_type_check;
ALTER TABLE public.merchants
  ADD CONSTRAINT merchants_fulfillment_type_check
  CHECK (fulfillment_type IN ('delivery', 'shipping'));
COMMENT ON COLUMN public.merchants.fulfillment_type IS
  '673: delivery = local delivery store (multi-store cart eligible); shipping = ships to governorates, never mixes in one cart.';

-- Security review + migrations keeper 2026-12-03: the live view has 22
-- columns, the 22nd being the 526 expression
-- CASE WHEN busy_until > now() THEN busy_until END (so an expired busy mark
-- reads NULL); appending fulfillment_type after it keeps CREATE OR REPLACE
-- from failing with 42P16. Live definition copied exactly (Management API
-- 2026-12-03). Options stay exactly (security_barrier = true);
-- ACL: anon read, authenticated read, service_role all.
-- Drift gate: only replace against the pinned live definition
-- (md5 measured via Management API 2026-12-03; the fresh-chain replay
-- yields the same viewdef, same pg major 17). Idempotent: once
-- fulfillment_type is in, the replace is a no-op and the check is skipped.
DO $viewgate$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.merchants_public'::regclass
                    AND attname = 'fulfillment_type' AND NOT attisdropped)
     AND md5(pg_get_viewdef('public.merchants_public'::regclass, true))
         IS DISTINCT FROM '6b79b9f58a38006937914fd48bef079a' THEN
    RAISE EXCEPTION '673 abort: merchants_public drifted from the pinned live definition; re-pin with the migrations keeper';
  END IF;
END
$viewgate$;
CREATE OR REPLACE VIEW public.merchants_public
WITH (security_barrier = true) AS
SELECT id, name, type, status, description, logo_url, cover_url, phone,
       address, latitude, longitude, rating, total_reviews, total_orders,
       delivery_fee, min_order, delivery_time_min, is_featured, is_open,
       created_at, updated_at,
       CASE WHEN busy_until > now() THEN busy_until ELSE NULL::timestamp with time zone END AS busy_until,
       fulfillment_type
  FROM public.merchants
 WHERE status = 'active';
GRANT SELECT ON public.merchants_public TO anon, authenticated;
GRANT ALL ON public.merchants_public TO service_role;

-- B2. fulfillment_type is admin-managed (security review 2026-12-03):
-- merchants_guard_sensitive_fields is a block list that lacked it, so a
-- merchant owner could UPDATE their own row and make a shipping store
-- mixable. 470 body verbatim plus the fulfillment_type check; SECURITY and
-- search_path unchanged. The admin RPC is SECURITY DEFINER, so it passes.
--
-- Drift gate (migrations keeper 2026-12-03): the CREATE OR REPLACE below is
-- only safe against the pinned 470 body. Live pin measured 2026-12-03 via
-- the Management API: md5(pg_get_functiondef) cf9197551e989bb1dce77702b846eb17
-- (len 2225). The fresh-chain replay yields the same functiondef md5: the
-- 470 file body is byte-identical to the live body apart from a historical
-- leading newline in live prosrc that pg_get_functiondef does not emit,
-- and both run pg 17. (md5(prosrc) differs between the chains for that
-- reason, so the pin is on the functiondef, not prosrc.)
-- The already-applied check comes FIRST: after a successful run the guard
-- carries the 673 arm, and a re-run must no-op, not abort as "drifted".
DO $guardgate$
DECLARE
  v_fdef text := pg_get_functiondef(
    'public.merchants_guard_sensitive_fields()'::regprocedure);
BEGIN
  IF position('fulfillment_type is managed by the admin RPCs' in v_fdef) > 0 THEN
    RETURN;
  END IF;
  IF md5(v_fdef) IS DISTINCT FROM 'cf9197551e989bb1dce77702b846eb17' THEN
    RAISE EXCEPTION '673 abort: merchants_guard_sensitive_fields drifted from the pinned 470 body (md5 %); re-pin with the migrations keeper', md5(v_fdef);
  END IF;
END
$guardgate$;
CREATE OR REPLACE FUNCTION public.merchants_guard_sensitive_fields()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if current_user in ('authenticated', 'anon') and not public.is_admin() then
    -- 470/id-created_at: identity and creation time are immutable for clients
    if NEW.id is distinct from OLD.id then
      raise exception 'id is immutable';
    end if;
    if NEW.created_at is distinct from OLD.created_at then
      raise exception 'created_at is immutable';
    end if;
    if NEW.owner_user_id is distinct from OLD.owner_user_id then
      raise exception 'owner_user_id is immutable';
    end if;
    if NEW.status is distinct from OLD.status then
      raise exception 'status is managed by the admin RPCs';
    end if;
    if NEW.rating is distinct from OLD.rating then
      raise exception 'rating is managed by the rating engine';
    end if;
    if NEW.total_reviews is distinct from OLD.total_reviews then
      raise exception 'total_reviews is managed by the rating engine';
    end if;
    if NEW.total_orders is distinct from OLD.total_orders then
      raise exception 'total_orders is managed by the order engine';
    end if;
    if NEW.delivery_fee is distinct from OLD.delivery_fee then
      raise exception 'delivery_fee is managed by the admin RPCs';
    end if;
    if NEW.min_order is distinct from OLD.min_order then
      raise exception 'min_order is managed by the admin RPCs';
    end if;
    if NEW.is_featured is distinct from OLD.is_featured then
      raise exception 'is_featured is managed by the admin RPCs';
    end if;
    if NEW.settlement_model is distinct from OLD.settlement_model then
      raise exception 'settlement_model is managed by the merchant_set_settlement_model RPC';
    end if;
    if NEW.delivery_time_min is distinct from OLD.delivery_time_min then
      raise exception 'delivery_time_min is managed by the admin RPCs';
    end if;
    if NEW.email is distinct from OLD.email then
      raise exception 'email is managed by the admin RPCs';
    end if;
    if NEW.type is distinct from OLD.type then
      raise exception 'type is managed by the admin RPCs';
    end if;
    -- 673: fulfillment_type decides which stores may share a cart.
    if NEW.fulfillment_type is distinct from OLD.fulfillment_type then
      raise exception 'fulfillment_type is managed by the admin RPCs';
    end if;
  end if;
  return NEW;
end;
$function$;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS checkout_group_id uuid;
CREATE INDEX IF NOT EXISTS idx_orders_checkout_group
  ON public.orders (checkout_group_id)
  WHERE checkout_group_id IS NOT NULL;
COMMENT ON COLUMN public.orders.checkout_group_id IS
  '673: links the per-store orders of one multi-store checkout; NULL for single-store orders.';

-- ─── D. create_order: 9-arg dropped, one 10-arg function takes over ───
DO $apply$
DECLARE
  v_oid9 oid;
  v_rows int;
  v_def text;
  v_prosrc text;
  v_new text;
  v_sig_old text := 'p_idempotency_key text DEFAULT NULL::text)';
  v_sig_new text := 'p_idempotency_key text DEFAULT NULL::text, p_checkout_group_id uuid DEFAULT NULL::uuid)';
  v_decl_anchor text := E'  v_credit numeric := 0;\n';
  v_decl_add text := E'  v_group_count int := 0;\n  v_group_oldest timestamptz;\n  v_group_has_shipping boolean;\n  v_group_has_merchant boolean;\n  v_group_foreign boolean;\n';
  v_fee_anchor text := E'  v_delivery_fee := coalesce(v_merchant.delivery_fee, 0);\n';
  v_cols_old text := E'      stock_decremented\n    ) values (';
  v_cols_new text := E'      stock_decremented, checkout_group_id\n    ) values (';
  v_vals_old text := E'      v_stock_touched\n    )\n    returning id into v_order_id;';
  v_vals_new text := E'      v_stock_touched, p_checkout_group_id\n    )\n    returning id into v_order_id;';
  -- The inserted block must stay BYTE-IDENTICAL to the copy in
  -- supabase/rollback/673_multi_store_cart_rollback.sql (the rollback
  -- anchors on it), so it carries no comments. What it is: the 673
  -- multi-store checkout (flag multi_store_cart). One order per store;
  -- p_checkout_group_id links the stores of one checkout. The server owns
  -- every rule: the flag, group ownership and freshness, one order per
  -- store per group, no shipping merchant anywhere in the group, and the
  -- +5 EGP surcharge on every store after the first (owner decision
  -- 2026-12-03, owner WhatsApp 21:51: +5 per extra store, not cumulative).
  -- The client never sends money amounts for this. The advisory lock
  -- serializes same-group checkouts (same pattern as the 395 idempotency
  -- lock) so two concurrent stores of one checkout cannot both read an
  -- empty group and both skip the +5 surcharge.
  v_block text := $b$  if p_checkout_group_id is not null then
    if not public.feature_enabled('multi_store_cart') then
      raise exception 'FEATURE_DISABLED';
    end if;
    perform pg_advisory_xact_lock(hashtext('checkout_group:' || p_checkout_group_id::text));
    if v_merchant.fulfillment_type is distinct from 'delivery' then
      raise exception 'MIXED_FULFILLMENT';
    end if;
    select count(*),
           min(o.created_at),
           coalesce(bool_or(m2.fulfillment_type is distinct from 'delivery'), false),
           coalesce(bool_or(o.merchant_id = p_merchant_id), false),
           coalesce(bool_or(o.user_id is distinct from v_uid), false)
      into v_group_count, v_group_oldest, v_group_has_shipping,
           v_group_has_merchant, v_group_foreign
      from public.orders o
      join public.merchants m2 on m2.id = o.merchant_id
     where o.checkout_group_id = p_checkout_group_id;
    if v_group_foreign then
      raise exception 'CHECKOUT_GROUP_FORBIDDEN';
    end if;
    if v_group_oldest is not null
       and v_group_oldest < now() - interval '30 minutes' then
      raise exception 'CHECKOUT_GROUP_EXPIRED';
    end if;
    if v_group_has_shipping then
      raise exception 'MIXED_FULFILLMENT';
    end if;
    if v_group_has_merchant then
      raise exception 'MERCHANT_ALREADY_IN_GROUP';
    end if;
    if v_group_count > 0 then
      v_delivery_fee := v_delivery_fee + 5;
    end if;
  end if;
$b$;
BEGIN
  -- Idempotency: the 10-arg exists only after this migration landed.
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)') IS NOT NULL THEN
    RAISE NOTICE '673: already applied';
    RETURN;
  END IF;

  -- Resolved only after the already-applied check: a ::regprocedure cast in
  -- DECLARE would throw 42883 on a re-run, where the 9-arg is already gone.
  v_oid9 := to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)');
  IF v_oid9 IS NULL THEN
    RAISE EXCEPTION '673 A0: the 9-arg create_order is missing';
  END IF;

  -- Known shipping store: ShowMasr (ships to governorates, almost no local
  -- delivery; the id is verified against live prod 2026-12-03: شومصر
  -- ShowMasr, active). Inside the idempotency guard so a re-run can never
  -- flip a store the owner set back. Other shipping stores are flipped by
  -- ops/admin as identified.
  UPDATE public.merchants
     SET fulfillment_type = 'shipping', updated_at = now()
   WHERE id = '4cedb976-9cf5-4802-88d5-a2b831179d3a';
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 AND NOT EXISTS (SELECT 1 FROM public.merchants) THEN
    -- The fresh-chain CI replay carries no merchant rows at all; the
    -- backfill is a prod-data fix and has nothing to land on there.
    RAISE NOTICE '673: no merchants in this environment (fresh chain) - ShowMasr backfill skipped';
  ELSIF v_rows <> 1 THEN
    RAISE EXCEPTION '673: ShowMasr backfill touched % rows, expected exactly 1', v_rows;
  ELSIF NOT EXISTS (SELECT 1 FROM public.merchants
                     WHERE id = '4cedb976-9cf5-4802-88d5-a2b831179d3a'
                       AND fulfillment_type = 'shipping') THEN
    RAISE EXCEPTION '673: ShowMasr does not read shipping after the backfill';
  END IF;

  SELECT p.prosrc INTO v_prosrc FROM pg_proc p WHERE p.oid = v_oid9;
  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION '673 A0: the 9-arg create_order is missing';
  END IF;
  -- Re-pin (migrations keeper): accept EITHER known post-672 body, like
  -- 623 did for wallet_pay -
  --   * the live pin:        len 12798, md5 4518feb3...
  --   * the fresh-chain replay body (CI): len 12797 or 12796 depending on
  --     the trailing-newline handling, md5 d45c33d4... / d749984c...
  -- Anything else means drift: abort BEFORE any change and re-pin.
  IF NOT (
       (length(v_prosrc) = 12798 AND md5(v_prosrc) LIKE '4518feb3%')
    OR (length(v_prosrc) = 12797 AND md5(v_prosrc) = 'd45c33d46f452cfe3890c65327283da7')
    OR (length(v_prosrc) = 12796 AND md5(v_prosrc) = 'd749984c68860a52941b03555a4f43c3')
  ) THEN
    RAISE EXCEPTION '673 A0: create_order prosrc is len %, md5 % - not a known post-672 body, re-pin', length(v_prosrc), md5(v_prosrc);
  END IF;
  IF position('INVALID_IDEMPOTENCY_KEY' in v_prosrc) = 0
     OR position('672: platform-wide fallback' in v_prosrc) = 0
     OR position('INSUFFICIENT_WALLET_BALANCE' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '673 A0: create_order lost a 566/623/672 marker - body drifted, re-pin';
  END IF;

  v_def := pg_get_functiondef(v_oid9);
  -- Every edit anchor exactly once, still before any change.
  IF (length(v_def) - length(replace(v_def, v_sig_old, ''))) / length(v_sig_old) <> 1 THEN
    RAISE EXCEPTION '673 A0: create_order signature anchor not unique - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_decl_anchor, ''))) / length(v_decl_anchor) <> 1 THEN
    RAISE EXCEPTION '673 A0: create_order declare anchor not unique - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_fee_anchor, ''))) / length(v_fee_anchor) <> 1 THEN
    RAISE EXCEPTION '673 A0: create_order fee anchor not unique - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_cols_old, ''))) / length(v_cols_old) <> 1 THEN
    RAISE EXCEPTION '673 A0: create_order insert-columns anchor not unique - body drifted, re-pin';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_vals_old, ''))) / length(v_vals_old) <> 1 THEN
    RAISE EXCEPTION '673 A0: create_order insert-values anchor not unique - body drifted, re-pin';
  END IF;

  v_new := replace(v_def, v_sig_old, v_sig_new);
  v_new := replace(v_new, v_decl_anchor, v_decl_anchor || v_decl_add);
  v_new := replace(v_new, v_fee_anchor, v_fee_anchor || E'\n' || v_block);
  v_new := replace(v_new, v_cols_old, v_cols_new);
  v_new := replace(v_new, v_vals_old, v_vals_new);

  -- One function, one signature: the 9-arg goes away so PostgREST can never
  -- see two overloads; 9-param named-arg calls match the defaulted
  -- p_checkout_group_id. Grants do not carry across the drop, so they are
  -- set explicitly right after.
  EXECUTE 'DROP FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)';
  EXECUTE v_new;

  REVOKE ALL ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid) TO authenticated;

  -- postchecks
  IF to_regprocedure('public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION '673: the 9-arg create_order survived the drop';
  END IF;
  SELECT p.prosrc INTO v_prosrc FROM pg_proc p
   WHERE p.oid = 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure;
  IF v_prosrc IS NULL THEN
    RAISE EXCEPTION '673: the 10-arg create_order was not created';
  END IF;
  IF position('checkout_group:' in v_prosrc) = 0
     OR position('checkout_group_id' in v_prosrc) = 0
     OR position('INVALID_IDEMPOTENCY_KEY' in v_prosrc) = 0
     OR position('672: platform-wide fallback' in v_prosrc) = 0
     OR position('INSUFFICIENT_WALLET_BALANCE' in v_prosrc) = 0 THEN
    RAISE EXCEPTION '673: the rebuilt create_order lost a block';
  END IF;
  IF has_function_privilege('anon', 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '673: anon can execute create_order';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.create_order(uuid,jsonb,text,numeric,numeric,text,text,text,text,uuid)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION '673: authenticated lost EXECUTE on create_order';
  END IF;
END
$apply$;

-- Client flag read: the customer app asks this one question to decide
-- whether the "add from another store" path shows. Narrow and anon-free,
-- same shape as auth_methods() (467); platform_settings itself stays
-- admin-only (564). The server still enforces the flag inside create_order
-- even if a client skips this check.
CREATE OR REPLACE FUNCTION public.multi_store_cart_enabled()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $flag$
  SELECT public.feature_enabled('multi_store_cart');
$flag$;
REVOKE ALL ON FUNCTION public.multi_store_cart_enabled() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.multi_store_cart_enabled() TO authenticated;

-- Owner decision 2026-12-03 (owner WhatsApp 21:51): the owner flips a store between delivery and
-- shipping himself from the admin merchant edit surface. A dedicated RPC
-- (not another parameter on admin_update_merchant_delivery_policy, whose
-- 5-arg signature the 592/652 permission tests pin). Same gates as 592:
-- MERCHANT_EDIT permission, region scope, audit row. The value set matches
-- merchants_fulfillment_type_check.
CREATE OR REPLACE FUNCTION public.admin_set_merchant_fulfillment_type(
  p_merchant_id uuid,
  p_fulfillment_type text,
  p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old public.merchants%ROWTYPE;
  v_new public.merchants%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  IF p_fulfillment_type IS NULL
     OR p_fulfillment_type NOT IN ('delivery', 'shipping') THEN
    RAISE EXCEPTION 'Invalid fulfillment type';
  END IF;

  SELECT * INTO v_old FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;
  -- owner and country admins pass; a region admin needs the store's region in scope
  IF NOT public._admin_write_scope(public._merchant_region_id(p_merchant_id)) THEN
    RAISE EXCEPTION 'Outside authorized region';
  END IF;

  UPDATE public.merchants
     SET fulfillment_type = p_fulfillment_type,
         updated_at       = now()
   WHERE id = p_merchant_id
   RETURNING * INTO v_new;

  PERFORM public.log_admin_action(
    'MERCHANT_FULFILLMENT_TYPE_UPDATE', 'merchants', p_merchant_id::text,
    jsonb_build_object('fulfillment_type', v_old.fulfillment_type),
    jsonb_build_object('fulfillment_type', v_new.fulfillment_type),
    NULLIF(btrim(p_reason), ''), NULL);

  RETURN jsonb_build_object('fulfillment_type', v_new.fulfillment_type);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_set_merchant_fulfillment_type(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_merchant_fulfillment_type(uuid, text, text) TO authenticated, service_role;
