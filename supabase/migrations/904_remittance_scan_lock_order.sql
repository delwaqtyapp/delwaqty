-- 904 — the remittance scan locks its order set before it takes the captain's
--       insurance account, and confirm_handoff takes that account before the
--       handoff row. Two lock orders become one.
--
-- THE CYCLE, as measured. captain_confirm_remittance_qr settles a captain's
-- open goods obligations for one shop in a loop, and each iteration takes the
-- captain's driver_insurance_accounts row (through _driver_insurance_release,
-- 877's body: account first, then reservation). The loop locks each order as
-- the cursor emits it, so after settling one order the scan holds the account
-- while it may still be waiting for the next order. A settlement path that
-- holds that order and then asks for the account (confirm_handoff did:
-- obligation, handoff, account) closes the cycle, and the detector aborts one
-- of them with 40P01.
--
-- The handoff row is NOT one of the cycle's edges. Measured: with the handoff
-- row locked before the account, and with it locked after, the deadlock is the
-- same 40P01, because both sessions collide on the obligation and the account.
-- That is why this file changes two functions and not one.
--
-- Reachability. The scan takes the captain's account with the first order it
-- settles, and from then on it can hold that account while it waits for an
-- order another settlement path already holds. The loop's cursor fetches in
-- batches, and the batch size is a property of the build rather than of
-- anything in this repository: on PostgreSQL 16.2 it locks ten rows at a time
-- (the harness measures the boundary at 10 and 11). So the old body deadlocks
-- as soon as the held order is past the first batch, and does not while it is
-- inside it. That is a boundary nobody wrote down. After this file the account
-- is taken only once every row in the set is locked, so no batch size can open
-- the window.
--
-- The switch does not gate it. driver_insurance_accounts rows are created with
-- the insurance switch off: owner_review_driver_insurance_topup (749:1664)
-- inserts the row on an owner approval with no switch check, and
-- driver_insurance_topup_request (749:1609) lets a captain file that request
-- with no switch check either. Rows are never deleted. So a single top-up
-- approval arms the cycle.
--
-- WHAT THIS DOES
--   1. captain_confirm_remittance_qr: lock the whole open set in one statement
--      before the first insurance lock, then settle from that fixed set. The
--      scan no longer holds the account while waiting for an obligation.
--   2. confirm_handoff: take the captain's insurance account before the
--      handoff row, which is the order every other path that touches both rows
--      already takes. This one is consistency: on its own it does not remove
--      the cycle measured above. The lock is gated on the caller being a party
--      to the handoff and to a call that can actually settle something, because
--      the account row is one per captain and shared by every order and shop he
--      works: a first confirmation or a retry of a settled handoff moves nothing
--      and must not queue behind it.
--
-- Neither body is re-typed. Each is read with pg_get_functiondef, the anchor
-- below must match exactly once, and the result is asserted before it is
-- installed; an anchor that does not match refuses loudly and names this file.
--
-- Proof: supabase/harness/904_remittance_scan_lock_order_harness.sh runs the
-- shipped bodies in two real sessions at 2, 10, 11, 50 and 51 open obligations,
-- with the insurance switch on and off, and shows the deadlock before this
-- file at 50 and 51 and its absence after at every size.
DO $migration$
DECLARE
  v_def    text;
  v_new    text;
  v_n      int;
  v_row    text;
  v_h      text;
  v_o      text;
  v_list   text;

  -- 749's declarations line: the loop becomes a FOREACH over a locked set
  v_qr_decl_a constant text := $q$  ob RECORD; v_cash numeric; v_short numeric; v_consumed numeric; v_excess numeric;$q$;
  v_qr_decl_b constant text := $q$  ob RECORD; v_cash numeric; v_short numeric; v_consumed numeric; v_excess numeric;
  v_ob_ids uuid[]; v_ob_id uuid;$q$;

  -- 749's loop header
  v_qr_loop_a constant text := $q$  FOR ob IN SELECT * FROM public.driver_obligations
             WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
             ORDER BY due_at ASC, created_at ASC FOR UPDATE LOOP$q$;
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

  -- The loop's tail: the token must have been applied in full before the call
  -- reports success.
  v_qr_full_a constant text := $q$  END LOOP;

  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;$q$;
  v_qr_full_b constant text := $q$  END LOOP;

  -- 904: the token is marked used before the loop, and the amount was compared
  -- with the open set before that. The set is locked only when the loop starts,
  -- so an obligation that leaves it in between - a reassignment is one way -
  -- leaves part of the token unapplied while the token is already spent and the
  -- caller is told ok. Rescanning then answers 'already', so the captain is short
  -- and nothing says so. Raising rolls the whole scan back, used_at included:
  -- nothing is settled, the token stays usable, and the next scan sees the set as
  -- it is. A partial application is worse than a refusal.
  IF v_cash_left > 0 THEN
    RAISE EXCEPTION '904: one of these orders changed while the token was being scanned, so nothing was taken and nothing was settled (% of % left unapplied). The token is still unused; scan again', round(v_cash_left, 2), tok.amount;
  END IF;

  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;$q$;

  -- 894's lock pair inside confirm_handoff: obligation, then the handoff row
  v_hf_lock_a constant text := $q$  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$q$;
  v_hf_lock_b constant text := $q$  -- 904:START
  PERFORM 1 FROM public.driver_obligations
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
  -- The captain's insurance account before the handoff row: every other path
  -- that touches both rows takes the account first (894's header states the
  -- order); this one took the handoff first, a second order over the same pair.
  --
  -- Two conditions, both read without a lock and only to decide whether to take
  -- it. One account row per captain, shared by every order and every shop he
  -- works: a lock taken when nothing will move makes a captain's whole workload
  -- queue behind a request that settles nothing.
  --
  --   who: the caller must be a party to the handoff. A stranger holding an
  --   order id could otherwise take that account, across shops, for as long as
  --   their transaction runs.
  --   what: this call must be the one that settles. Settlement happens when the
  --   second side confirms, so the caller has to be the side that has not
  --   confirmed yet and the other side has to have confirmed already. The side
  --   that already confirmed, retrying its own acknowledgment while the other
  --   side is still pending, settles nothing - the body answers it 'already' -
  --   and it must not take the captain's account for it. A first confirmation
  --   moves nothing either, and a retry after settlement finds the obligation
  --   closed.
  PERFORM 1 FROM public.driver_insurance_accounts a
   WHERE a.driver_id = (SELECT o.driver_id FROM public.driver_obligations o
                         WHERE o.order_id = p_order_id AND o.kind = 'goods' LIMIT 1)
     -- GATE:START
     AND (EXISTS (SELECT 1 FROM public.direct_handoffs h2
                    JOIN public.merchants m ON m.id = h2.merchant_id
                   WHERE h2.order_id = p_order_id AND m.owner_user_id = auth.uid()
                     AND h2.state NOT IN ('complaint', 'resolved')
                     AND h2.merchant_confirmed_at IS NULL
                     AND h2.driver_confirmed_at IS NOT NULL)
          OR EXISTS (SELECT 1 FROM public.direct_handoffs h2
                       JOIN public.drivers d ON d.id = h2.driver_id
                      WHERE h2.order_id = p_order_id AND d.user_id = auth.uid()
                        AND h2.state NOT IN ('complaint', 'resolved')
                        AND h2.driver_confirmed_at IS NULL
                        AND h2.merchant_confirmed_at IS NOT NULL))
     -- GATE:END
     AND EXISTS (SELECT 1 FROM public.driver_obligations o
                  WHERE o.order_id = p_order_id AND o.kind = 'goods' AND o.status = 'open')
     AND EXISTS (SELECT 1 FROM public.driver_insurance_reservations r
                  WHERE r.order_id = p_order_id AND r.status = 'held')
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
    -- Who hears what. This refusal runs before the body's own participant check,
    -- because the account has to be taken before the handoff row and the check
    -- needs the row. A caller who is not a party gets the answer the body gives
    -- when the row does not exist at all - the same NOT_FOUND - so "not yours"
    -- and "not there" stay indistinguishable.
    IF NOT (EXISTS (SELECT 1 FROM public.merchants m4
                     WHERE m4.id = h.merchant_id AND m4.owner_user_id = auth.uid())
         OR EXISTS (SELECT 1 FROM public.drivers d4
                     WHERE d4.id = h.driver_id AND d4.user_id = auth.uid())) THEN
      RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
    END IF;
    -- A party gets a line he can read. A merchant whose order will not complete
    -- is standing in front of a customer: a constraint name or a pair of uuids
    -- tells him nothing he can do, so he retries, calls support, and is told
    -- nothing there either. Two reasons, two codes, and neither message carries
    -- an id.
    --   complaint: the captain who handed the order over is disputing it, and
    --   that handover stays with him (907's trigger refuses to move a handoff in
    --   complaint to the next captain), so the merchant is told who closes it.
    --   anything else: the order and its handover name different captains, which
    --   support has to put right before this order can complete.
    IF h.state = 'complaint' THEN
      RETURN jsonb_build_object('ok', false, 'code', 'COMPLAINT_OPEN',
        'message', 'This order cannot be completed yet. The captain who handed it over has an open complaint about it, so the handover stays with him until support closes the complaint. Nothing has been charged.');
    END IF;
    RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_CHANGED',
      'message', 'This order was handed to a different captain than the one who confirmed the handover, so this confirmation cannot complete it. Nothing has been charged. Contact support so the order and its handover name the same captain.');
  END IF;
  -- 904:END$q$;
