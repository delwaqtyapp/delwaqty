p = 'supabase/migrations/881_goods_commission_base.sql'
s = open(p).read()

# add a fourth anchor: after 749 settles the existing row, the debit follows it
old = """  v_a3 constant text := $q$          'order', p_order, p_goods_total, v_mr,"""
new = """  v_a4 constant text := $q$  UPDATE public.platform_commissions
     SET status = 'settled',
         fulfilled_at = COALESCE(fulfilled_at, now())
   WHERE reference_type = 'order' AND reference_id = p_order AND status = 'computed';$q$;
  v_r4 constant text := $q$  UPDATE public.platform_commissions
     SET status = 'settled',
         fulfilled_at = COALESCE(fulfilled_at, now())
   WHERE reference_type = 'order' AND reference_id = p_order AND status = 'computed';
  -- 881: the row wins. When this order already carries a commission row, the
  -- amount debited at remittance is that row's amount, not a fresh recompute:
  -- the base moved for orders priced after this migration, and a commission a
  -- merchant has already been shown is not rewritten under him. One order, one
  -- commission figure, the same in the ledger row and in the wallet debit.
  IF EXISTS (SELECT 1 FROM public.platform_commissions pc
              WHERE pc.reference_type = 'order' AND pc.reference_id = p_order) THEN
    SELECT pc.commission_amount, pc.commission_rate INTO v_mc, v_mr
      FROM public.platform_commissions pc
     WHERE pc.reference_type = 'order' AND pc.reference_id = p_order;
  END IF;$q$;
  v_a3 constant text := $q$          'order', p_order, p_goods_total, v_mr,"""
assert s.count(old) == 1, 'anchor a3 declaration'
s = s.replace(old, new)

# require a4 exactly once
old = """  IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION '881: _749_post_remittance_commissions row anchor not found exactly once';
  END IF;"""
new = """  IF (length(v_def) - length(replace(v_def, v_a3, ''))) / length(v_a3) <> 1 THEN
    RAISE EXCEPTION '881: _749_post_remittance_commissions row anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a4, ''))) / length(v_a4) <> 1 THEN
    RAISE EXCEPTION '881: _749_post_remittance_commissions settle anchor not found exactly once';
  END IF;"""
assert s.count(old) == 1, 'count check anchor'
s = s.replace(old, new)

old = """  v_new := replace(replace(replace(replace(v_def, v_a0, v_r0), v_a1, v_r1), v_a2, v_r2), v_a3, v_r3);"""
new = """  v_new := replace(replace(replace(replace(replace(v_def, v_a0, v_r0), v_a1, v_r1), v_a2, v_r2), v_a3, v_r3), v_a4, v_r4);"""
assert s.count(old) == 1, 'nested replace'
s = s.replace(old, new)

# postcheck: the remittance follows the recorded row
old = """  IF position('public._goods_commission_base' in pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, '_749_post_remittance_commissions does not use _goods_commission_base');
  END IF;"""
new = """  IF position('public._goods_commission_base' in pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, '_749_post_remittance_commissions does not use _goods_commission_base');
  END IF;
  -- and the debit follows the row that already exists for the order
  IF position('881: the row wins' in pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure)) = 0 THEN
    v_bad := array_append(v_bad, '_749_post_remittance_commissions does not debit what the recorded row says');
  END IF;"""
assert s.count(old) == 1, 'postcheck anchor'
s = s.replace(old, new)

open(p, 'w').write(s)
print('881 edited')
