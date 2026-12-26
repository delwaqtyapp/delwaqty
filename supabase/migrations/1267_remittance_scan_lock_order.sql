-- 904 — the remittance scan locks its order set before it takes the captain's
--       insurance account, and confirm_handoff takes that account before the
--       handoff row. Two lock orders become one.
--
-- THE CYCLE, as measured. captain_confirm_remittance_qr settles a captain's
-- open goods obligations for one shop in a loop, and each iteration takes the
-- captain's driver_insurance_accounts row (through _driver_insurance_release,
-- 877's body: account first, then reservation). The loop locks each order as
-- the cursor emits it, so after settling one order the scan holds the account
-- while it may still be waiting for the next order. The path that closes the
-- cycle is admin_settle_customer_refusal (749:3602): it locks the order, then
-- takes the insurance pair (account, then reservation), then posts the merchant
-- wallet, and it never touches driver_obligations, so the scan's set lock does
-- not reach it. The detector aborts one of them with 40P01.
--
-- confirm_handoff is NOT the other half, though it was the first suspect. It
-- takes the obligation before anything else, so it meets the scan there and
-- blocks holding nothing; it cannot cycle with the scan. It still took the
-- handoff row before the account, a second order over the same pair, which is
-- why this file changes it too - consistency, not the cycle.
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
--      scan no longer holds the account while waiting for an obligation. It
--      then takes the captain's insurance account once, before the first
--      wallet, for every open set and whether or not it holds a reservation:
--      894's header states the rule (the account before any wallet, once per
--      transaction) and the scan was the one path that broke it. An earlier
--      version gated that take on the set holding a reservation. The gate is
--      gone, not widened: a SELECT FOR UPDATE that matches no row takes no
--      lock, so the gate bought nothing and cost a predicate to get wrong. The
--      invariant is that every money RPC in this set takes the captain's
--      insurance account before any wallet in the set.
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
  v_ob_row_ids uuid[]; v_ob_row_id uuid; v_ob_order_ids uuid[]; v_ob_ids_pre uuid[];$q$;

  -- 749's loop header
  v_qr_loop_a constant text := $q$  FOR ob IN SELECT * FROM public.driver_obligations
             WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
             ORDER BY due_at ASC, created_at ASC FOR UPDATE LOOP$q$;
  v_qr_loop_b constant text := $q$  -- The whole open set is locked in one statement before the first
  -- insurance lock. The scan takes the captain's account with every order it
  -- settles, so a scan that locked orders as it reached them could hold that
  -- account while it waited for an order another settlement held: 40P01, at
  -- the first batch the cursor fetches. On PostgreSQL 16.2 that batch is ten
  -- rows, so the boundary is 10 and 11 open obligations, as the harness measures
  -- and as this file's header states. See this file's
  -- header and the harness beside it.
  -- 904:ORDERS:START
  -- The orders rows of the set come first, before the obligations they carry.
  -- 894's list puts orders at the head of the global order because the
  -- reassignment trigger forces it: ab_order_driver_insurance_reserve is an
  -- AFTER trigger on public.orders (749:4401), so the transaction that fires it
  -- already holds that orders row and takes the obligation second (907:519). A
  -- settlement that took the obligation first and reached the orders row later,
  -- through the commission post (616:195), would meet that trigger head on.
  -- The ids are read unlocked, the rows are locked, and only then are the
  -- obligations locked below. A set that moved in between is not settled
  -- half-way: the loop walks the locked set, and the tail refuses a token that
  -- did not apply in full.
  SELECT array_agg(o.order_id), array_agg(o.id) INTO v_ob_order_ids, v_ob_ids_pre
    FROM public.driver_obligations o
   WHERE o.driver_id = v_d AND o.merchant_id = v_m AND o.kind = 'goods' AND o.status = 'open';
  PERFORM 1 FROM public.orders o
   WHERE o.id = ANY (COALESCE(v_ob_order_ids, ARRAY[]::uuid[]))
     FOR UPDATE;
  -- 904:ORDERS:END
  SELECT array_agg(s.id) INTO v_ob_row_ids FROM (
    SELECT id FROM public.driver_obligations
     WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
     ORDER BY due_at ASC, created_at ASC FOR UPDATE) s;
  -- 904:ACCOUNT:START
  -- The ids were read before any lock. Whatever the locked read below returned
  -- is the set that will be settled, and only the rows in v_ob_order_ids had their
  -- orders row locked. So the locked set has to be exactly that set: a set that
  -- grew carries an obligation whose orders row is not held, a set that shrank
  -- leaves part of the token with nothing to land on, and a swap replaces one
  -- obligation with another of a different amount while the count stays the same
  -- and the tail stays quiet. Comparing the two sets refuses all three by
  -- construction, where comparing their sizes refused only two. This sits inside
  -- this span so the rollback cuts it with the rest.
  IF (SELECT array_agg(x ORDER BY x) FROM unnest(v_ob_row_ids) x)
     IS DISTINCT FROM
     (SELECT array_agg(y ORDER BY y) FROM unnest(COALESCE(v_ob_ids_pre, ARRAY[]::uuid[])) y) THEN
    RAISE EXCEPTION '904: the open set changed between the read and the locks, so the set about to be settled is not the set whose orders rows are held. Nothing has been taken and the token is still unused; scan again';
  END IF;
  -- 894's header states the rule: the captain's insurance account is taken
  -- before any wallet, once per transaction. This scan was the one path that
  -- broke it - it took the account inside the first iteration, after that
  -- iteration's wallet, and held it across every later one. It is taken here,
  -- once, before the loop, for every open set. There is no gate: not on the
  -- insurance switch, not on this captain holding a reservation. A SELECT FOR
  -- UPDATE that matches no row takes no lock, so the unconditional take costs
  -- nothing when there is no account, and a predicate here is a line someone
  -- later edits without noticing that the lock it guards has stopped being taken.
  -- The invariant is the plain one: every money RPC in this set takes the
  -- captain's insurance account before any wallet in the set. The release inside
  -- the loop then finds the row already held. The rollback cuts this span by its
  -- markers rather than carrying a copy of it.
  -- The orders rows of this set are already held: they were locked above, before
  -- the obligations, which is where 894's list puts them. Nothing here needs to
  -- take them again.
  -- The set is read again here rather than compared with v_ob_row_ids: that array
  -- holds the obligations' row ids and a reservation names the order, so
  -- comparing the two matches nothing and the lock is silently skipped - the
  -- failure this arm caught. The rows are already locked by the statement above,
  -- so this reads the same set.
  -- Create then lock, the way _driver_insurance_consume does (907:325 then 343): a
  -- SELECT FOR UPDATE that matches no row takes no lock, so a captain with no
  -- account row yet would leave the scan holding nothing and a row created by a
  -- concurrent settlement could still be locked after an earlier iteration's
  -- wallet. The insert is a no-op when the row is there.
  INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (v_d)
    ON CONFLICT (driver_id) DO NOTHING;
  PERFORM 1 FROM public.driver_insurance_accounts a
   WHERE a.driver_id = v_d
     FOR UPDATE;
  -- 904:ACCOUNT:END
  FOREACH v_ob_row_id IN ARRAY COALESCE(v_ob_row_ids, ARRAY[]::uuid[]) LOOP
    SELECT * INTO ob FROM public.driver_obligations WHERE id = v_ob_row_id;$q$;

  -- The loop tail is 896's to patch, not this file's: 896 is on master and raises
  -- on the same condition (the part of the token that landed on nothing), so a
  -- second patch here would collide with it - the anchor it replaces no longer
  -- exists after 896, and 904 would abort on its own deploy.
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
  -- Everything this file adds to confirm_handoff runs in its own block, so the
  -- two variables it needs are declared next to the rule that uses them.
  DECLARE
    v_settles boolean;
    v_refusal jsonb;
  BEGIN
    -- Would this call settle? Settlement is the second confirmation: the caller
    -- has not confirmed and the other side has. It also carries participation,
    -- because only a party can be the side that settles. Computed once: the
    -- account lock below and the mismatch refusal both read this variable, so
    -- the rule is stated in one place instead of twice. A complaint is not
    -- excluded: the rule below answers a complaint in its own words, so it has
    -- to see the call to do that. Only a resolved handoff is out, because that
    -- one is finished business and settles nothing.
    SELECT EXISTS (SELECT 1 FROM public.direct_handoffs h2
                     JOIN public.merchants m2 ON m2.id = h2.merchant_id
                    WHERE h2.order_id = p_order_id AND m2.owner_user_id = auth.uid()
                      AND h2.state <> 'resolved'
                      AND h2.merchant_confirmed_at IS NULL
                      AND h2.driver_confirmed_at IS NOT NULL)
        OR EXISTS (SELECT 1 FROM public.direct_handoffs h2
                     JOIN public.drivers d2 ON d2.id = h2.driver_id
                    WHERE h2.order_id = p_order_id AND d2.user_id = auth.uid()
                      AND h2.state <> 'resolved'
                      AND h2.driver_confirmed_at IS NULL
                      AND h2.merchant_confirmed_at IS NOT NULL)
      INTO v_settles;

    -- Check first, then lock. A settling call on a handoff whose captain is not
    -- its obligation's captain refuses here, before any row lock: the refusal
    -- needs no lock to be right, and taking another captain's account in order
    -- to discover it would queue that captain's work behind a call that can
    -- never settle. A first confirmation moves no money, so the same mismatch
    -- does not stop it - the acknowledgement is the party's own statement, and
    -- refusing it would leave them with nothing to do about a row only an
    -- operator can repair.
    v_refusal := public._904_handoff_refusal(p_order_id, v_settles);
    IF v_refusal IS NOT NULL THEN RETURN v_refusal; END IF;

    -- The orders row comes first. ab_order_driver_insurance_reserve is an AFTER
    -- trigger on public.orders (749:4401), so the transaction that fires it
    -- already holds that orders row and takes the obligation second (907:519).
    -- A confirmation that took the obligation first and reached the orders row
    -- later, through the commission post (616:195), would meet that trigger head
    -- on. This is the same reason the scan takes its orders rows before its
    -- obligations.
    PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE;
    PERFORM 1 FROM public.driver_obligations
     WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
    -- 894's header states the rule: the captain's insurance account before any
    -- wallet, once per transaction. This call satisfies it here, ahead of the
    -- handoff row and the wallets that follow it. The gate is about the cost of
    -- the lock, not its order: the account row is one per captain and shared by
    -- every order and shop he works, so a call that moves nothing must not take
    -- it. v_settles is that condition, plus who is allowed to take it at all.
    PERFORM 1 FROM public.driver_insurance_accounts a
     WHERE a.driver_id = (SELECT o.driver_id FROM public.driver_obligations o
                           WHERE o.order_id = p_order_id AND o.kind = 'goods' LIMIT 1)
       -- GATE:START
       AND v_settles
       -- GATE:END
       AND EXISTS (SELECT 1 FROM public.driver_obligations o
                    WHERE o.order_id = p_order_id AND o.kind = 'goods' AND o.status = 'open')
       AND EXISTS (SELECT 1 FROM public.driver_insurance_reservations r
                    WHERE r.order_id = p_order_id AND r.status = 'held')
       FOR UPDATE;
    SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
    -- v_settles is recomputed against the locked row before the second refusal.
    -- The first answer was read unlocked, and the other side's confirmation can
    -- commit in between: this call would then settle while the variable still said
    -- it would not, the refusal would answer NULL for a call that does not settle,
    -- and the mismatch it exists to stop would post commissions for one captain
    -- and release for another. The row is locked here, so the answer cannot change
    -- again while this call runs.
    SELECT (h.state <> 'resolved') AND (
             (h.merchant_confirmed_at IS NULL AND h.driver_confirmed_at IS NOT NULL
              AND EXISTS (SELECT 1 FROM public.merchants m3
                           WHERE m3.id = h.merchant_id AND m3.owner_user_id = auth.uid()))
          OR (h.driver_confirmed_at IS NULL AND h.merchant_confirmed_at IS NOT NULL
              AND EXISTS (SELECT 1 FROM public.drivers d3
                           WHERE d3.id = h.driver_id AND d3.user_id = auth.uid())))
      INTO v_settles;
    -- The same refusal again, now against the locked row: the check above read
    -- it unlocked, and a handoff can change captain between the two reads.
    v_refusal := public._904_handoff_refusal(p_order_id, v_settles);
    IF v_refusal IS NOT NULL THEN RETURN v_refusal; END IF;
    -- A call that only became a settling one at the locked read has not taken the
    -- captain's account yet, and the settlement below posts wallets: take it here,
    -- before them, so the rule holds for this path too.
    IF v_settles THEN
      PERFORM 1 FROM public.driver_insurance_accounts a
       WHERE a.driver_id = (SELECT o.driver_id FROM public.driver_obligations o
                             WHERE o.order_id = p_order_id AND o.kind = 'goods' LIMIT 1)
         FOR UPDATE;
    END IF;
    -- FOUND is a session variable, and the body this block sits in answers
    -- `IF NOT FOUND THEN ... NOT_FOUND` (533:486) immediately after it. The gated
    -- take above is the block's last statement, so on a settling call with no
    -- insurance account row to find it leaves FOUND false, and that check then
    -- reports NOT_FOUND for a handoff that is locked, present and correct. That is
    -- why the captain's confirmation passed and the merchant's failed, on every
    -- settlement suite: 535, 749 and 896 all settle on the second confirmation.
    -- Re-read the handoff here. The row is already locked, so this costs nothing,
    -- and FOUND describes the handoff again, which is what that check has always
    -- meant. The locked read above stays where it is: v_settles is recomputed
    -- against it, and moving that read to the end would recompute from the
    -- unlocked one the body took before this block.
    SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  END;
  -- 904:END$q$;
