-- Run after 690. Fixtures rolled back.
-- Verifies:
--   A. an active merchant with an active owner can still sell (nothing
--      regressed for the normal case), and the commission row is written;
--   B. a merchant whose merchants.status is 'suspended' cannot sell
--      (MERCHANT_SUSPENDED);
--   C. a merchant whose OWNER's users.account_status is 'suspended' cannot
--      sell (MERCHANT_ACCOUNT_SUSPENDED) - this is the sanction path, which
--      never touches merchants.status;
--   D. a 'restricted' owner (warned/fined) CAN still sell - restricted is
--      deliberately soft (614), and 690 does not change that;
--   E. a 'banned' owner cannot sell;
--   F. a suspended merchant cannot void either (a void restores stock and
--      reverses commission), and the void works again once restored.
--   G. a 'pending' merchant CAN still sell - approval is enforced by the
--      work-request path, not by the sale gate;
--   H. a replay of an already-recorded sale is answered BEFORE
--      eligibility is re-checked: re-submitting sale A's key while
--      suspended returns the recorded sale, not an error (a replay does
--      not create a sale, so the suspension invariant holds); a NEW key
--      while suspended still raises MERCHANT_SUSPENDED, which case B
--      proves. The void path is the opposite: re-voiding the
--      already-voided sale while suspended raises, because the void gate
--      sits before the already-voided shortcut;
--   I. a 'rejected' merchant cannot sell (MERCHANT_SUSPENDED);
--   J. a 'deactivated' owner cannot sell (MERCHANT_ACCOUNT_SUSPENDED).
--
-- Every fixture is rolled back. The sale in A/F uses an account-override
-- commission rule (rate 3) so the test does not depend on the seeded
-- catalog; without a rate the sale would raise COMMISSION_RATE_MISSING
-- (596, fail-loud) instead of proving anything about suspension.

BEGIN;

DO $$
DECLARE
  own uuid := gen_random_uuid();
  mer uuid := gen_random_uuid();
  prod uuid := gen_random_uuid();
  v_res jsonb;
  v_err text;
  v_ok boolean;
  v_total numeric;
  v_sale uuid;
  v_stock int;
  v_comm int;
  v_status text;
