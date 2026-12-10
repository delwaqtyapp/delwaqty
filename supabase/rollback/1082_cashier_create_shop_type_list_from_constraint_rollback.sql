-- Rollback for 1082: cashier_create_shop goes back to the body 796 installs.
-- Pins the body it removes (779f31c2ffbc3c30daa1574ff53b5bf4 / 3353) and the body it puts back
-- (4d431d7a1ef120029ee7a5127b4af2ef / 2570), so it refuses on a target where 1082 was not
-- applied and refuses again if the restore did not land byte for byte.
--
-- Restoring 796 also restores the divergence 1082 closes - a hand-written fourteen-value
-- list that rewrites 'meat' and 'home' to 'general' - so this rollback is for undoing a bad
-- apply, not for turning the fix off. Say so in the PR if it is ever run.
-- No top-level BEGIN/COMMIT.

DO $guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_create_shop(text,text)');
  IF v_src IS NULL THEN
    RAISE EXCEPTION '1082 rollback: cashier_create_shop(text,text) is missing';
  END IF;
  IF md5(v_src) <> '779f31c2ffbc3c30daa1574ff53b5bf4' OR length(v_src) <> 3353 THEN
    RAISE EXCEPTION '1082 rollback: this is not the body 1082 installed (md5 %, length %) - refusing',
      md5(v_src), length(v_src);
  END IF;
END
$guard$;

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

DO $check$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_create_shop(text,text)');
  IF md5(v_src) <> '4d431d7a1ef120029ee7a5127b4af2ef' OR length(v_src) <> 2570 THEN
    RAISE EXCEPTION '1082 rollback: the restored body is not 796''s (md5 %, length %)', md5(v_src), length(v_src);
  END IF;
END
$check$;