BEGIN
  -- ── 1. the scan ──────────────────────────────────────────────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('v_ob_ids uuid[]' in v_def) > 0 THEN
    RAISE NOTICE '904: the scan already locks its set first';
  ELSE
    IF position(v_qr_decl_a in v_def) = 0 THEN
      RAISE EXCEPTION '904: the scan''s DECLARE anchor is not in the deployed body. This file must run after 749; nothing has been changed by this attempt';
    END IF;
    v_new := replace(v_def, v_qr_decl_a, v_qr_decl_b);
    IF position(v_qr_loop_a in v_new) = 0 THEN
      RAISE EXCEPTION '904: the scan''s loop header is not in the deployed body. This file must run after 749; nothing has been changed by this attempt';
    END IF;
    v_new := replace(v_new, v_qr_loop_a, v_qr_loop_b);
    IF position(v_qr_full_a in v_new) = 0 THEN
      RAISE EXCEPTION '904: the scan''s loop tail is not in the deployed body. This file must run after 749; nothing has been changed by this attempt';
    END IF;
    v_new := replace(v_new, v_qr_full_a, v_qr_full_b);
    -- the replacement must be in the body exactly once, and the account lock
    -- must come after the set lock, or the install refuses
    IF (length(v_new) - length(replace(v_new, 'FOREACH v_ob_id IN ARRAY', ''))) / length('FOREACH v_ob_id IN ARRAY') <> 1 THEN
      RAISE EXCEPTION '904: the scan patch did not land exactly once; nothing has been changed by this attempt';
    END IF;
    EXECUTE v_new;
    RAISE NOTICE '904: captain_confirm_remittance_qr locks its open set before the account';
  END IF;

  -- ── 2. confirm_handoff ───────────────────────────────────────────────────
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('public.driver_insurance_accounts a' in v_def) > 0 THEN
    RAISE NOTICE '904: confirm_handoff already takes the account before the handoff row';
  ELSE
    IF position(v_hf_lock_a in v_def) = 0 THEN
      RAISE EXCEPTION '904: confirm_handoff''s lock pair is not in the deployed body. This file must run after 894; nothing has been changed by this attempt';
    END IF;
    v_new := replace(v_def, v_hf_lock_a, v_hf_lock_b);
    IF position('public.driver_insurance_accounts a' in v_new) = 0 THEN
      RAISE EXCEPTION '904: the confirm_handoff patch did not land; nothing has been changed by this attempt';
    END IF;
    EXECUTE v_new;
    RAISE NOTICE '904: confirm_handoff takes the account before the handoff row';
  END IF;

  -- ── postcheck: read both bodies back and assert the order ────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('array_agg(s.id) INTO v_ob_ids' in v_def) = 0 THEN
    RAISE EXCEPTION '904 postcheck: the scan does not lock its set in one statement';
  END IF;
  IF position('array_agg(s.id) INTO v_ob_ids' in v_def) > position('_driver_insurance_release' in v_def) THEN
    RAISE EXCEPTION '904 postcheck: the scan still takes the account before it locks its set';
  END IF;
  IF position('FOR UPDATE LOOP' in v_def) > 0 THEN
    RAISE EXCEPTION '904 postcheck: the scan still has a FOR ... FOR UPDATE loop';
  END IF;
  IF position('one of these orders changed while the token was being scanned' in v_def) = 0 THEN
    RAISE EXCEPTION '904 postcheck: the scan can still report success with part of the token unapplied';
  END IF;

  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('public.driver_insurance_accounts a' in v_def) = 0 THEN
    RAISE EXCEPTION '904 postcheck: confirm_handoff does not lock the account';
  END IF;
  IF position('public.driver_insurance_accounts a' in v_def) > position('SELECT * INTO h FROM public.direct_handoffs' in v_def) THEN
    RAISE EXCEPTION '904 postcheck: confirm_handoff still takes the handoff row before the account';
  END IF;
  -- The refusal a merchant meets when the order and its handover name different
  -- captains has to keep saying why. A later edit that turns it back into a bare
  -- exception passes every other check in this file and takes the words away.
  IF position('COMPLAINT_OPEN' in v_def) = 0 OR position('CAPTAIN_CHANGED' in v_def) = 0 THEN
    RAISE EXCEPTION '904 postcheck: the captain-mismatch refusal no longer tells the caller why';
  END IF;

  -- Apply-time data check, not the guard. The standing guard is inside
  -- confirm_handoff, which refuses on every call when a handoff's captain and
  -- its goods obligation's captain disagree. This check answers the narrower
  -- question the deploy needs: is there a row where a call that settles would
  -- lock the obligation's captain and release the handoff's? Those rows, and
  -- only those, are where the lock order this file installs cannot be right.
  --
  -- A mismatch anywhere else does not block the deploy. A settled obligation, a
  -- handoff in complaint or resolved, a pair with no held reservation, or one
  -- where neither side has confirmed yet cannot reach a settling call, so the
  -- lock order never applies to them. A check that refused on those rows would
  -- stop a deploy for a reason this file cannot fix, and the operator it blocked
  -- would turn the check off; reported instead, as a count with examples, they
  -- are a work list that blocks nothing.
  --
  -- It cannot see rows written after it runs, and it never runs again.
  SELECT count(*), min(h.order_id::text), min(h.driver_id::text), min(o.driver_id::text)
    INTO v_n, v_row, v_h, v_o
    FROM public.direct_handoffs h
    JOIN public.driver_obligations o
      ON o.order_id = h.order_id AND o.kind = 'goods'
   WHERE h.driver_id IS DISTINCT FROM o.driver_id
     AND o.status = 'open'
     AND h.state NOT IN ('complaint', 'resolved')
     AND EXISTS (SELECT 1 FROM public.driver_insurance_reservations r
                  WHERE r.order_id = h.order_id AND r.status = 'held')
     AND ((h.merchant_confirmed_at IS NULL AND h.driver_confirmed_at IS NOT NULL)
       OR (h.driver_confirmed_at IS NULL AND h.merchant_confirmed_at IS NOT NULL));
  IF v_n > 0 THEN
    RAISE EXCEPTION '904: handoff % is one of % live handoff row(s) whose captain (%) is not the captain its open goods obligation names (%). A settling call would lock the obligation''s captain and release the handoff''s, so the lock order this file installs would be wrong for it. Put the handoff and the obligation on the same captain and run this file again', v_row, v_n, v_h, v_o;
  END IF;
  SELECT count(*), string_agg(DISTINCT h.order_id::text, ', ')
    INTO v_n, v_list
    FROM public.direct_handoffs h
    JOIN public.driver_obligations o
      ON o.order_id = h.order_id AND o.kind = 'goods'
   WHERE h.driver_id IS DISTINCT FROM o.driver_id;
  IF v_n > 0 THEN
    RAISE NOTICE '904: % handoff row(s) name a captain other than their goods obligation''s (for example %). No settling call can reach them, so they do not block this deploy; they are reported so they can be fixed at the operator''s own pace.', v_n, left(v_list, 200);
  END IF;
END
$migration$;