BEGIN
  -- ── 1. the scan ──────────────────────────────────────────────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('v_ob_row_ids uuid[]' in v_def) > 0 THEN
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

    -- the replacement must be in the body exactly once, and the account lock
    -- must come after the set lock, or the install refuses
    IF (length(v_new) - length(replace(v_new, 'FOREACH v_ob_row_id IN ARRAY', ''))) / length('FOREACH v_ob_row_id IN ARRAY') <> 1 THEN
      RAISE EXCEPTION '904: the scan patch did not land exactly once; nothing has been changed by this attempt';
    END IF;
    EXECUTE v_new;
    RAISE NOTICE '904: captain_confirm_remittance_qr locks its open set before the account';
  END IF;

  -- ── 2a. the mismatch rule, in one place ─────────────────────────────────
  EXECUTE $c$
CREATE OR REPLACE FUNCTION public._904_handoff_refusal(p_order uuid, p_settles boolean)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_o uuid;
BEGIN
  -- Only a call that would settle is refused. A first confirmation moves no
  -- money, so a mismatch must not stop it.
  IF NOT p_settles THEN RETURN NULL; END IF;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order;
  IF NOT FOUND OR h.driver_id IS NULL THEN RETURN NULL; END IF;
  -- Only a goods obligation that is there and names a captain can disagree. A
  -- direct order carries a handoff and no goods obligation at all, and folding
  -- "no row" into "a different captain" refused every direct-order handoff.
  SELECT o.driver_id INTO v_o FROM public.driver_obligations o
   WHERE o.order_id = p_order AND o.kind = 'goods' AND o.driver_id IS NOT NULL LIMIT 1;
  IF v_o IS NULL OR v_o = h.driver_id THEN RETURN NULL; END IF;
  -- The words are for a party. Anyone else gets the body's own NOT_FOUND, and
  -- gets it later, so "not yours" and "not there" stay indistinguishable.
  IF NOT (EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = h.merchant_id AND m.owner_user_id = v_uid)
       OR EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = h.driver_id AND d.user_id = v_uid)) THEN
    RETURN NULL;
  END IF;
  -- A party gets a line he can read: a constraint name or a pair of uuids tells
  -- a merchant standing in front of a customer nothing he can do, so he retries,
  -- calls support, and is told nothing there either. Two reasons, two codes,
  -- and neither message carries an id.
  IF h.state = 'complaint' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'COMPLAINT_OPEN',
      'message', 'This order cannot be completed yet. The captain who handed it over has an open complaint about it, so the handover stays with him until support closes the complaint. Nothing has been charged.');
  END IF;
  RETURN jsonb_build_object('ok', false, 'code', 'CAPTAIN_CHANGED',
    'message', 'This order was handed to a different captain than the one who confirmed the handover, so this confirmation cannot complete it. Nothing has been charged. Contact support so the order and its handover name the same captain.');
