-- 1039_pos_return_commission_credit_when_settled.sql
--
-- 1039 is RESERVED by the keeper, not ALLOCATED: the number is recorded for this file and becomes
-- ALLOCATED when the file is readable on a ref, not on the strength of the number alone. Nothing in
-- this file depends on the number.
--
-- WHAT WAS WRONG
--   _pos_return_commission recomputed a sale's platform commission from the sale
--   total minus what was returned, and it stopped dead when the commission row
--   was already 'settled':
--
--     IF v_pc.status = 'settled' THEN RETURN 'settled'; END IF;
--
--   So a POS sale returned after its commission was settled kept the whole
--   commission in fulfilled_commission. The shop refunded the customer and the
--   platform still counted the commission on that money as collected. 958 wrote
--   this down in its own header and left it open because closing it needs a
--   writer and an answer to "where does the money come back from".
--
-- WHERE THE MONEY COMES BACK FROM: THE NEXT PAYOUT THAT SETTLES THIS MEMBER
--   The collected row is left exactly as it is - it is the only evidence of what
--   was collected, and mutating a settled row destroys the ledger's ability to
--   explain itself to a merchant. Instead the credit is a second row:
--
--     reference_type = 'pos_sale_return', reference_id = the pos_returns header
--     row of THIS return, member_id, commission_rate and currency copied from the
--     sale's row, gross_amount / commission_amount / net_amount all negative,
--     status = 'computed', settlement_id NULL.
--
--   'computed' is the status that makes it come back. After 958 the revenue views
--   count 'settled' as fulfilled, 'computed' as pending, and total as settled plus
--   computed with 'reversed' excluded, so the total nets down immediately. The
--   member payout sweep then takes it: 000_baseline:9188 sets status='settled',
--   settlement_id, fulfilled_at on every row for that member with status 'computed',
--   settlement_id IS NULL and created_at before the period end - it does not filter
--   on reference_type, so a negative row is swept like any other. A 'reversed' row
--   would be invisible to all three figures and fix nothing; a negative 'settled'
--   row would never be swept because it is already settled.
--
--   A merchant with no payout path of its own keeps the credit as 'computed', which
--   is pending - the same place that merchant's own POS commission already sits,
--   since no function settles a merchant row (749:2043). The net is visible either
--   way; this file does not invent a payout path.
--
--   fulfilled_commission keeps the collected figure until a payout nets it. That is
--   the honest reading: it was collected. Showing pending reversals beside the
--   collected figure is a display question, not a ledger one.
--
-- UNDOING THE RETURN IS A ROW, NOT A DELETE
--   cashier_return_undo puts the returned amount back, so the credit the return
--   wrote no longer belongs in the ledger. It is reversed, never removed: the undo
--   appends a positive row against the same return header, status 'computed', with
--   the same rate and currency as the credit it reverses, so the next payout that
--   settles this member nets the two. A row a payout has already netted is history,
--   and deleting it would make the books agree with a payout that has already gone
--   out, which is the more expensive kind of wrong.
--
--   The reversal also carries the settlement the credit was netted into, in
--   platform_commissions.adjusts_settlement_id (1026). That is how an owner looking
--   at a paid cycle sees what changed after it: the settlement row is never touched,
--   and the adjustment sits beside it instead of being folded into it. When the
--   credit was never netted there is no settlement to name and the link is NULL.
--
--   This is why the delete-and-refuse pair is gone. A delete was the only thing the
--   old RETURN_CREDIT_SETTLED refusal existed to protect, and a refusal that exists
--   to protect a delete has no reason to exist once there is no delete. The undo no
--   longer touches a row the payout finalizer is reading, so the window the reviewer
--   found - a delete committing between the finalizer's read and its settlement
--   update, leaving the payout understated - cannot open at all.
--
--   Undoing a return whose credit predates this file writes nothing, because there
--   is no credit row to reverse. That is the truth about that return: nothing was
--   credited for it, so nothing comes back.
--
-- THE LINK JOIN IS TOLERANT ON PURPOSE, AND ONLY UNTIL 1027
--   The reversal reads the credit's settlement_id through a LEFT JOIN, so a credit
--   that names a settlement which no longer exists still produces its reversal, with
--   a NULL link, instead of aborting the undo on a data problem that has nothing to
--   do with the return being undone. That tolerance is a decision, not an oversight:
--   the alternative is an undo that fails because of a dangling id somewhere else.
--
--   1027 adds the foreign key from platform_commissions.settlement_id to
--   platform_settlements(id) ON DELETE RESTRICT, which makes a dangling id
--   impossible. Once 1027 is applied and observed, this join becomes a plain join and
--   the test case that pins the NULL link comes out with it - as its own change, not
--   in the commit that adds the constraint, so the two stay attributable.
--
-- ONE RULE FOR BOTH DIRECTIONS, AND WHY IT REPLACED THE MIRROR
--   The credit rows a settled sale carries now always sum to minus the commission the sale
--   recorded on the part that came back:
--
--       target = -(recorded - f(remaining)),   remaining = p_total - p_returned_after
--
--   and every call appends the difference between that and what is already on the books. A
--   return and the undo of a return are the same statement, with the direction carried by
--   p_returned_after. Two defects go with it. The credit is the change in the CUMULATIVE
--   commission rather than the commission on the increment, so two 0.05 returns of a 0.10
--   sale cannot credit 0.02 against the 0.01 the sale recorded. And an undo lands on the
--   commission the returns that REMAIN should carry instead of mirroring a row it may not
--   have written: a 0.10 sale at 10%, returns of 0.05 and 0.03, then the 0.03 undone, must
--   end with the 0.05 return's 0.00 credited. Mirroring ends at -0.01 over three rows; the
--   delta rule ends at 0.00 over two. The test asserts the row count as well as the sum,
--   because the mirroring body reaches the wrong number by doing something rather than
--   nothing and a sum alone can be right for the wrong reason.
--
--   A credit row is linked to its sale through its pos_returns header, so the sum needs that
--   header to exist. When it does not, the body refuses by name rather than treating the
--   uncounted credit as zero: "the header is missing" and "nothing is on the books" are
--   different answers, and only one of them means the sale has already been credited.
--
-- THE PIN IS MEASURED, NOT COMPUTED
--   The five-argument body this file installs is 4574cc7c / 9055, read as md5(prosrc) and
--   length(prosrc) out of pg_proc on PostgreSQL 16.2 after the function was created, not
--   computed from the text of this file. The four-argument body this file replaces measured
--   2c300afe / 6525 the same way, which is the number the review's static reconstruction
--   predicted, so the two methods agree on the body that came before this one.
--
--   This number has moved twice, both times because the body moved and never because it drifted.
--   It was a47cb99d / 8580 while the settled branch's basis was the commission on the sale's
--   original total; it became bb8f12f2 / 9055 when that basis changed to the commission the row
--   recorded; it is 4574cc7c / 9055 now that the file is numbered 1039 and the body's own message
--   label moved with the number, which changes four characters and so the hash but not the length.
--   Each time the header, the workflow's cross-check and the function's prosrc were read in the
--   same session as the change.
--
-- WHAT THIS FILE DOES
--   1. adds 'pos_sale_return' and 'pos_sale_return_undo' to
--      platform_commissions_reference_type_check, which without them refuses the
--      credit row and the reversal outright;
--   2. replaces the 4-argument _pos_return_commission with a 5-argument form that
--      takes the return header id and writes the credit row, or the reversal of it;
--   3. re-points both callers - cashier_return_sale passes its return header id,
--      cashier_return_undo passes the id of the return it is undoing;
--   4. drops the 4-argument overload so no caller can reach the old behaviour.
--
--   No new index: platform_commissions_reference_unique (reference_type, reference_id)
--   already exists (000_baseline:345) and is what makes a retried return credit once.
--   The insert names that constraint, so idempotency comes from the table's own key
--   rather than from a second index that could drift from it.
--
-- THE BODY IS BUILT FROM THE LIVE DEFINITION, not typed: 985 is the last definition
-- of this function and it carries the credit-sale branches, and restating it by hand
-- would mean re-typing a body that three pins read (984:900, 985:1578, 985:1700).
-- The surgery asserts each anchor matches exactly once before it writes anything,
-- and the postcheck proves the result.
DO $migration$
DECLARE
  v_def text;
  v_new text;
  v_hits integer;
  v_anchor constant text := 'IF v_pc.status = ''settled'' THEN RETURN ''settled''; END IF;';
  v_replacement constant text :=
