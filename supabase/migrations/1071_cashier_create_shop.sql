-- 1071 is 796, renumbered. Production's registry high-water is 1023 and 796 has no
-- row there, so 796 can never run: the applier refuses at or below the mark and
-- writes nothing. This file is 796's body unchanged, so the work lands above the
-- mark instead of being rescued below it. The old file stays in the tree as the
-- record of what was written; it is never applied.
--
-- Order: 14 of 18 in the renumber block; see the plan.
-- 796: a cashier account can name its own shop (create-my-shop at signup).
--
-- Gap 2 of the cashier end-to-end audit (2026-12-05). A buyer who installs the
-- Windows cashier and creates an account is a plain 'customer': users.role
-- defaults to 'customer', cashier_register_account() only labels the account in
-- cashier_accounts, and resolve_my_merchant() auto-creates a merchant only for
-- role/user_type merchant or provider. So the till resolved no shop, ran
-- LocalOnly, and sold all day without uploading anything (gap 1 was the same
-- silent mode caused by the refused profile read; this is the second road into
-- it, and fixing gap 1 alone leaves every brand-new buyer on it).
--
-- This adds the one step the app was missing: name the shop. The client offers
-- it at startup when the account resolves no shop (CreateShopWindow), then
-- re-resolves and opens the till linked.
--
-- Deliberate choices:
--   * status 'pending' and is_open false. merchants_public only exposes
--     status='active', so a cashier-only shop never appears in customer browse
--     or search until an admin approves it. The cashier does not care about
--     status: _is_merchant_owner_only, cashier_license_check, _cashier_actor
--     (which refuses only suspended/rejected) and cashier_sync_push's owner
--     path all work on a pending shop.
--     Going to 'active' with is_open true is a DELIBERATE act by the shop owner
--     later, through a toggle in the app, not a side effect of signing up for
--     the cashier: a shop that only wanted a till must never appear in the
--     customer app by accident.
--   * no license handling here. The AFTER INSERT trigger
--     cashier_inherit_user_license (prod) already mirrors the owner's active
--     cashier_user_licenses row into a cashier_licenses row for the new shop,
--     and _cashier_grant() covers the other order (pay first, create later is
--     covered by the trigger; create first, pay later by the grant loop). A new
--     shop with neither still cannot sell: cashier_license_check answers
--     LICENSE_REQUIRED and the till shows the buy screen.
--   * one cashier shop per account, idempotent. The advisory lock plus the
--     owner lookup make a retry after a lost answer return the same shop
--     instead of creating a second one.
--   * the name is what the receipt prints, so it is required, trimmed and
--     capped at the 80 characters a receipt line can carry.
--   * type is restricted to the shop types the cashier is sold for; anything
--     else becomes 'general'. merchants_type_check would refuse an unknown
--     value outright, and a client typo must not turn into an error the shop
--     cannot get past.
--
-- No table, policy, grant or ACL change on any existing object. No top-level
-- BEGIN/COMMIT (the applier wraps the batch).
-- Rollback: rollback/796_cashier_create_shop_rollback.sql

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

-- Postchecks: the function is definer, executable by signed-in accounts only,
-- and the shop it creates is invisible to customers by construction.
DO $post$
DECLARE
  v_prosec boolean;
  v_anon boolean;
  v_auth boolean;
BEGIN
  SELECT p.prosecdef INTO v_prosec
    FROM pg_proc p
   WHERE p.oid = 'public.cashier_create_shop(text, text)'::regprocedure;
  ASSERT v_prosec, '796: cashier_create_shop must be SECURITY DEFINER';

  v_anon := has_function_privilege('anon', 'public.cashier_create_shop(text, text)', 'EXECUTE');
  ASSERT NOT v_anon, '796: anon must not execute cashier_create_shop';

  v_auth := has_function_privilege('authenticated', 'public.cashier_create_shop(text, text)', 'EXECUTE');
  ASSERT v_auth, '796: authenticated must execute cashier_create_shop';

  ASSERT (SELECT count(*) FROM pg_proc p
           WHERE p.oid = 'public.cashier_create_shop(text, text)'::regprocedure) = 1,
         '796: exactly one cashier_create_shop(text, text) expected';
END $post$;
