import subprocess

# ---------------- 1. 607: restore from HEAD, apply targeted edit ----------------
p = 'supabase/tests/607_commission_residuals_test.sql'
head = subprocess.run(['git', 'show', 'HEAD:' + p], capture_output=True, text=True, check=True).stdout
s = head

start = s.index("  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = 'public.merchant_complete_order(uuid)'::regprocedure;\n  IF position('COMMISSION_RATE_MISSING'")
end = s.index("  END IF;", s.index("'607: baseline body money row wrong: '")) + len("  END IF;")
new = """  -- 888: the merchant fallback is the owner's stated 3% at the default level,
  -- so a missing rule no longer raises here. The money guarantee is that the
  -- rate is never null and never 0 unless an explicit 0% rule says so, and the
  -- level says the rate was defaulted rather than configured.
  ASSERT v_err IS NULL AND (v_r->>'ok')::boolean IS TRUE,
    '607: owner completion failed without a merchant rule: ' || COALESCE(v_err, v_r::text);
  SELECT status INTO v_src FROM public.orders WHERE id = o2;
  ASSERT v_src = 'delivered', '607: order not delivered without a merchant rule: ' || COALESCE(v_src, '<null>');
  SELECT * INTO v_row FROM public.platform_commissions WHERE reference_id = o2 AND reference_type = 'order';
  ASSERT FOUND, '607: no platform row without a merchant rule';
  ASSERT v_row.gross_amount = 100 AND v_row.commission_rate = 3 AND v_row.commission_amount = 3.00 AND v_row.net_amount = 97.00 AND v_row.currency = 'EGP' AND v_row.status = 'computed',
    '607: money row wrong without a merchant rule: ' || v_row::text;
  ASSERT public._commission_rate_resolution('merchant', NULL, NULL, mo, NULL)->>'level' = 'default',
    '607: the merchant rate must be reported at the default level, got '
      || COALESCE(public._commission_rate_resolution('merchant', NULL, NULL, mo, NULL)->>'level','null');"""
s = s[:start] + new + s[end:]

# make the default level reachable: no merchant commission_rates row may answer first
anchor = """  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key='merchant';
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o2, c, m1, '607-A', 'ready', 'pending', 'card', 100, 20, 120);"""
assert s.count(anchor) == 1, '607 anchor'
s = s.replace(anchor, """  UPDATE public.commission_rules SET is_active = false WHERE entity_type='account_type' AND entity_key='merchant';
  -- 888: the compiled default answers only when neither table carries a row,
  -- so the seeded platform value is cleared for this fixture.
  DELETE FROM public.commission_rates WHERE entity_type = 'merchant';
  INSERT INTO public.orders(id, user_id, merchant_id, merchant_name, status, payment_status, payment_method, subtotal, delivery_fee, total_amount)
    VALUES (o2, c, m1, '607-A', 'ready', 'pending', 'card', 100, 20, 120);""")

# header comment
old_hdr = """--    merchant owner completes, and the 600 fail-loud raise still fires
--    when the rate is missing (when the 600 body is live; on the baseline
--    body the same call completes at the silent 3%, asserted instead)."""
assert s.count(old_hdr) == 1, '607 hdr'
s = s.replace(old_hdr, """--    merchant owner completes, and a missing merchant rate settles at the
--    owner's stated 3% recorded at level default (888), never at 0 or null.""")
open(p, 'w').write(s)
print('607 rebuilt')

# ---------------- 2. broaden the commission_rates clears ----------------
for p, old, new in [
    ('supabase/tests/595_settlement_fail_loud_test.sql',
     """  DELETE FROM public.commission_rates
   WHERE scope = 'platform' AND entity_type IN ('merchant','driver');""",
     """  DELETE FROM public.commission_rates WHERE entity_type IN ('merchant','driver');"""),
    ('supabase/tests/596_settlement_fail_loud_rest_test.sql',
     """  DELETE FROM public.commission_rates WHERE scope = 'platform' AND entity_type = 'merchant';""",
     """  DELETE FROM public.commission_rates WHERE entity_type IN ('merchant','driver');"""),
    ('supabase/tests/616_commission_silent_rates_test.sql',
     """  DELETE FROM public.commission_rates WHERE scope = 'platform' AND entity_type = 'merchant';""",
     """  DELETE FROM public.commission_rates WHERE entity_type IN ('merchant','driver');"""),
]:
    t = open(p).read()
    assert t.count(old) == 1, p
    open(p, 'w').write(t.replace(old, new))
    print('cleared', p)

# ---------------- 3. 596 C tail: use v_r / v_sid / v_row ----------------
p = 'supabase/tests/596_settlement_fail_loud_rest_test.sql'
t = open(p).read()
old = """  v_err := NULL; v_state := NULL;
  BEGIN
    PERFORM public.pos_create_sale(m1,
      jsonb_build_array(jsonb_build_object('product_id', pr1, 'qty', 2)),
      0, 'cash', NULL, NULL, '596-C');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; v_state := SQLSTATE; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err IS NULL,
    '596C: a sale without a configured rule must not fail: ' || COALESCE(v_err,'<no error>') || ' ' || COALESCE(v_state,'');
  ASSERT EXISTS (SELECT 1 FROM public.pos_sales WHERE merchant_id=m1 AND idempotency_key='596-C'),
    '596C: the sale row is missing';
  SELECT commission_rate INTO v_rate FROM public.platform_commissions c
   WHERE c.member_id = u1 AND c.reference_type = 'pos_sale'
   ORDER BY c.created_at DESC LIMIT 1;
  ASSERT v_rate = 3, '596C: a missing merchant rule must record the stated 3%, got ' || COALESCE(v_rate::text,'null');"""
assert t.count(old) == 1, '596 tail'
new = """  v_err := NULL; v_state := NULL; v_r := NULL;
  BEGIN
    v_r := public.pos_create_sale(m1,
      jsonb_build_array(jsonb_build_object('product_id', pr1, 'qty', 2)),
      0, 'cash', NULL, NULL, '596-C');
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM; v_state := SQLSTATE; END;
  PERFORM set_config('role','none',true);
  ASSERT v_err IS NULL,
    '596C: a sale without a configured rule must not fail: ' || COALESCE(v_err,'<no error>') || ' ' || COALESCE(v_state,'');
  ASSERT (v_r->>'ok')::boolean IS TRUE, '596C: sale not created: ' || COALESCE(v_r::text,'<null>');
  ASSERT EXISTS (SELECT 1 FROM public.pos_sales WHERE merchant_id=m1 AND idempotency_key='596-C'),
    '596C: the sale row is missing';
  v_sid := (v_r->>'sale_id')::uuid;
  SELECT * INTO v_row FROM public.platform_commissions
   WHERE reference_type = 'pos_sale' AND reference_id = v_sid;
  ASSERT FOUND, '596C: no commission row for the sale';
  ASSERT v_row.commission_rate = 3, '596C: a missing merchant rule must record the stated 3%, got ' || COALESCE(v_row.commission_rate::text,'null');"""
t = t.replace(old, new)
open(p, 'w').write(t)
print('596 tail fixed')