$r$  IF v_pc.status = 'settled' THEN
    -- The commission on this sale was already collected, so the row is not
    -- recomputed: it is the evidence of what was collected. What came back is its
    -- own negative accrued row against this return, and undoing the return is its
    -- own positive row against the same return. Nothing here deletes a row and
    -- nothing here rewrites one. A settled ledger is corrected by appending beside
    -- it, because a row a payout has netted is history, and deleting it makes the
    -- books agree with a payout that has already gone out.
    IF p_return_id IS NULL THEN RETURN 'settled'; END IF;
    -- A credit row is linked to its sale through its pos_returns header, so a return with no
    -- header cannot be counted, and an uncounted credit is not zero - it is unknown. Refuse by
    -- name rather than let "the header is missing" collapse into "nothing is on the books",
    -- which would credit the sale a second time for money it has already given back.
    IF NOT EXISTS (SELECT 1 FROM public.pos_returns WHERE id = p_return_id) THEN
      RAISE EXCEPTION '1039: return header % does not exist, so the credits already on this sale cannot be counted and the delta would be computed as if none existed', p_return_id;
    END IF;
    DECLARE
      v_remaining numeric;
      v_target    numeric;
      v_credited  numeric;
      v_delta     numeric;
      v_adj       uuid;
    BEGIN
      -- ONE RULE FOR BOTH DIRECTIONS. The credit rows a settled sale carries always
      -- sum to minus the commission the sale recorded on the part that came back:
      --     target = -(recorded - f(remaining)), remaining = p_total - p_returned_after
      -- and each call appends the difference between that and what is already on the
      -- books. A return and the undo of a return are therefore the same statement,
      -- with the direction carried by p_returned_after, and the undo never has to
      -- mirror a row it may not have written.
      --
      -- Both halves of the rule are load-bearing. The difference of the CUMULATIVE
      -- commission, not the commission on the increment, because rounding each
      -- increment on its own credits more than the sale ever recorded: two 0.05
      -- returns of a 0.10 sale at 10% would credit 0.01 each and 0.02 in total
      -- against the 0.01 the sale recorded. And the basis is the REMAINING sale, not
      -- the increments, so undoing one of several returns lands on the commission the
      -- returns that remain should carry instead of reversing whatever that one row
      -- happened to say - which is how an undo used to leave the credits disagreeing
      -- with the sale by the rounding difference of every return still active.
      v_remaining := GREATEST(p_total - p_returned_after, 0);
      -- The basis is the commission the row RECORDED, not the commission on the sale's
      -- original total. 856 recomputes the row on every pre-settlement return, so a sale
      -- that was partly returned before it settled carries the commission on what
      -- remained: 100 at 10% with 20 returned early records 8, and a later return to 50
      -- of goods owes 8 - 5 = 3, not 10 - 5 = 5. Using the original total would credit 5
      -- and leave the merchant charged 3 for goods the customer kept.
      v_target := -(v_pc.commission_amount
                    - public.calculate_commission(v_remaining, v_pc.commission_rate));
      SELECT COALESCE(sum(c.commission_amount), 0) INTO v_credited
        FROM public.platform_commissions c
        JOIN public.pos_returns r ON r.id = c.reference_id
       WHERE c.reference_type IN ('pos_sale_return', 'pos_sale_return_undo')
         AND r.sale_id = p_sale_id;
      v_delta := v_target - v_credited;
      -- Nothing to say: a retried return, or a rounding step that moves no money. The
      -- reference key already makes a retry idempotent; this keeps a zero row from
      -- being written that would look like a correction.
      IF v_delta = 0 THEN RETURN 'settled'; END IF;
      -- The settlement the credit was netted into, so an owner sees what changed
      -- after a paid cycle instead of finding the cycle silently different. The LEFT
      -- JOIN is deliberate: a credit whose settlement_id no longer names a row leaves
      -- the link NULL rather than aborting the undo on a data problem that has
      -- nothing to do with this return.
      IF p_returned_after < p_returned_before THEN
        SELECT s.id INTO v_adj
          FROM public.platform_commissions c
          LEFT JOIN public.platform_settlements s ON s.id = c.settlement_id
         WHERE c.reference_type = 'pos_sale_return' AND c.reference_id = p_return_id;
      END IF;
      -- The goods side is the signed movement of this call: negative for a return,
      -- positive for the undo of one, which is the same expression either way.
      v_g := -(p_returned_after - p_returned_before);
      INSERT INTO public.platform_commissions(
        member_id, reference_type, reference_id, gross_amount, commission_rate,
        commission_amount, net_amount, currency, status, created_by,
        adjusts_settlement_id)
      VALUES (v_pc.member_id,
              CASE WHEN p_returned_after < p_returned_before
                   THEN 'pos_sale_return_undo' ELSE 'pos_sale_return' END,
              p_return_id, v_g, v_pc.commission_rate, v_delta, v_g - v_delta,
              v_pc.currency, 'computed', auth.uid(), v_adj)
      ON CONFLICT ON CONSTRAINT platform_commissions_reference_unique DO NOTHING;
      RETURN 'settled';
    END;
  END IF;$r$;
  v_sig_old constant text := '_pos_return_commission(p_sale_id uuid, p_total numeric, p_returned_before numeric, p_returned_after numeric)';
  v_sig_new constant text := '_pos_return_commission(p_sale_id uuid, p_total numeric, p_returned_before numeric, p_returned_after numeric, p_return_id uuid)';
  v_caller_old constant text := 'public._pos_return_commission(v_sale.id, v_t, v_rprev, v_rnew)';
  v_caller_new constant text := 'public._pos_return_commission(v_sale.id, v_t, v_rprev, v_rnew, v_id)';
  v_undo_old constant text := 'public._pos_return_commission(v_sale.id, v_sale.total_amount, v_rbefore, v_rafter)';
  v_undo_new constant text := 'public._pos_return_commission(v_sale.id, v_sale.total_amount, v_rbefore, v_rafter, v_r.id)';
  v_fn record;
  v_others text;
