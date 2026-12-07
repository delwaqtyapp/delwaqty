-- Run after 687. Fixtures rolled back.
-- Verifies (ADM-005, MONEY):
--   1. an admin with NO financial codes is refused on approve (stage 1);
--   2. a small-region admin holding the codes is refused on a request
--      OUTSIDE their region (stage 2);
--   3. a delegate approving their OWN request still gets SELF_APPROVAL;
--   4. a country admin approves: wallet credited, collection row written,
--      request approved;
--   5. re-approving the same request still returns ALREADY_PROCESSED
--      (idempotency kept);
--   6. a country admin rejects: status rejected, no credit;
--   7. a small-region admin rejecting an out-of-scope request is refused
--      on the gate (before the status check);
--   8. wallet_adjust by a country admin credits the target;
--   9. wallet_adjust on one's OWN wallet returns SELF_ADJUST (new);
--  10. wallet_adjust by a small-region admin on a region-less target is
--      refused (target scopes to the root);
--  11. admin_direct_topup by a country admin credits the target;
--  12. admin_direct_topup on one's OWN wallet returns SELF_ADJUST (new);
--  13. admin_lookup_wallet_holder by a country admin returns the holder;
--  14. the same lookup by a small-region admin is refused;
--  15. owner_list_commission_topups by a country admin shows the row;
--  16. the same list by a small-region admin returns an empty list
--      (per-row merchant-region filter);
--  17. the same list by an admin with no codes raises FORBIDDEN;
--  18. a country admin approves a settlement;
--  19. a small-region admin approving an out-of-scope settlement is refused;
--  20. re-approving the settlement still returns ALREADY_PROCESSED;
--  21. the same list with NULL status: a small-region admin sees an empty
--      list, the owner sees the row (687 scope-filter precedence fix).
-- Amounts are small test values on rolled-back rows; the wallet ends at
-- 175 (100 approve + 50 adjust + 25 direct top-up). The description
-- fix is checked on wallet_transactions ('Admin adjustment' /
-- 'Admin direct top-up correction', not 'Owner ...').

BEGIN;

DO $$
DECLARE
  o  uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid();
  a2 uuid := gen_random_uuid();
  a3 uuid := gen_random_uuid();
  c1 uuid := gen_random_uuid();
  m1 uuid := gen_random_uuid();
  r1 uuid := gen_random_uuid();
  r1c uuid := gen_random_uuid();
  r2 uuid := gen_random_uuid();
  v_root uuid;
  req1 uuid := gen_random_uuid();
  req2 uuid := gen_random_uuid();
  req3 uuid := gen_random_uuid();
  req4 uuid := gen_random_uuid();
  st1 uuid := gen_random_uuid();
  st2 uuid := gen_random_uuid();
  ct1 uuid := gen_random_uuid();
  v jsonb;
  v_bal numeric;
  v_err text;
BEGIN
  INSERT INTO auth.users(id,email) VALUES
    (o,o::text||'@x.invalid'),(a1,a1::text||'@x.invalid'),
    (a2,a2::text||'@x.invalid'),(a3,a3::text||'@x.invalid'),
    (c1,c1::text||'@x.invalid');
  INSERT INTO public.users(id,email,role,account_status) VALUES
    (o,  o::text||'@x.invalid',  'owner',    'active'),
    (a1, a1::text||'@x.invalid', 'admin',    'active'),
    (a2, a2::text||'@x.invalid', 'admin',    'active'),
    (a3, a3::text||'@x.invalid', 'admin',    'active'),
    (c1, c1::text||'@x.invalid', 'customer', 'active')
  ON CONFLICT (id) DO UPDATE SET role = excluded.role,
                                 account_status = excluded.account_status;
  INSERT INTO public.admin_management(admin_id, supervisor_id, is_active) VALUES
    (a1, o, true),
    (a2, a1, true),
    (a3, o, true);
  -- 1007: one root region only. r1 and r2 are regions an admin is scoped to,
  -- not the platform root, so they hang under it; r1c stays a child of r1.
