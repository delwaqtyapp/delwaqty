-- 1347: confirm_handoff takes the global lock order, and a carried shortfall is
--       not payable by it. One migration, three findings, one editor per body.
--
-- WHY THIS FILE EXISTS AT ALL, AND WHY IT IS NOT THREE.
--
-- Three open changes patched the same functions with string replacements and
-- could not coexist: #807's 1267 patched confirm_handoff and the QR scan, #845
-- patched confirm_handoff and 894's header, and #1675's 1316 patched
-- confirm_handoff again. 1267 and #845 rewrite the same DECLARE line of
-- confirm_handoff, and 1316 rewrites that same line a third way, so whichever
-- landed second would have found its anchor changed and refused by design - each
-- of them says so in its own exception text. A queue where every landing
-- invalidates the next is not a queue that drains.
--
-- There is a second reason neither could have worked even with matching anchors,
-- and it is not visible in a PR title: #844 and #845 do not add a migration.
-- They edit 749_settlement_fix.sql and 894_handoff_settlement.sql in place. Both
-- are applied in production (applied through 1290), and the applier's registry
-- number is what decides applied-ness, so an edit to an applied file never
-- reaches the database it is meant to fix, while CI - which applies the chain
-- from scratch - sees the edited body and goes green. The tree and production
-- would have disagreed. That is why the content of those PRs is carried here as
-- a new file rather than merged.
--
-- The one exception is 894's header, which this file corrects IN PLACE, in the
-- same commit. A comment changes nothing in a deployed body, so the tree and
-- production cannot disagree about it, and the sentence it corrects is wrong on
-- master right now.
--
--
-- WHAT THIS FILE CHANGES
--
--   1. confirm_handoff is replaced outright, not patched. The body this file
--      installs takes the global lock order 894's header states, with the orders
--      row at its head: orders, the goods obligation, the captain's insurance
--      account, the insurance reservation, then the handoff row. Before this
--      file it took the obligation and the handoff row first and reached the
--      insurance pair only inside the settlement, which is the reversal 894's
--      header names in as many words.
--      It also carries 1316's rule: a carried shortfall is not payable by this
--      door. 1256 carries a short-paid remittance as a second, open goods
--      obligation on the same order, and this door settled whichever goods row
--      was open - closing, at its full amount, a debt created by cash that never
--      arrived, through a door that holds no receipt for money. It now leaves
--      that row open and owed and says so in its answer.
--
--   2. captain_confirm_remittance_qr locks the orders rows and the whole open
--      obligation set before it takes the captain's insurance account, once,
--      ahead of every wallet. This is #807's 1267, unchanged except for the
--      tiebreaker in point 3.
--
--   3. merchant_stop_remittance and admin_settle_from_insurance take the orders
--      row before the obligation, and the scan's set lock is ordered by
--      due_at, created_at, id. The id is #844's: a sort on two columns that are
--      not unique is not a stable order, and two sessions locking the same set
--      in different orders deadlock without either of them being wrong.
--      Both signatures the loop names are the installed ones, and the chain is
--      what proved it: admin_settle_from_insurance takes (uuid, text), not the
--      single argument this file first named, and the cast to regprocedure
--      refused the file outright at 850d5f75f rather than skipping the entry.
--      That refusal is the behaviour wanted from a cast in this loop - a loop
--      that cannot name its function has to stop, because a loop that skipped
--      the entry would leave the patch unapplied and the job green. The
--      postcheck holds each signature in its own variable and names it in its
--      refusal, rather than passing the definition it just read: a refusal that
--      prints a whole body buries the reason it refused.
--
--
-- THE PIN, AND HOW IT WAS DERIVED, BECAUSE IT WAS NOT DERIVED THE WAY 1344's WAS.
--
-- 1344 pinned the bytes of an applied file. confirm_handoff has no applied file:
-- its deployed body is 533's body with 894's three replacements, then 896's one,
-- then 907's one, applied in that order. So the pre-image was reconstructed by
-- replaying those five replacements with the migrations' own anchor and
-- replacement strings, and every anchor matched the reconstructed body exactly
-- once - which is the same assertion each of those migrations makes at apply
-- time. The result was checked against 894's, 896's and 907's own postcheck
-- tokens; all are present, including the release's COALESCE onto the reservation
-- row that 907 added.
--
-- That reconstruction is a claim about a database, not a reading of one. So the
-- guard below refuses with all three values in the exception text - the body it
-- replaces, the body it installs, and the body it found - and the first CI run
-- settles any drift in one line instead of a second guess. It accepts the
-- post-image as well, so applying this file twice is not a hard failure.
--
--
-- WHAT IS NOT HERE.
--
-- The `driver_id <> v_d` family - a NULL driver id makes the comparison NULL
-- rather than true, so an unassigned order never refuses - is live on master in
-- five functions. It is a different defect with a different failure mode and it
-- is re-cut as its own PR; one migration gets one subject. 894's header rewrite
-- from #845 is carried in place, and the "fix is in flight" sentence is deleted
-- rather than left standing next to a body that no longer needs it.
--
-- THE GUARD'S PROOF DOES NOT YET TARGET THIS FILE, AND THAT IS A DEBT.
--
-- 1316's carried-shortfall guard arrives here from #1675, and its proof that the
-- guard can fire lives on #1676 - a mutant whose target is the body 1316 would
-- have installed. That body is not the one this file deploys, so the moment this
-- file lands, #1676 mutates nothing. The guard is therefore carried unproven: its
-- logic is unchanged from 1316, but nothing has yet been seen to make it fail in
-- the body installed here. #1676 is re-cut against this file and stays open until
-- it is, and until then "the carried guard works" is a claim with no mutant
-- behind it.
--
-- What this file does change about that guard is where it lives and what locks it
-- takes, and that is where a review of this file should spend its attention: the
-- five locks in the order 894's header states, the carried check reading
-- carried_at with the row it locks, and the ordinary handoff still settling.
--
--
--
-- THE TEST. supabase/tests/1347_confirm_handoff_lock_order_test.sql builds a
-- handoff on the real path and asserts four things: the order the rows are taken
-- in, that a carried shortfall is left open and owed, that an ordinary handoff
-- still settles, and that the second apply of this file is a notice and not a
-- failure. Its header says which of those has been executed and which has not.
--
-- PRODUCED BY: money chain lane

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
  -- 1347:ORDERS:START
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
  -- 1347:ORDERS:END
  SELECT array_agg(s.id) INTO v_ob_row_ids FROM (
    SELECT id FROM public.driver_obligations
     WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
     ORDER BY due_at ASC, created_at ASC, id ASC FOR UPDATE) s;
  -- 1347:ACCOUNT:START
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
    RAISE EXCEPTION '1347: the open set changed between the read and the locks, so the set about to be settled is not the set whose orders rows are held. Nothing has been taken and the token is still unused; scan again';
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
  -- 1347:ACCOUNT:END
  FOREACH v_ob_row_id IN ARRAY COALESCE(v_ob_row_ids, ARRAY[]::uuid[]) LOOP
    SELECT * INTO ob FROM public.driver_obligations WHERE id = v_ob_row_id;$q$;

  -- The loop tail is 896's to patch, not this file's: 896 is on master and raises
  -- on the same condition (the part of the token that landed on nothing), so a
  -- second patch here would collide with it - the anchor it replaces no longer
  -- exists after 896, and 1347 would abort on its own deploy.
  v_qr_full_b constant text := $q$  END LOOP;

  -- 1347: the token is marked used before the loop, and the amount was compared
  -- with the open set before that. The set is locked only when the loop starts,
  -- so an obligation that leaves it in between - a reassignment is one way -
  -- leaves part of the token unapplied while the token is already spent and the
  -- caller is told ok. Rescanning then answers 'already', so the captain is short
  -- and nothing says so. Raising rolls the whole scan back, used_at included:
  -- nothing is settled, the token stays usable, and the next scan sees the set as
  -- it is. A partial application is worse than a refusal.
  IF v_cash_left > 0 THEN
    RAISE EXCEPTION '1347: one of these orders changed while the token was being scanned, so nothing was taken and nothing was settled (% of % left unapplied). The token is still unused; scan again', round(v_cash_left, 2), tok.amount;
  END IF;

  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;$q$;

  -- 894's lock pair inside confirm_handoff: obligation, then the handoff row
  v_hf_lock_a constant text := $q$  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$q$;
  v_hf_lock_b constant text := $q$  -- 1347:START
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
    v_refusal := public._1347_handoff_refusal(p_order_id, v_settles);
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
    v_refusal := public._1347_handoff_refusal(p_order_id, v_settles);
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
  -- 1347:END$q$;

  -- ── 1347: the confirm_handoff body, and the two md5s that bound it ────────
  -- md5(prosrc) of the deployed body, reconstructed from 533 with 894's three
  -- replacements, 896's and 907's applied in that order. The post value is
  -- md5(prosrc) of the body below, so the guard can tell "already installed"
  -- from "a body I did not measure".
  v_ch_pre_md5  constant text := '0be9510a07249f5bde51903bf3cd704b';
  v_ch_post_md5 constant text := '56872422cb4e72ba073f64d71d20c6d6';
  v_ch_body constant text := $ch$CREATE OR REPLACE FUNCTION public.confirm_handoff(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;
  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;   -- 894
  v_settles boolean; v_refusal jsonb; v_ob_carried_at timestamptz; v_res_drv uuid;   -- 1347
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;

  -- ── 1347: the lock order, highest first ──────────────────────────────────
  -- 894's global order with orders at its head: the orders row, the goods
  -- obligation, the captain's insurance account, the insurance reservation,
  -- then the handoff row. This function took the obligation and the handoff row
  -- first and reached the insurance pair only inside the settlement below, and
  -- 894's header said so in as many words ("This order is not yet taken by
  -- confirm_handoff ... the fix is in flight, and this line goes with it").
  -- That sentence is corrected in 894's own header by this file.
  --
  -- Why the orders row comes first: ab_order_driver_insurance_reserve is an
  -- AFTER trigger on public.orders (749:4401), so the transaction that fires it
  -- already holds that orders row and takes the obligation second (907:519). A
  -- confirmation that took the obligation first and reached the orders row
  -- later, through the commission post (616:195), would meet that trigger head
  -- on. The same reason puts the orders rows at the head of the QR scan's set.
  --
  -- Why the handoff row is last: 894's list ranks direct_handoffs below the
  -- insurance pair, and every other settlement path takes the pair before the
  -- handoff row. Two orders over the same two rows is the deadlock the list
  -- exists to prevent.
  --
  -- Would this call settle? Settlement is the second confirmation: the caller
  -- has not confirmed and the other side has. It also carries participation,
  -- because only a party can be the side that settles. Computed once: the
  -- account lock below and the mismatch refusal both read this variable, so the
  -- rule is stated in one place instead of twice. A complaint is not excluded:
  -- the refusal below answers a complaint in its own words. Only a resolved
  -- handoff is out, because that one is finished business and settles nothing.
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
  -- needs no lock to be right, and taking another captain's account in order to
  -- discover it would queue that captain's work behind a call that can never
  -- settle. A first confirmation moves no money, so the same mismatch does not
  -- stop it - the acknowledgement is the party's own statement, and refusing it
  -- would leave them with nothing to do about a row only an operator can repair.
  v_refusal := public._1347_handoff_refusal(p_order_id, v_settles);
  IF v_refusal IS NOT NULL THEN RETURN v_refusal; END IF;

  -- 1. the orders row
  PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE;
  -- 2. the goods obligation, every row of it, not only the open one: the
  --    settle block below locks the open row again and a row that changes
  --    status in between must not be taken here and missed there.
  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  -- 3. the captain, read unlocked before the pair. The reservation row is the
  --    row a reassign moves - order_id is UNIQUE on driver_insurance_reservations
  --    and 749's take-over updates it (749:1437-1445) - so it names the current
  --    captain when it exists, and 907 made the release resolve the captain the
  --    same way. The handoff row is the fallback, for an order with no hold.
  SELECT r.driver_id INTO v_drv FROM public.driver_insurance_reservations r
   WHERE r.order_id = p_order_id AND r.status = 'held' LIMIT 1;
  IF v_drv IS NULL THEN
    SELECT hh.driver_id INTO v_drv FROM public.direct_handoffs hh WHERE hh.order_id = p_order_id;
  END IF;
  -- 4. the captain's insurance account, before any wallet and before the
  --    reservation. The gate is about the cost of the lock, not its order: the
  --    account row is one per captain and shared by every order and shop he
  --    works, so a call that moves nothing must not take it.
  IF v_settles AND v_drv IS NOT NULL THEN
    PERFORM 1 FROM public.driver_insurance_accounts a
     WHERE a.driver_id = v_drv
       FOR UPDATE;
  END IF;
  -- 5. the insurance reservation
  PERFORM 1 FROM public.driver_insurance_reservations r
   WHERE r.order_id = p_order_id AND r.status = 'held' FOR UPDATE;
  -- The reservation is locked now, so its captain cannot move again while this
  -- call runs. If it moved between the unlocked read and the lock, the account
  -- taken above is the wrong captain's and the release below would take the
  -- right one after the reservation - the pair in the other order. Refuse
  -- instead: a reassign racing a confirmation is a handoff whose captain and
  -- whose obligation disagree, which is the case the refusal above exists for.
  IF v_settles THEN
    SELECT r.driver_id INTO v_res_drv FROM public.driver_insurance_reservations r
     WHERE r.order_id = p_order_id AND r.status = 'held' LIMIT 1;
    IF v_res_drv IS NOT NULL AND v_res_drv IS DISTINCT FROM v_drv THEN
      RAISE EXCEPTION '1347: the insurance reservation for this order moved to another captain while this confirmation was taking its locks, so the account already taken is not the account this settlement will release. Nothing has been charged. Call again';
    END IF;
  END IF;
  -- 6. the handoff row, last
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_is_m := EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = h.merchant_id AND m.owner_user_id = v_uid);
  v_is_d := EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = h.driver_id AND d.user_id = v_uid);
  IF NOT v_is_m AND NOT v_is_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF h.state IN ('complaint', 'resolved') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
  -- v_settles is recomputed against the locked row before the second refusal.
  -- The first answer was read unlocked, and the other side's confirmation can
  -- commit in between: this call would then settle while the variable still said
  -- it would not, the refusal would answer NULL for a call that does not settle,
  -- and the mismatch it exists to stop would post commissions for one captain
  -- and release for another.
  SELECT (h.state <> 'resolved') AND (
           (h.merchant_confirmed_at IS NULL AND h.driver_confirmed_at IS NOT NULL
            AND EXISTS (SELECT 1 FROM public.merchants m3
                         WHERE m3.id = h.merchant_id AND m3.owner_user_id = auth.uid()))
        OR (h.driver_confirmed_at IS NULL AND h.merchant_confirmed_at IS NOT NULL
            AND EXISTS (SELECT 1 FROM public.drivers d3
                         WHERE d3.id = h.driver_id AND d3.user_id = auth.uid())))
    INTO v_settles;
  v_refusal := public._1347_handoff_refusal(p_order_id, v_settles);
  IF v_refusal IS NOT NULL THEN RETURN v_refusal; END IF;
  -- A call that only became a settling one at the locked read has not taken the
  -- captain's account yet, and the settlement below posts wallets: take it here,
  -- before them, so the rule holds for this path too.
  IF v_settles AND v_drv IS NOT NULL THEN
    PERFORM 1 FROM public.driver_insurance_accounts a
     WHERE a.driver_id = v_drv
       FOR UPDATE;
  END IF;

  UPDATE public.direct_handoffs SET
    merchant_confirmed_at = CASE WHEN v_is_m THEN COALESCE(merchant_confirmed_at, now()) ELSE merchant_confirmed_at END,
    driver_confirmed_at = CASE WHEN v_is_d THEN COALESCE(driver_confirmed_at, now()) ELSE driver_confirmed_at END
   WHERE order_id = p_order_id
  RETURNING * INTO h;
  UPDATE public.direct_handoffs SET state = CASE
      WHEN h.merchant_confirmed_at IS NOT NULL AND h.driver_confirmed_at IS NOT NULL THEN 'both_confirmed'
      WHEN h.merchant_confirmed_at IS NOT NULL THEN 'merchant_confirmed' ELSE 'driver_confirmed' END
   WHERE order_id = p_order_id;
  -- 894 (the 833 hook from 749's design note): both sides confirmed the
  -- handover, so the order's goods obligation settles here and the commission
  -- is charged once, through the same primitive the QR scan uses. A
  -- half-confirmed handoff never reaches this block.
  SELECT state, driver_id INTO v_state, v_drv FROM public.direct_handoffs WHERE order_id = p_order_id;
  IF v_state = 'both_confirmed' THEN
    SELECT id, amount, carried_at INTO v_ob_id, v_ob_amount, v_ob_carried_at
      FROM public.driver_obligations
     WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
     FOR UPDATE;
    -- 1347 (from 1316): a carried row is a debt created after this handoff was
    -- already confirmed - the cash that did not arrive when the captain settled
    -- short. This door records goods changing hands and holds no receipt for
    -- money, so it leaves that row open and owed, and it says so in its answer
    -- instead of reporting a settlement it did not make. The doors that record
    -- money received close it: the remittance QR, merchant_stop_remittance in
    -- cash mode, and the merchant's own confirmation of payment.
    IF v_ob_id IS NOT NULL AND v_ob_carried_at IS NOT NULL THEN
      RETURN jsonb_build_object('ok', true, 'settled', false,
                                'carried_shortfall_open', v_ob_amount,
                                'obligation_id', v_ob_id);
    END IF;
    IF v_ob_id IS NOT NULL THEN
      IF v_drv IS NOT NULL THEN
        PERFORM 1 FROM public.driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE;
      END IF;
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);
      -- the order's insurance hold is the captain's money, and an order that is
      -- settled must not keep holding it (review on #759). The QR path releases
      -- it in the same breath; this path settles the same obligation, so it
      -- releases it too. _driver_insurance_release is idempotent.
      IF v_drv IS NOT NULL THEN
        PERFORM public._driver_insurance_release(
          COALESCE((SELECT rr.driver_id FROM public.driver_insurance_reservations rr
                     WHERE rr.order_id = p_order_id), v_drv), p_order_id);
      END IF;
      RETURN jsonb_build_object('ok', true, 'settled', true, 'settled_amount', v_ob_amount);
    END IF;
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$function$;$ch$;

BEGIN
  -- ── 1. the scan ──────────────────────────────────────────────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('v_ob_row_ids uuid[]' in v_def) > 0 THEN
    RAISE NOTICE '1347: the scan already locks its set first';
  ELSE
    IF position(v_qr_decl_a in v_def) = 0 THEN
      RAISE EXCEPTION '1347: the scan''s DECLARE anchor is not in the deployed body. This file must run after 749; nothing has been changed by this attempt';
    END IF;
    v_new := replace(v_def, v_qr_decl_a, v_qr_decl_b);
    IF position(v_qr_loop_a in v_new) = 0 THEN
      RAISE EXCEPTION '1347: the scan''s loop header is not in the deployed body. This file must run after 749; nothing has been changed by this attempt';
    END IF;
    v_new := replace(v_new, v_qr_loop_a, v_qr_loop_b);

    -- the replacement must be in the body exactly once, and the account lock
    -- must come after the set lock, or the install refuses
    IF (length(v_new) - length(replace(v_new, 'FOREACH v_ob_row_id IN ARRAY', ''))) / length('FOREACH v_ob_row_id IN ARRAY') <> 1 THEN
      RAISE EXCEPTION '1347: the scan patch did not land exactly once; nothing has been changed by this attempt';
    END IF;
    EXECUTE v_new;
    RAISE NOTICE '1347: captain_confirm_remittance_qr locks its open set before the account';
  END IF;

  -- ── 2a. the mismatch rule, in one place ─────────────────────────────────
  EXECUTE $c$
CREATE OR REPLACE FUNCTION public._1347_handoff_refusal(p_order uuid, p_settles boolean)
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
  EXECUTE 'REVOKE ALL ON FUNCTION public._1347_handoff_refusal(uuid, boolean) FROM PUBLIC, anon, authenticated';

  -- ── 2. confirm_handoff: one body, one editor ────────────────────────────
  -- Replaced outright rather than patched. Three changes had splices queued
  -- against this function and two of them rewrote the same DECLARE line, so the
  -- only shape that can carry all three is a file that owns the body.
  DECLARE
    v_ch_now text;
  BEGIN
    SELECT md5(prosrc) INTO v_ch_now FROM pg_proc
     WHERE oid = 'public.confirm_handoff(uuid)'::regprocedure;
    IF v_ch_now = v_ch_post_md5 THEN
      RAISE NOTICE '1347: confirm_handoff is already the body this file installs';
    ELSIF v_ch_now IS DISTINCT FROM v_ch_pre_md5 THEN
      RAISE EXCEPTION '1347: the deployed confirm_handoff is neither the body this file replaces (md5 %) nor the body it installs (md5 %); it is md5 %. This file will not replace a body it did not measure; nothing has been changed by this attempt', v_ch_pre_md5, v_ch_post_md5, v_ch_now;
    ELSE
      EXECUTE v_ch_body;
      RAISE NOTICE '1347: confirm_handoff takes the orders row, the obligation, the account, the reservation, then the handoff row';
    END IF;
  END;

  -- ── 3. the two settle paths take the orders row before the obligation ────
  -- #844's other two call sites, re-cut here because #844 edited an applied
  -- file and could not have reached production. The body that is patched is the
  -- one that is deployed, and for merchant_stop_remittance that is 907's: 907
  -- renamed 749's four-argument body to five arguments and inserted its
  -- expected-captain guard, so a patch anchored on 749's file would land on a
  -- function that is no longer installed. Anyone comparing this against 749
  -- will see the difference and should read 907 first.
  --
  -- The orders row is taken with a subquery rather than a variable: an
  -- obligation's order_id is set at insert and never updated, so the unlocked
  -- read cannot move under the lock, and a variable here would mean a DECLARE
  -- anchor in a body this file does not own.
  DECLARE
    v_ok_fn text[] := ARRAY['public.merchant_stop_remittance(uuid,numeric,text,text,uuid)',
                            'public.admin_settle_from_insurance(uuid,text)'];
    v_ok_fn_one text;
    v_ok_def text;
    v_ok_anchor constant text := '  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;';
    v_ok_new constant text := '  -- 1347: the orders row, then the obligation. admin_settle_customer_refusal
  -- takes the orders row first and the captain''s account after it; a settle
  -- that locked the obligation first and asked for the order afterwards would
  -- hold one row the other path locks second and wait for the row it locks
  -- first - one pair of rows in two orders, which is a deadlock, not a wait.
  PERFORM 1 FROM public.orders o
   WHERE o.id = (SELECT ob2.order_id FROM public.driver_obligations ob2
                  WHERE ob2.id = p_obligation_id)
     FOR UPDATE;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;';
  BEGIN
    FOREACH v_ok_fn_one IN ARRAY v_ok_fn LOOP
      v_ok_def := pg_get_functiondef(v_ok_fn_one::regprocedure);
      IF position('-- 1347: the orders row, then the obligation' in v_ok_def) > 0 THEN
        RAISE NOTICE '1347: % already takes the orders row first', v_ok_fn_one;
        CONTINUE;
      END IF;
      IF (length(v_ok_def) - length(replace(v_ok_def, v_ok_anchor, ''))) / length(v_ok_anchor) <> 1 THEN
        RAISE EXCEPTION '1347: the obligation lock appears in % a number of times other than once, so this file will not guess at a body it does not recognise; nothing has been changed by this attempt', v_ok_fn_one;
      END IF;
      EXECUTE replace(v_ok_def, v_ok_anchor, v_ok_new);
      RAISE NOTICE '1347: % takes the orders row before the obligation', v_ok_fn_one;
    END LOOP;
  END;

  -- ── postcheck: read both bodies back and assert the order ────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('array_agg(s.id) INTO v_ob_row_ids' in v_def) = 0 THEN
    RAISE EXCEPTION '1347 postcheck: the scan does not lock its set in one statement';
  END IF;
  -- 894's list puts orders at the head of the global order, and the reassignment
  -- trigger is why it has to stay there: it runs AFTER an orders row is written,
  -- so it holds that row and takes the obligation second (907:519). The scan must
  -- reach the orders rows of its set before the obligations, or the two paths meet
  -- on the same two rows in opposite orders.
  IF position('-- 1347:ORDERS:START' in v_def) = 0 THEN
    RAISE EXCEPTION '1347 postcheck: the scan does not lock the orders rows of its set';
  END IF;
  IF position('-- 1347:ORDERS:START' in v_def) > position('array_agg(s.id) INTO v_ob_row_ids' in v_def) THEN
    RAISE EXCEPTION '1347 postcheck: the scan locks its obligations before the orders rows they carry';
  END IF;
  IF position('array_agg(s.id) INTO v_ob_row_ids' in v_def) > position('_driver_insurance_release' in v_def) THEN
    RAISE EXCEPTION '1347 postcheck: the scan still takes the account before it locks its set';
  END IF;
  IF position('FOR UPDATE LOOP' in v_def) > 0 THEN
    RAISE EXCEPTION '1347 postcheck: the scan still has a FOR ... FOR UPDATE loop';
  END IF;

  -- 894's rule, checked where it is easiest to lose: the account is taken once,
  -- ahead of the loop, so it is ahead of every wallet the loop posts.
  IF position('-- 1347:ACCOUNT:START' in v_def) = 0 THEN
    RAISE EXCEPTION '1347 postcheck: the scan does not take the captain''s account before its loop';
  END IF;
  IF position('-- 1347:ACCOUNT:START' in v_def) > position('public._749_settle_obligation' in v_def) THEN
    RAISE EXCEPTION '1347 postcheck: the scan takes the account after the first wallet, which is the order 894''s header forbids';
  END IF;

  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('public.driver_insurance_accounts a' in v_def) = 0 THEN
    RAISE EXCEPTION '1347 postcheck: confirm_handoff does not lock the account';
  END IF;
  IF position('PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE;' in v_def) = 0
     OR position('PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE;' in v_def)
        > position('PERFORM 1 FROM public.driver_obligations' in v_def) THEN
    RAISE EXCEPTION '1347 postcheck: confirm_handoff does not take the orders row before the obligation';
  END IF;
  IF position('public.driver_insurance_accounts a' in v_def) > position('SELECT * INTO h FROM public.direct_handoffs' in v_def) THEN
    RAISE EXCEPTION '1347 postcheck: confirm_handoff still takes the handoff row before the account';
  END IF;
  -- The refusal a merchant meets when the order and its handover name different
  -- captains has to keep saying why, and it has to keep running before any lock
  -- and again after the handoff row is locked. A later edit that drops either
  -- call, or turns the refusal back into a bare exception, passes every other
  -- check in this file.
  IF (length(v_def) - length(replace(v_def, '_1347_handoff_refusal(p_order_id, v_settles)', '')))
     / length('_1347_handoff_refusal(p_order_id, v_settles)') <> 2 THEN
    RAISE EXCEPTION '1347 postcheck: confirm_handoff does not run the mismatch rule both before any lock and after the handoff row is locked';
  END IF;
  IF to_regprocedure('public._1347_handoff_refusal(uuid, boolean)') IS NULL THEN
    RAISE EXCEPTION '1347 postcheck: the mismatch rule is not installed';
  END IF;
  IF position('COMPLAINT_OPEN' in pg_get_functiondef('public._1347_handoff_refusal(uuid,boolean)'::regprocedure)) = 0
     OR position('CAPTAIN_CHANGED' in pg_get_functiondef('public._1347_handoff_refusal(uuid,boolean)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1347 postcheck: the captain-mismatch refusal no longer tells the caller why';
  END IF;
  IF position('IF NOT p_settles THEN RETURN NULL; END IF;' in pg_get_functiondef('public._1347_handoff_refusal(uuid,boolean)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1347 postcheck: the mismatch rule can refuse a confirmation that settles nothing';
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
    RAISE EXCEPTION '1347: handoff % is one of % live handoff row(s) whose captain (%) is not the captain its open goods obligation names (%). A settling call would lock the obligation''s captain and release the handoff''s, so the lock order this file installs would be wrong for it. Put the handoff and the obligation on the same captain and run this file again', v_row, v_n, v_h, v_o;
  END IF;
  SELECT count(*), string_agg(DISTINCT h.order_id::text, ', ')
    INTO v_n, v_list
    FROM public.direct_handoffs h
    JOIN public.driver_obligations o
      ON o.order_id = h.order_id AND o.kind = 'goods'
   WHERE h.driver_id IS DISTINCT FROM o.driver_id;
  IF v_n > 0 THEN
    RAISE NOTICE '1347: % handoff row(s) name a captain other than their goods obligation''s (for example %). No settling call can reach them, so they do not block this deploy; they are reported so they can be fixed at the operator''s own pace.', v_n, left(v_list, 200);
  END IF;

  -- ── postchecks for what this file adds ───────────────────────────────────
  DECLARE
    v_pc text;
    v_pc_n int;
    v_pc_fn text;
  BEGIN
    v_pc := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
    IF position('carried_shortfall_open' in v_pc) = 0 THEN
      RAISE EXCEPTION '1347 postcheck: confirm_handoff does not name the open carried shortfall in its answer, so a client is still told a carried debt was settled';
    END IF;
    IF position('v_ob_carried_at IS NOT NULL' in v_pc) = 0 THEN
      RAISE EXCEPTION '1347 postcheck: confirm_handoff does not refuse a carried row';
    END IF;
    -- the ordinary path has to survive: a body that refused every handoff would
    -- satisfy the two checks above and break the door this function exists for
    v_pc_n := (length(v_pc) - length(replace(v_pc, '_749_settle_obligation(v_ob_id', ''))) / length('_749_settle_obligation(v_ob_id');
    IF v_pc_n <> 1 THEN
      RAISE EXCEPTION '1347 postcheck: the ordinary handoff settlement appears in confirm_handoff % times, not once', v_pc_n;
    END IF;
    IF position('handoff_confirmed' in v_pc) = 0 OR position('''already'', true' in v_pc) = 0 THEN
      RAISE EXCEPTION '1347 postcheck: confirm_handoff lost its ordinary settlement or its already-confirmed answer';
    END IF;
    -- the lock order, by position, in the body that was installed
    IF position('PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE' in v_pc) = 0
       OR position('PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = ''goods'' FOR UPDATE' in v_pc) = 0
       OR position('PERFORM 1 FROM public.driver_insurance_accounts a' in v_pc) = 0
       OR position('PERFORM 1 FROM public.driver_insurance_reservations r
   WHERE r.order_id = p_order_id AND r.status = ''held'' FOR UPDATE' in v_pc) = 0
       OR position('SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE' in v_pc) = 0 THEN
      RAISE EXCEPTION '1347 postcheck: one of the five locks is missing from confirm_handoff, so the order this file installs cannot be read off the body';
    END IF;
    IF position('PERFORM 1 FROM public.orders o WHERE o.id = p_order_id FOR UPDATE' in v_pc)
       > position('PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = ''goods'' FOR UPDATE' in v_pc) THEN
      RAISE EXCEPTION '1347 postcheck: confirm_handoff takes the obligation before the orders row';
    END IF;
    IF position('PERFORM 1 FROM public.driver_insurance_accounts a' in v_pc)
       > position('PERFORM 1 FROM public.driver_insurance_reservations r
   WHERE r.order_id = p_order_id AND r.status = ''held'' FOR UPDATE' in v_pc) THEN
      RAISE EXCEPTION '1347 postcheck: confirm_handoff takes the reservation before the account';
    END IF;
    IF position('PERFORM 1 FROM public.driver_insurance_reservations r
   WHERE r.order_id = p_order_id AND r.status = ''held'' FOR UPDATE' in v_pc)
       > position('SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE' in v_pc) THEN
      RAISE EXCEPTION '1347 postcheck: confirm_handoff takes the handoff row before the insurance pair';
    END IF;

    -- the two settle paths, read back
    FOREACH v_pc_fn IN ARRAY ARRAY['public.merchant_stop_remittance(uuid,numeric,text,text,uuid)',
                                   'public.admin_settle_from_insurance(uuid,text)'] LOOP
      v_pc := pg_get_functiondef(v_pc_fn::regprocedure);
      IF position('-- 1347: the orders row, then the obligation' in v_pc) = 0 THEN
        RAISE EXCEPTION '1347 postcheck: % does not take the orders row before the obligation', v_pc_fn;
      END IF;
      IF position('PERFORM 1 FROM public.orders o' in v_pc)
         > position('SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE' in v_pc) THEN
        RAISE EXCEPTION '1347 postcheck: % still takes the obligation before the orders row', v_pc_fn;
      END IF;
    END LOOP;

    -- the scan's tiebreaker, read back
    v_pc := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
    IF position('ORDER BY due_at ASC, created_at ASC, id ASC FOR UPDATE' in v_pc) = 0 THEN
      RAISE EXCEPTION '1347 postcheck: the scan locks its obligation set in an order that is not total';
    END IF;
  END;

END
$migration$;