BEGIN
  INSERT INTO auth.users(id,email)
    SELECT z, z::text||'@x.invalid' FROM unnest(ARRAY[own]) z;

  INSERT INTO public.users(id,email,role,account_status) VALUES
    (own, own::text||'@x.invalid', 'merchant', 'active')
  -- auth.users insert above fires on_auth_user_created -> handle_new_user(),
  -- which already wrote this public.users row, so update rather than insert.
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;

  INSERT INTO public.merchants(id, owner_user_id, name, type, status)
    VALUES (mer, own, '690 test shop', 'restaurant', 'active');

  -- 691: the shop needs an eligible cashier license to sell once 691 is
  -- applied; without it cases A/D/G would raise CASHIER_LICENSE_REQUIRED
  -- and abort the run. The suspension cases (B/C/E/H/I/J) still prove the
  -- suspension gate, which fires before the license gate.
  INSERT INTO public.cashier_licenses(merchant_id, license_key, plan, status, expires_at)
    VALUES (mer, '690-license', 'trial', 'active', now() + interval '30 days');

  INSERT INTO public.products(id, merchant_id, name, price, stock_quantity, is_available)
    VALUES (prod, mer, '690 test product', 50, 100, true);

  INSERT INTO public.commission_rules(entity_type, entity_key, rate, is_active, effective_from)
    VALUES ('account', own::text, 3.0, true, CURRENT_DATE);

  PERFORM set_config('request.jwt.claim.sub', own::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub',own,'role','authenticated')::text, true);
  PERFORM set_config('role','authenticated',true);
  -- Status UPDATEs below run as postgres (role 'none'): the 479/673
  -- merchants guard and the 597 users guard both refuse direct status
  -- changes as 'authenticated'. Sale/void calls always run as the
  -- merchant (role restored immediately after each UPDATE).

  -- ─── A. the normal case still works ──────────────────────────────────
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 2)),
      0, 'cash', NULL, NULL, '690-A');
    v_ok := (v_res->>'ok')::boolean;
    v_total := (v_res->>'total')::numeric;
    v_sale := (v_res->>'sale_id')::uuid;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('690 A: an active merchant could not sell (%s)', v_err);
  ASSERT v_ok IS TRUE, '690 A: sale did not return ok';
  ASSERT v_total = 100, format('690 A: total is %s, expected 100', v_total);
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO v_comm FROM public.platform_commissions
   WHERE reference_type = 'pos_sale' AND reference_id = v_sale AND status = 'computed';
  PERFORM set_config('role','authenticated',true);
  ASSERT v_comm = 1, '690 A: the commission row was not written';

  -- ─── H. a replay is answered before eligibility ──────────────────────
  -- Ruling (2026-12-07): a replay of an already-recorded sale is answered
  -- before eligibility is re-checked, because the alternative reports a
  -- successful sale as a failure. The suspension invariant is "a
  -- suspended merchant cannot create a sale", and a replay does not
  -- create one.
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'suspended' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  v_res := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 2)),
      0, 'cash', NULL, NULL, '690-A');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL,
    format('690 H: re-submitting key 690-A while suspended raised (%s) instead of replaying the recorded sale', v_err);
  ASSERT (v_res->>'ok')::boolean IS TRUE,
    '690 H: the replay of a recorded sale did not return ok';
  ASSERT (v_res->>'sale_id')::uuid = v_sale,
    format('690 H: the replay returned sale %s, expected the original %s', v_res->>'sale_id', v_sale);
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'active' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);

  -- ─── B. suspended merchant row cannot sell ───────────────────────────
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'suspended' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '690-B');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MERCHANT_SUSPENDED%',
    format('690 B: a suspended merchant sold anyway (err: %s)', v_err);
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'active' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);

  -- ─── C. suspended owner account cannot sell ──────────────────────────
  PERFORM set_config('role','none',true);
  UPDATE public.users SET account_status = 'suspended' WHERE id = own;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '690-C');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MERCHANT_ACCOUNT_SUSPENDED%',
    format('690 C: a suspended owner sold anyway (err: %s)', v_err);
  PERFORM set_config('role','none',true);
  UPDATE public.users SET account_status = 'active' WHERE id = own;
  PERFORM set_config('role','authenticated',true);

  -- ─── D. restricted owner still sells (deliberately soft) ─────────────
  PERFORM set_config('role','none',true);
  UPDATE public.users SET account_status = 'restricted' WHERE id = own;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '690-D');
    v_ok := (v_res->>'ok')::boolean;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('690 D: a restricted owner could not sell (%s)', v_err);
  ASSERT v_ok IS TRUE, '690 D: restricted sale did not return ok';
  PERFORM set_config('role','none',true);
  UPDATE public.users SET account_status = 'active' WHERE id = own;
  PERFORM set_config('role','authenticated',true);

  -- ─── E. banned owner cannot sell ─────────────────────────────────────
  PERFORM set_config('role','none',true);
  UPDATE public.users SET account_status = 'banned' WHERE id = own;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '690-E');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MERCHANT_ACCOUNT_SUSPENDED%',
    format('690 E: a banned owner sold anyway (err: %s)', v_err);
  PERFORM set_config('role','none',true);
  UPDATE public.users SET account_status = 'active' WHERE id = own;
  PERFORM set_config('role','authenticated',true);

  -- ─── I. rejected merchant cannot sell ────────────────────────────────
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'rejected' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '690-I');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MERCHANT_SUSPENDED%',
    format('690 I: a rejected merchant sold anyway (err: %s)', v_err);
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'active' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);

  -- ─── J. deactivated owner cannot sell ────────────────────────────────
  PERFORM set_config('role','none',true);
  UPDATE public.users SET account_status = 'deactivated' WHERE id = own;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '690-J');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MERCHANT_ACCOUNT_SUSPENDED%',
    format('690 J: a deactivated owner sold anyway (err: %s)', v_err);
  PERFORM set_config('role','none',true);
  UPDATE public.users SET account_status = 'active' WHERE id = own;
  PERFORM set_config('role','authenticated',true);

  -- ─── F. void is gated the same way ───────────────────────────────────
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'suspended' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_void_sale(v_sale, '690-F');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MERCHANT_SUSPENDED%',
    format('690 F: a suspended merchant voided anyway (err: %s)', v_err);
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'active' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    v_res := public.pos_void_sale(v_sale, '690-F-restore');
    v_ok := (v_res->>'ok')::boolean;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('690 F: the void failed after restore (%s)', v_err);
  ASSERT v_ok IS TRUE, '690 F: the void did not return ok';
  SELECT status INTO v_status FROM public.pos_sales WHERE id = v_sale;
  ASSERT v_status = 'voided', format('690 F: sale status is %s, expected voided', v_status);
  PERFORM set_config('role','none',true);
  SELECT stock_quantity INTO v_stock FROM public.products WHERE id = prod;
  PERFORM set_config('role','authenticated',true);
  -- 100 - 2 (A) - 1 (D) + 2 (void restores A's lines) = 99.
  ASSERT v_stock = 99, format('690 F: stock is %s, expected 99', v_stock);
  PERFORM set_config('role','none',true);
  SELECT count(*) INTO v_comm FROM public.platform_commissions
   WHERE reference_type = 'pos_sale' AND reference_id = v_sale AND status = 'reversed';
  PERFORM set_config('role','authenticated',true);
  ASSERT v_comm = 1, '690 F: the commission row was not reversed';

  -- ─── H (companion). re-voiding the voided sale while suspended ───────
  -- The void gate sits before the already-voided shortcut too, so this
  -- must raise MERCHANT_SUSPENDED, not return already_voided: true.
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'suspended' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    PERFORM public.pos_void_sale(v_sale, '690-F2');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err LIKE '%MERCHANT_SUSPENDED%',
    format('690 H: re-voiding a voided sale while suspended returned already_voided instead of raising (err: %s)', v_err);
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'active' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);

  -- ─── G. a pending merchant still sells ───────────────────────────────
  -- Approval is enforced by the work-request path; the sale gate only
  -- blocks suspended/rejected, so pending sells. Runs after F so F's
  -- stock math (100 - 2 (A) - 1 (D) + 2 (void) = 99) is untouched.
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'pending' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);
  v_err := NULL;
  BEGIN
    v_res := public.pos_create_sale(mer,
      jsonb_build_array(jsonb_build_object('product_id', prod, 'qty', 1)),
      0, 'cash', NULL, NULL, '690-G');
    v_ok := (v_res->>'ok')::boolean;
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  ASSERT v_err IS NULL, format('690 G: a pending merchant could not sell (%s)', v_err);
  ASSERT v_ok IS TRUE, '690 G: pending sale did not return ok';
  PERFORM set_config('role','none',true);
  UPDATE public.merchants SET status = 'active' WHERE id = mer;
  PERFORM set_config('role','authenticated',true);

  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