-- The subquery is repeated here rather than factored into a helper on purpose: a shared
-- helper would have to live in a migration, and a fixture-only function in the schema is
-- worse than one line repeated.
  INSERT INTO public.regions(id,code,type,name_ar,parent_region_id) VALUES
    (r1,'T687-1','city','اختبار ٦٨٧',(SELECT id FROM public.regions WHERE parent_region_id IS NULL)),
    (r1c,'T687-1C','district','اختبار ٦٨٧ج',r1),
    (r2,'T687-2','city','اختبار ٦٨٧ب',(SELECT id FROM public.regions WHERE parent_region_id IS NULL));
  -- a1's country status and the assignment the commission-topup list filter
  -- needs both come from the platform-root block below; here he and a3 are
  -- scoped to r1, which now hangs under that root.
  INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by) VALUES
    (a1, r1, 'descendants', o),
    (a2, r1c, 'self', o),
    (a3, r1, 'descendants', o);
  -- The NULL-region mapping lands on the platform root (361; 1007 leaves
  -- exactly one, so the tiebreak is gone): the country admin needs the codes
  -- on the real root too, exactly as on prod — and an assignment there, for
  -- the commission-topup list filter.
  SELECT id INTO v_root FROM public.regions
   WHERE parent_region_id IS NULL ORDER BY created_at LIMIT 1;
  IF v_root IS NOT NULL THEN
    INSERT INTO public.admin_region_assignments(admin_id, region_id, scope, created_by)
      VALUES (a1, v_root, 'descendants', o);
    INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
      (a1, 'FINANCIAL_TOPUP_APPROVE', v_root, o),
      (a1, 'FINANCIAL_SETTLEMENT_APPROVE', v_root, o),
      (a1, 'FINANCIAL_WALLET_MANAGE', v_root, o);
  END IF;
  INSERT INTO public.admin_permission_grants(admin_id, permission, region_id, granted_by) VALUES
    (a1, 'FINANCIAL_TOPUP_APPROVE', r1, o),
    (a1, 'FINANCIAL_SETTLEMENT_APPROVE', r1, o),
    (a1, 'FINANCIAL_WALLET_MANAGE', r1, o),
    (a2, 'FINANCIAL_TOPUP_APPROVE', r1c, o),
    (a2, 'FINANCIAL_SETTLEMENT_APPROVE', r1c, o),
    (a2, 'FINANCIAL_WALLET_MANAGE', r1c, o);
  -- a3 holds nothing.
  INSERT INTO public.merchants(id, owner_user_id, name, delivery_fee, min_order, status, is_open)
    VALUES (m1, c1, 't687 shop', 15, 20, 'active', true);
  INSERT INTO public.topup_requests(id, account_id, region_id, amount, currency, status, payment_method, transfer_reference) VALUES
    (req1, c1, r1, 100, 'EGP', 'pending', 'vodafone_cash', 't687-1'),
    (req2, c1, r1, 50, 'EGP', 'pending', 'vodafone_cash', 't687-2'),
    (req3, c1, r2, 70, 'EGP', 'pending', 'vodafone_cash', 't687-3'),
    (req4, a1, r1, 10, 'EGP', 'pending', 'vodafone_cash', 't687-4');
  INSERT INTO public.platform_settlements(id, admin_id, region_id, amount, currency, status) VALUES
    (st1, a2, r1, 100, 'EGP', 'pending'),
    (st2, a3, r2, 50, 'EGP', 'pending');
  INSERT INTO public.merchant_commission_topups(id, merchant_id, amount, requested_by)
    VALUES (ct1, m1, 50, c1);

  -- ─── 1. no codes: refused on approve (stage 1) ────────────────────────
  PERFORM set_config('request.jwt.claim.sub', a3::text, true);
  v := public.approve_topup_request(req1);
  ASSERT v->>'code' = 'FORBIDDEN_OWNER_ONLY',
    format('687.1: expected FORBIDDEN_OWNER_ONLY, got %s', v);

  -- ─── 2. out-of-scope approve: refused (stage 2) ───────────────────────
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  v := public.approve_topup_request(req3);
  ASSERT v->>'code' = 'FORBIDDEN_OWNER_ONLY',
    format('687.2: expected FORBIDDEN_OWNER_ONLY, got %s', v);

  -- ─── 3. self-approval still blocked for a delegate ────────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v := public.approve_topup_request(req4);
  ASSERT v->>'code' = 'SELF_APPROVAL',
    format('687.3: expected SELF_APPROVAL, got %s', v);

  -- ─── 4. country admin approves: credit + collection + status ──────────
  v := public.approve_topup_request(req1);
  ASSERT v->>'ok' = 'true' AND v->>'code' = 'OK',
    format('687.4: approve failed: %s', v);
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = c1;
  ASSERT v_bal = 100, format('687.4: wallet should be 100, got %s', v_bal);
  ASSERT EXISTS (SELECT 1 FROM public.regional_collections WHERE topup_request_id = req1),
    '687.4: collection row missing';
  ASSERT (SELECT status FROM public.topup_requests WHERE id = req1) = 'approved',
    '687.4: request not approved';

  -- ─── 5. re-approve: ALREADY_PROCESSED ─────────────────────────────────
  v := public.approve_topup_request(req1);
  ASSERT v->>'code' = 'ALREADY_PROCESSED',
    format('687.5: expected ALREADY_PROCESSED, got %s', v);

  -- ─── 6. country admin rejects ─────────────────────────────────────────
  v := public.reject_topup_request(req2, 't687 test');
  ASSERT v->>'ok' = 'true' AND v->>'code' = 'OK',
    format('687.6: reject failed: %s', v);
  ASSERT (SELECT status FROM public.topup_requests WHERE id = req2) = 'rejected',
    '687.6: request not rejected';
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = c1;
  ASSERT v_bal = 100, format('687.6: reject must not credit, balance %s', v_bal);

  -- ─── 7. out-of-scope reject refused on the gate ───────────────────────
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  v := public.reject_topup_request(req2, 't687 test');
  ASSERT v->>'code' = 'FORBIDDEN_OWNER_ONLY',
    format('687.7: expected FORBIDDEN_OWNER_ONLY, got %s', v);

  -- ─── 8. wallet_adjust by a country admin ──────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v := public.wallet_adjust(c1, 50, 't687 test');
  ASSERT v->>'ok' = 'true' AND v->>'code' = 'OK',
    format('687.8: adjust failed: %s', v);
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = c1;
  ASSERT v_bal = 150, format('687.8: wallet should be 150, got %s', v_bal);

  -- ─── 9. self-adjust refused ───────────────────────────────────────────
  v := public.wallet_adjust(a1, 50, 't687 test');
  ASSERT v->>'code' = 'SELF_ADJUST',
    format('687.9: expected SELF_ADJUST, got %s', v);

  -- ─── 10. small-region admin adjust on a region-less target: refused ───
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  v := public.wallet_adjust(c1, 50, 't687 test');
  ASSERT v->>'code' = 'FORBIDDEN_OWNER_ONLY',
    format('687.10: expected FORBIDDEN_OWNER_ONLY, got %s', v);

  -- ─── 11. direct top-up by a country admin ─────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v := public.admin_direct_topup('customer', c1, 25, 't687 test');
  ASSERT v->>'ok' = 'true' AND v->>'code' = 'OK',
    format('687.11: direct top-up failed: %s', v);
  SELECT balance INTO v_bal FROM public.wallets WHERE user_id = c1;
  ASSERT v_bal = 175, format('687.11: wallet should be 175, got %s', v_bal);

  -- ─── 12. self top-up refused ──────────────────────────────────────────
  v := public.admin_direct_topup('admin', a1, 25, 't687 test');
  ASSERT v->>'code' = 'SELF_ADJUST',
    format('687.12: expected SELF_ADJUST, got %s', v);

  -- ─── 13/14. wallet-holder lookup ──────────────────────────────────────
  v := public.admin_lookup_wallet_holder(c1);
  ASSERT v->>'ok' = 'true' AND (v->>'balance')::numeric = 175,
    format('687.13: lookup failed: %s', v);
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  v := public.admin_lookup_wallet_holder(c1);
  ASSERT v->>'code' = 'FORBIDDEN_OWNER_ONLY',
    format('687.14: expected FORBIDDEN_OWNER_ONLY, got %s', v);

  -- ─── 15/16/17. commission-topup list ──────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v := public.owner_list_commission_topups('pending', 100);
  ASSERT v->>'ok' = 'true'
    AND v->'topups' @> jsonb_build_array(jsonb_build_object('id', ct1)),
    format('687.15: country admin should see the row: %s', v);
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  v := public.owner_list_commission_topups('pending', 100);
  ASSERT v->>'ok' = 'true' AND v->'topups' = '[]'::jsonb,
    format('687.16: small-region admin list should be empty: %s', v);
  PERFORM set_config('request.jwt.claim.sub', a3::text, true);
  BEGIN
    v := public.owner_list_commission_topups('pending', 100);
    v_err := 'NO ERROR';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
  END;
  ASSERT v_err = 'FORBIDDEN',
    format('687.17: expected FORBIDDEN, got %s', v_err);

  -- ─── 18. country admin approves a settlement ──────────────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v := public.approve_settlement_request(st1);
  ASSERT v->>'ok' = 'true' AND v->>'code' = 'OK',
    format('687.18: settlement approve failed: %s', v);
  ASSERT (SELECT status FROM public.platform_settlements WHERE id = st1) = 'approved',
    '687.18: settlement not approved';

  -- ─── 19. out-of-scope settlement approve: refused ─────────────────────
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  v := public.approve_settlement_request(st2);
  ASSERT v->>'code' = 'FORBIDDEN',
    format('687.19: expected FORBIDDEN, got %s', v);

  -- ─── 20. re-approve: ALREADY_PROCESSED ────────────────────────────────
  PERFORM set_config('request.jwt.claim.sub', a1::text, true);
  v := public.approve_settlement_request(st1);
  ASSERT v->>'code' = 'ALREADY_PROCESSED',
    format('687.20: expected ALREADY_PROCESSED, got %s', v);

  -- ─── 21. NULL-status list: delegate sees nothing, owner sees the row ───
  -- (Without the 687 parentheses the NULL status bypassed the scope filter
  -- entirely, so a delegate would have seen every region's top-ups.)
  PERFORM set_config('request.jwt.claim.sub', a2::text, true);
  v := public.owner_list_commission_topups(NULL, 100);
  ASSERT v->>'ok' = 'true' AND v->'topups' = '[]'::jsonb,
    format('687.21: small-region admin NULL list should be empty: %s', v);
  PERFORM set_config('request.jwt.claim.sub', o::text, true);
  v := public.owner_list_commission_topups(NULL, 100);
  ASSERT v->>'ok' = 'true'
    AND v->'topups' @> jsonb_build_array(jsonb_build_object('id', ct1)),
    format('687.21: owner NULL list should see the row: %s', v);

  -- ─── descriptions no longer hardcode 'Owner' ──────────────────────────
  ASSERT EXISTS (SELECT 1 FROM public.wallet_transactions
                  WHERE reference_type = 'admin_adjustment'
                    AND description LIKE 'Admin adjustment%'),
    '687: wallet_adjust description still says Owner';
  ASSERT EXISTS (SELECT 1 FROM public.wallet_transactions
                  WHERE reference_type = 'admin_topup'
                    AND description LIKE 'Admin direct top-up correction%'),
    '687: direct top-up description still says Owner';

  PERFORM set_config('request.jwt.claim.sub', '', true);
END $$;

ROLLBACK;
