-- Rollback for <number>_shop_types_alignment: the type gate goes back to
-- 796's whitelist and silent fallback, and the type-request objects leave
-- the schema.
--
-- DRAFT from build lane A (shop-types alignment), to be numbered with its
-- migration. The guard pin below is the aligned cashier_create_shop body
-- (md5 98e08ceaa4d48c3b686351beda95acc4, length 2778), computed from the
-- migration file's own text with the same extraction the 796 rollback
-- uses (bytes between AS $function$ and $function$;). A database holding
-- a different body refuses this rollback: the function was revised
-- somewhere, and the revision needs its own rollback.
--
-- What this does not undo, stated plainly:
--   * Shops created while the aligned gate was live keep the type they
--     were stored with, including shops an admin flipped through
--     admin_decide_shop_type_request. Rolling back the gate does not
--     unflip a merchant; the owner can change types from the admin panel.
--   * shop_type_requests is dropped with its decision history. The
--     log_admin_action rows for SHOP_TYPE_REQUEST_APPROVED / _REJECTED
--     remain as the audit trail.
--   * Shops created through the request path stay 'general' merchants,
--     pending and invisible to customers, exactly as 796 left its shops.
--
-- After this rollback the screen must go back too: a client offering the
-- 29 types against 796's gate stores 16 of them as 'general' silently.
-- Roll the client and this migration back together.
--
-- No top-level BEGIN/COMMIT (the applier wraps the batch).

DO $rollback$
DECLARE
  v_oid oid := to_regprocedure('public.cashier_create_shop(text, text)');
  v_src text;
  c_body_md5 constant text := '98e08ceaa4d48c3b686351beda95acc4';
  c_body_len constant integer := 2778;
BEGIN
  IF v_oid IS NULL THEN
    RAISE EXCEPTION 'shop_types_alignment rollback: cashier_create_shop is absent; nothing to restore from';
  END IF;
  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;
  ASSERT md5(v_src) = c_body_md5 AND length(v_src) = c_body_len,
    'shop_types_alignment rollback: cashier_create_shop body drifted; this rollback was written for the aligned body only';
END $rollback$;

DROP FUNCTION IF EXISTS public.admin_decide_shop_type_request(uuid, boolean, text, text);
DROP FUNCTION IF EXISTS public.admin_list_shop_type_requests(text, integer, integer);
DROP FUNCTION IF EXISTS public.cashier_create_shop_with_type_request(text, text);

-- 796's function, restored verbatim from its migration file.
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
  c_types constant text[] := ARRAY[
    'grocery', 'supermarket', 'restaurant', 'cafe', 'bakery', 'sweets',
    'butcher', 'vegetables', 'fruits', 'dairy', 'spices', 'juice_shop',
    'general', 'other'];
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

  v_type := btrim(COALESCE(p_type, ''));
  IF NOT (v_type = ANY (c_types)) THEN
    v_type := 'general';
  END IF;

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
    RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', false);
  END IF;

  SELECT u.email, u.phone INTO v_email, v_phone FROM public.users u WHERE u.id = v_uid;

  INSERT INTO public.merchants (owner_user_id, name, type, status, is_open, email, phone)
  VALUES (v_uid, v_name, v_type, 'pending', false, v_email, v_phone)
  RETURNING id INTO v_shop;

  -- Same label cashier_register_account() writes, so the account is a cashier
  -- account whichever call comes first.
  INSERT INTO public.cashier_accounts (user_id) VALUES (v_uid) ON CONFLICT DO NOTHING;

  RETURN jsonb_build_object('ok', true, 'shop_id', v_shop, 'created', true);
END;
$function$;

REVOKE ALL ON FUNCTION public.cashier_create_shop(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_create_shop(text, text) TO authenticated;

DROP TABLE IF EXISTS public.shop_type_requests;

DO $post$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = 'public.cashier_create_shop(text, text)'::regprocedure;
  ASSERT md5(v_src) = '4d431d7a1ef120029ee7a5127b4af2ef' AND length(v_src) = 2570,
    'shop_types_alignment rollback: the restored body is not the 796 body';
  ASSERT to_regclass('public.shop_type_requests') IS NULL,
    'shop_types_alignment rollback: shop_type_requests still exists';
END $post$;