END;
$function$;
$c$;
  EXECUTE 'REVOKE ALL ON FUNCTION public._904_handoff_refusal(uuid, boolean) FROM PUBLIC, anon, authenticated';

  -- ── 2. confirm_handoff ───────────────────────────────────────────────────
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('public.driver_insurance_accounts a' in v_def) > 0 THEN
    -- A body patched by the earlier version of this file carries the account lock
    -- without the orders lock in front of it. Skipping it would leave the one
    -- lock order this file exists to fix half installed, so say so instead.
    IF position('PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE;' in v_def) = 0 THEN
      RAISE EXCEPTION '904: confirm_handoff carries the account lock without the orders lock that must precede it. This database was patched by an earlier version of 904 and its body has to be replaced, not skipped; nothing has been changed by this attempt';
    END IF;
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
  IF position('array_agg(s.id) INTO v_ob_row_ids' in v_def) = 0 THEN
    RAISE EXCEPTION '904 postcheck: the scan does not lock its set in one statement';
  END IF;
  -- 894's list puts orders at the head of the global order, and the reassignment
  -- trigger is why it has to stay there: it runs AFTER an orders row is written,
  -- so it holds that row and takes the obligation second (907:519). The scan must
  -- reach the orders rows of its set before the obligations, or the two paths meet
  -- on the same two rows in opposite orders.
  IF position('-- 904:ORDERS:START' in v_def) = 0 THEN
    RAISE EXCEPTION '904 postcheck: the scan does not lock the orders rows of its set';
  END IF;
  IF position('-- 904:ORDERS:START' in v_def) > position('array_agg(s.id) INTO v_ob_row_ids' in v_def) THEN
    RAISE EXCEPTION '904 postcheck: the scan locks its obligations before the orders rows they carry';
  END IF;
  IF position('array_agg(s.id) INTO v_ob_row_ids' in v_def) > position('_driver_insurance_release' in v_def) THEN
    RAISE EXCEPTION '904 postcheck: the scan still takes the account before it locks its set';
  END IF;
  IF position('FOR UPDATE LOOP' in v_def) > 0 THEN
    RAISE EXCEPTION '904 postcheck: the scan still has a FOR ... FOR UPDATE loop';
  END IF;

  -- 894's rule, checked where it is easiest to lose: the account is taken once,
  -- ahead of the loop, so it is ahead of every wallet the loop posts.
  IF position('-- 904:ACCOUNT:START' in v_def) = 0 THEN
    RAISE EXCEPTION '904 postcheck: the scan does not take the captain''s account before its loop';
  END IF;
  IF position('-- 904:ACCOUNT:START' in v_def) > position('public._749_settle_obligation' in v_def) THEN
    RAISE EXCEPTION '904 postcheck: the scan takes the account after the first wallet, which is the order 894''s header forbids';
  END IF;

  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('public.driver_insurance_accounts a' in v_def) = 0 THEN
    RAISE EXCEPTION '904 postcheck: confirm_handoff does not lock the account';
  END IF;
  IF position('PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE;' in v_def) = 0
     OR position('PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE;' in v_def)
        > position('PERFORM 1 FROM public.driver_obligations' in v_def) THEN
    RAISE EXCEPTION '904 postcheck: confirm_handoff does not take the orders row before the obligation';
  END IF;
  IF position('public.driver_insurance_accounts a' in v_def) > position('SELECT * INTO h FROM public.direct_handoffs' in v_def) THEN
    RAISE EXCEPTION '904 postcheck: confirm_handoff still takes the handoff row before the account';
  END IF;
  -- The refusal a merchant meets when the order and its handover name different
  -- captains has to keep saying why, and it has to keep running before any lock
  -- and again after the handoff row is locked. A later edit that drops either
  -- call, or turns the refusal back into a bare exception, passes every other
  -- check in this file.
  IF (length(v_def) - length(replace(v_def, '_904_handoff_refusal(p_order_id, v_settles)', '')))
     / length('_904_handoff_refusal(p_order_id, v_settles)') <> 2 THEN
    RAISE EXCEPTION '904 postcheck: confirm_handoff does not run the mismatch rule both before any lock and after the handoff row is locked';
  END IF;
  IF to_regprocedure('public._904_handoff_refusal(uuid, boolean)') IS NULL THEN
    RAISE EXCEPTION '904 postcheck: the mismatch rule is not installed';
  END IF;
  IF position('COMPLAINT_OPEN' in pg_get_functiondef('public._904_handoff_refusal(uuid,boolean)'::regprocedure)) = 0
     OR position('CAPTAIN_CHANGED' in pg_get_functiondef('public._904_handoff_refusal(uuid,boolean)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '904 postcheck: the captain-mismatch refusal no longer tells the caller why';
  END IF;
  IF position('IF NOT p_settles THEN RETURN NULL; END IF;' in pg_get_functiondef('public._904_handoff_refusal(uuid,boolean)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '904 postcheck: the mismatch rule can refuse a confirmation that settles nothing';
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
  -- One row, not four independent minima: the count and the three identifiers
  -- are aggregated in one statement ordered by the same key, so the order and
  -- both captains the message names always describe the same mismatch. Three
  -- separate min() calls could each come from a different row.
  SELECT count(*),
         (array_agg(m.order_id::text ORDER BY m.order_id))[1],
         (array_agg(m.h_driver::text ORDER BY m.order_id))[1],
         (array_agg(m.o_driver::text ORDER BY m.order_id))[1]
    INTO v_n, v_row, v_h, v_o
    FROM (SELECT h.order_id, h.driver_id AS h_driver, o.driver_id AS o_driver
            FROM public.direct_handoffs h
            JOIN public.driver_obligations o
              ON o.order_id = h.order_id AND o.kind = 'goods'
           WHERE h.driver_id IS DISTINCT FROM o.driver_id
             AND o.status = 'open'
             AND h.state NOT IN ('complaint', 'resolved')
             AND EXISTS (SELECT 1 FROM public.driver_insurance_reservations r
                          WHERE r.order_id = h.order_id AND r.status = 'held')
             AND ((h.merchant_confirmed_at IS NULL AND h.driver_confirmed_at IS NOT NULL)
               OR (h.driver_confirmed_at IS NULL AND h.merchant_confirmed_at IS NOT NULL))) m;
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
