-- 1430: admin_direct_topup refuses an amount that is not exact to the piastre.
--
-- WHAT WAS WRONG. admin_direct_topup (410 body, gate widened by 687, region
-- helper renamed by 971; neither touched the amount guard) checked only
-- NULL / <= 0 at 410:111, then wrote the raw amount into 2-decimal columns:
-- wallets.balance (numeric(10,2), 000_baseline.sql:165) and the
-- wallet_transactions amount / balance_after (numeric(10,2),
-- 000_baseline.sql:164). A top-up of 10.999 was stored as 11.00, while the
-- audit row (410:127-131), the notification (410:135) and the reply itself
-- (410:141) all carried the raw 10.999 - a permanent divergence between the
-- ledger and the audit trail. A sub-piastre 0.004 rounded to 0.00 in the
-- ledger insert and hit wallet_transactions_amount_check (amount > 0) as a
-- raw constraint error instead of INVALID_AMOUNT. NaN and the infinities
-- passed the old guard outright: every comparison against NaN is false, and
-- 'Infinity' <= 0 is false - the same hole 1320 closed on three sibling
-- funnels while naming this one in the family.
--
-- THE POLICY IS ALREADY SETTLED. The approval door (544) refuses
-- round(amount, 2) <> amount with INVALID_AMOUNT; 1425 (#2219) extended that
-- rule to the commission top-up doors and 1429 (#2241) to the settlement
-- doors: reject, never round. Money stops loudly; it is not edited silently.
-- This file closes the remaining sibling the #2219 security review named.
-- Issue #2242.
--
-- Anchor-patched in the 687/971 style: the anchor must occur exactly once in
-- the live body, else the migration aborts. The body and its grants stay
-- byte-identical except the guard predicate - pg_get_functiondef carries the
-- attributes, so no CREATE OR REPLACE restatement and no grant change.
-- No BEGIN/COMMIT (470).
-- Test: supabase/tests/1430_admin_direct_topup_rejects_unrounded_amount_test.sql
-- Rollback: supabase/rollback/1430_admin_direct_topup_rejects_unrounded_amount_rollback.sql

DO $m1430$
DECLARE
  v_def text;
  v_anchor constant text := $a$  IF p_amount IS NULL OR p_amount <= 0 THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;$a$;
  v_ins constant text := $i$  -- 1430: refuse an amount that is not exact to the piastre (and NaN /
  -- infinities, which pass every comparison) instead of letting the
  -- numeric(10,2) columns round it silently while audit/notification/reply
  -- keep the raw figure. Reject, never round (544, 1425, 1429).
  IF p_amount IS NULL OR p_amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR p_amount <= 0 OR round(p_amount, 2) <> p_amount THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT');
  END IF;$i$;
BEGIN
  v_def := pg_get_functiondef('public.admin_direct_topup(text,uuid,numeric,text)'::regprocedure);
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '1430 aborted: anchor not found exactly once in public.admin_direct_topup(text,uuid,numeric,text)';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_ins);
END $m1430$;