BEGIN
  -- ── Preflight, before the first write ────────────────────────────────────
  IF to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric)') IS NULL THEN
    RAISE EXCEPTION '1039 aborted: the 4-argument _pos_return_commission is not installed, so this file is being applied to a database it was not written against';
  END IF;
  v_def := pg_get_functiondef('public._pos_return_commission(uuid,numeric,numeric,numeric)'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1039 aborted: the settled-row early return matched % times in the live body, expected exactly 1 - the body has drifted and this file cannot say which line is the money decision', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_sig_old, ''))) / length(v_sig_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1039 aborted: the 4-argument signature matched % times in the live definition, expected exactly 1', v_hits;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_reference_unique'
                    AND conrelid = 'public.platform_commissions'::regclass) THEN
    RAISE EXCEPTION '1039 aborted: platform_commissions_reference_unique is missing, so the credit insert has no idempotency key';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_attribute
                  WHERE attrelid = 'public.platform_commissions'::regclass
                    AND attname = 'adjusts_settlement_id'
                    AND attnum > 0 AND NOT attisdropped) THEN
    RAISE EXCEPTION '1039 aborted: platform_commissions.adjusts_settlement_id is missing, so 1026 has not been applied here and the reversal would have nowhere to record the settlement it adjusts';
  END IF;
  IF to_regclass('public.pos_returns') IS NULL THEN
    RAISE EXCEPTION '1039 aborted: public.pos_returns is absent, so a credit row cannot be linked back to its sale and this file cannot count what a sale has already credited';
  END IF;
  IF to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)') IS NULL
     OR to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '1039 aborted: one of the two callers is not installed, so the 5-argument form would have nothing to call it';
  END IF;
  -- Dropping the 4-argument overload is only safe if nothing else names it. Any
  -- function that does and is not one of the two callers below would start
  -- failing at runtime the moment the old form goes.
  SELECT string_agg(p.proname, ', ' ORDER BY p.proname) INTO v_others
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname NOT IN ('_pos_return_commission', 'cashier_return_sale', 'cashier_return_undo')
     AND p.prosrc LIKE '%_pos_return_commission(%';
  IF v_others IS NOT NULL THEN
    RAISE EXCEPTION '1039 aborted: % also call _pos_return_commission and this file does not re-point them', v_others;
  END IF;

  -- ── 1. The status list has to admit the credit row ───────────────────────
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_reference_type_check'
                    AND conrelid = 'public.platform_commissions'::regclass
                    AND pg_get_constraintdef(oid) LIKE '%pos_sale_return_undo%') THEN
    ALTER TABLE public.platform_commissions
      DROP CONSTRAINT platform_commissions_reference_type_check;
    ALTER TABLE public.platform_commissions
      ADD CONSTRAINT platform_commissions_reference_type_check
      CHECK (reference_type = ANY (ARRAY['order'::text, 'order_driver'::text, 'ride'::text,
                                         'service_booking'::text, 'pos_sale'::text,
                                         'pos_sale_return'::text, 'pos_sale_return_undo'::text]));
  END IF;

  -- ── 2. The 5-argument function, from the live body ───────────────────────
  v_new := replace(v_def, v_sig_old, v_sig_new);
  v_new := replace(v_new, v_anchor, v_replacement);
  IF position(v_sig_new IN v_new) = 0 OR position('pos_sale_return' IN v_new) = 0 THEN
    RAISE EXCEPTION '1039 aborted: the rebuilt definition did not take the new signature and the credit branch';
  END IF;
  EXECUTE v_new;

  -- ── 3. Re-point both callers ─────────────────────────────────────────────
  FOR v_fn IN
    SELECT p.oid::regprocedure AS fn, pg_get_functiondef(p.oid) AS def
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname IN ('cashier_return_sale', 'cashier_return_undo')
  LOOP
    v_new := v_fn.def;
    v_new := replace(v_new, v_caller_old, v_caller_new);
    v_new := replace(v_new, v_undo_old, v_undo_new);
    IF v_new <> v_fn.def THEN
      EXECUTE v_new;
    END IF;
  END LOOP;

  -- ── 4. The old overload goes, so no caller can reach the old behaviour ───
  EXECUTE 'REVOKE ALL ON FUNCTION public._pos_return_commission(uuid, numeric, numeric, numeric) FROM PUBLIC, anon, authenticated, service_role';
  EXECUTE 'DROP FUNCTION public._pos_return_commission(uuid, numeric, numeric, numeric)';
  EXECUTE 'REVOKE ALL ON FUNCTION public._pos_return_commission(uuid, numeric, numeric, numeric, uuid) FROM PUBLIC, anon, authenticated, service_role';

  -- ── Postcheck ────────────────────────────────────────────────────────────
  IF to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric)') IS NOT NULL THEN
    RAISE EXCEPTION '1039: the 4-argument _pos_return_commission survived';
  END IF;
  IF to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric,uuid)') IS NULL THEN
    RAISE EXCEPTION '1039: the 5-argument _pos_return_commission was not installed';
  END IF;
  v_def := pg_get_functiondef('public._pos_return_commission(uuid,numeric,numeric,numeric,uuid)'::regprocedure);
  IF position('pos_sale_return' IN v_def) = 0 OR position('p_return_id IS NULL' IN v_def) = 0 THEN
    RAISE EXCEPTION '1039: the installed body does not carry the credit branch';
  END IF;
  IF position('IF v_pc.status = ''settled'' THEN RETURN ''settled''; END IF;' IN v_def) > 0 THEN
    RAISE EXCEPTION '1039: the installed body still returns early on a settled row with no credit';
  END IF;
  IF position('pos_sale_return_undo' IN v_def) = 0 THEN
    RAISE EXCEPTION '1039: the installed body does not carry the reversal branch';
  END IF;
  IF position('delete from public.platform_commissions' IN lower(v_def)) > 0 THEN
    RAISE EXCEPTION '1039: the installed body still deletes a commission row, so a netted credit can still be erased';
  END IF;
  IF position('v_delta' IN v_def) = 0 OR position('public.pos_returns' IN v_def) = 0 THEN
    RAISE EXCEPTION '1039: the installed body does not carry the delta rule that links a credit to its sale, so it cannot know what a sale has already credited';
  END IF;
  IF position('return header % does not exist' IN v_def) = 0 THEN
    RAISE EXCEPTION '1039: the installed body does not refuse a return whose header is missing, so a missing header would read as nothing credited';
  END IF;
  IF position('adjusts_settlement_id' IN v_def) = 0 THEN
    RAISE EXCEPTION '1039: the installed body does not record the settlement an adjustment corrects';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_reference_type_check'
                    AND conrelid = 'public.platform_commissions'::regclass
                    AND pg_get_constraintdef(oid) LIKE '%pos_sale_return_undo%') THEN
    RAISE EXCEPTION '1039: the reference_type check does not admit pos_sale_return_undo';
  END IF;
  IF position('v_rnew, v_id)' IN pg_get_functiondef('public.cashier_return_sale(uuid,text,jsonb,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1039: cashier_return_sale does not pass the return header id';
  END IF;
  IF position('v_rafter, v_r.id)' IN pg_get_functiondef('public.cashier_return_undo(uuid,uuid,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1039: cashier_return_undo does not pass the return it is undoing';
  END IF;
END
$migration$;
