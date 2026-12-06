-- 904 rollback: the remittance scan goes back to a FOR ... FOR UPDATE loop
-- that locks orders as it walks them, and confirm_handoff goes back to taking
-- the handoff row before the captain's insurance account.
--
-- Restore only: 904 creates no object, so there is nothing to drop. One DO
-- block, no BEGIN/COMMIT (the runner applies --single-transaction and a
-- COMMIT here would end its transaction early). The postcheck reads both
-- bodies back and proves the pre-904 text is what is installed.
DO $rollback$
DECLARE
  v_def text;

  v_qr_decl_b constant text := $q$  ob RECORD; v_cash numeric; v_short numeric; v_consumed numeric; v_excess numeric;
  v_ob_ids uuid[]; v_ob_id uuid;$q$;
  v_qr_decl_a constant text := $q$  ob RECORD; v_cash numeric; v_short numeric; v_consumed numeric; v_excess numeric;$q$;
  v_qr_loop_b constant text := $q$  -- The whole open set is locked in one statement before the first
  -- insurance lock. The scan takes the captain's account with every order it
  -- settles, so a scan that locked orders as it reached them could hold that
  -- account while it waited for an order another settlement held: 40P01, at
  -- 51 open obligations and above (the fetch batch is 50). See this file's
  -- header and the harness beside it.
  SELECT array_agg(s.id) INTO v_ob_ids FROM (
    SELECT id FROM public.driver_obligations
     WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
     ORDER BY due_at ASC, created_at ASC FOR UPDATE) s;
  FOREACH v_ob_id IN ARRAY COALESCE(v_ob_ids, ARRAY[]::uuid[]) LOOP
    SELECT * INTO ob FROM public.driver_obligations WHERE id = v_ob_id;$q$;
  v_qr_loop_a constant text := $q$  FOR ob IN SELECT * FROM public.driver_obligations
             WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
             ORDER BY due_at ASC, created_at ASC FOR UPDATE LOOP$q$;
  v_hf_lock_b constant text := $q$  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  -- The captain's insurance account before the handoff row. Every other path
  -- that touches both rows takes the account first (894's header states the
  -- order); this one took the handoff first, a second order over the same pair.
  -- The lock is gated on the caller being a party to the handoff. One account row
  -- per captain, shared by every order and every shop he works, so a caller who is
  -- neither the merchant owner nor the assigned captain must not be able to hold
  -- it: a stranger with an order id could otherwise block that captain's
  -- settlements and insurance operations, across shops, for as long as their
  -- transaction runs. Participation is read here without a lock, only to decide
  -- whether to take it. The NOT_FOUND below still runs against the locked handoff
  -- row, so this narrows what a stranger can lock, not what a stranger can do.
  PERFORM 1 FROM public.driver_insurance_accounts a
   WHERE a.driver_id = (SELECT o.driver_id FROM public.driver_obligations o
                         WHERE o.order_id = p_order_id AND o.kind = 'goods' LIMIT 1)
     AND (EXISTS (SELECT 1 FROM public.direct_handoffs h2
                    JOIN public.merchants m ON m.id = h2.merchant_id
                   WHERE h2.order_id = p_order_id AND m.owner_user_id = auth.uid())
          OR EXISTS (SELECT 1 FROM public.direct_handoffs h2
                       JOIN public.drivers d ON d.id = h2.driver_id
                      WHERE h2.order_id = p_order_id AND d.user_id = auth.uid()))
     FOR UPDATE;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  -- A handoff written before its goods obligation (533's direct-order trigger)
  -- can name a different captain than the obligation that arrived later, if the
  -- order was reassigned in between. The account locked above is the
  -- obligation's captain; the release below targets the handoff's. Refuse
  -- rather than release the wrong captain's hold, or none at all, in silence.
  --
  -- Only a goods obligation that is THERE and NAMES A CAPTAIN can disagree. A
  -- direct order carries a handoff and no goods obligation at all: 533's own
  -- test asserts that at 533_merchant_commission_wallet_test.sql:80 and then
  -- confirms the handoff on the same order at 213. Folding "no row" into "a
  -- different captain" - which is what a bare IS DISTINCT FROM against a
  -- subquery does, because an empty subquery is NULL - refused every
  -- direct-order handoff in production, both the driver's confirm and the
  -- merchant's.
  IF h.driver_id IS NOT NULL AND EXISTS (
       SELECT 1 FROM public.driver_obligations o
        WHERE o.order_id = p_order_id AND o.kind = 'goods'
          AND o.driver_id IS NOT NULL
          AND o.driver_id IS DISTINCT FROM h.driver_id) THEN
    RAISE EXCEPTION '904: handoff % names captain %, its goods obligation names a different one (%), so the account this call locks is not the account it would release', p_order_id, h.driver_id,
      (SELECT o.driver_id FROM public.driver_obligations o
        WHERE o.order_id = p_order_id AND o.kind = 'goods' AND o.driver_id IS NOT NULL LIMIT 1);
  END IF;$q$;
  v_hf_lock_a constant text := $q$  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$q$;
BEGIN
  -- ── 1. the scan back to the loop ─────────────────────────────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('array_agg(s.id) INTO v_ob_ids' in v_def) = 0 THEN
    RAISE NOTICE '904 rollback: the scan is already the loop 749 shipped';
  ELSE
    IF position(v_qr_loop_b in v_def) = 0 OR position(v_qr_decl_b in v_def) = 0 THEN
      RAISE EXCEPTION '904 rollback: the scan''s patched text is not in the deployed body. Something other than 904 changed it; nothing has been changed by this attempt';
    END IF;
    v_def := replace(v_def, v_qr_loop_b, v_qr_loop_a);
    v_def := replace(v_def, v_qr_decl_b, v_qr_decl_a);
    EXECUTE v_def;
    RAISE NOTICE '904 rollback: the scan locks orders as it walks them again';
  END IF;

  -- ── 2. confirm_handoff back to handoff-then-account ─────────────────────
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('public.driver_insurance_accounts a' in v_def) = 0 THEN
    RAISE NOTICE '904 rollback: confirm_handoff is already the 894 shape';
  ELSE
    IF position(v_hf_lock_b in v_def) = 0 THEN
      RAISE EXCEPTION '904 rollback: confirm_handoff''s patched lock pair is not in the deployed body; nothing has been changed by this attempt';
    END IF;
    v_def := replace(v_def, v_hf_lock_b, v_hf_lock_a);
    EXECUTE v_def;
    RAISE NOTICE '904 rollback: confirm_handoff takes the handoff row before the account again';
  END IF;

  -- ── postcheck: the pre-904 text is what is installed ────────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('FOR ob IN SELECT * FROM public.driver_obligations' in v_def) = 0 THEN
    RAISE EXCEPTION '904 rollback postcheck: the scan has no FOR ... FOR UPDATE loop';
  END IF;
  IF position('array_agg(s.id) INTO v_ob_ids' in v_def) > 0 THEN
    RAISE EXCEPTION '904 rollback postcheck: the scan still locks its set in one statement';
  END IF;
  IF position('v_ob_ids uuid[]' in v_def) > 0 THEN
    RAISE EXCEPTION '904 rollback postcheck: the scan still declares the set variables';
  END IF;

  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('public.driver_insurance_accounts a' in v_def) > 0 THEN
    RAISE EXCEPTION '904 rollback postcheck: confirm_handoff still locks the account';
  END IF;
  IF position(v_hf_lock_a in v_def) = 0 THEN
    RAISE EXCEPTION '904 rollback postcheck: confirm_handoff''s 894 lock pair did not come back';
  END IF;
END
$rollback$;
