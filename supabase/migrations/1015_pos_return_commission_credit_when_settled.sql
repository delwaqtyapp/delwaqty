-- 1015_pos_return_commission_credit_when_settled.sql
--
-- 1015 is PROVISIONAL, allocated by the merger: it renames at merge if something lands first. Nothing in this file depends on the number.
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
-- UNDOING THE RETURN UNDOES THE CREDIT
--   cashier_return_undo puts the returned amount back, so the credit the return
--   wrote no longer belongs in the ledger. While the credit row is still computed
--   and un-settled it is deleted - it was never paid and the return row it points
--   at keeps the history. Once a payout has netted it, this file refuses the undo
--   by name (RETURN_CREDIT_SETTLED) instead of leaving the shop with a credit for a
--   return that was cancelled. Refusing is the honest outcome: the money has
--   already moved and the correction is an accounting decision, not a silent edit.
--   KNOWN LIMITATION, accepted knowingly: a merchant who undoes a return after that
--   credit has been netted cannot do it here, and the remedy is the positive offset
--   row described above, written by hand.
--
-- WHAT THIS FILE DOES
--   1. adds 'pos_sale_return' to platform_commissions_reference_type_check, which
--      without it refuses the credit row outright;
--   2. replaces the 4-argument _pos_return_commission with a 5-argument form that
--      takes the return header id and writes (or removes) the credit row;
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
    -- recomputed: it is the evidence of what was collected. The credit for what
    -- came back is its own negative accrued row against this return, which the
    -- next payout that settles this member nets. See this migration's header.
    IF p_return_id IS NULL THEN RETURN 'settled'; END IF;
    IF p_returned_after <= p_returned_before THEN
      -- The return is being undone, so the credit it wrote never belonged there.
      -- Delete it only while it is unpaid; a netted credit is refused by name.
      DELETE FROM public.platform_commissions
       WHERE reference_type = 'pos_sale_return'
         AND reference_id = p_return_id
         AND status = 'computed'
         AND settlement_id IS NULL;
      IF FOUND THEN RETURN 'settled'; END IF;
      IF EXISTS (SELECT 1 FROM public.platform_commissions
                  WHERE reference_type = 'pos_sale_return' AND reference_id = p_return_id) THEN
        RAISE EXCEPTION 'RETURN_CREDIT_SETTLED: the commission credit for return % has already been netted in a payout, so undoing it needs an accounting correction rather than a deleted row', p_return_id;
      END IF;
      RETURN 'settled';
    END IF;
    v_g := GREATEST(p_returned_after - p_returned_before, 0);
    v_c := public.calculate_commission(v_g, v_pc.commission_rate);
    INSERT INTO public.platform_commissions(
      member_id, reference_type, reference_id, gross_amount, commission_rate,
      commission_amount, net_amount, currency, status, created_by)
    VALUES (v_pc.member_id, 'pos_sale_return', p_return_id, -v_g, v_pc.commission_rate,
            -v_c, -(v_g - v_c), v_pc.currency, 'computed', auth.uid())
    ON CONFLICT ON CONSTRAINT platform_commissions_reference_unique DO NOTHING;
    RETURN 'settled';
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
    RAISE EXCEPTION '1015 aborted: the 4-argument _pos_return_commission is not installed, so this file is being applied to a database it was not written against';
  END IF;
  v_def := pg_get_functiondef('public._pos_return_commission(uuid,numeric,numeric,numeric)'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1015 aborted: the settled-row early return matched % times in the live body, expected exactly 1 - the body has drifted and this file cannot say which line is the money decision', v_hits;
  END IF;
  v_hits := (length(v_def) - length(replace(v_def, v_sig_old, ''))) / length(v_sig_old);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1015 aborted: the 4-argument signature matched % times in the live definition, expected exactly 1', v_hits;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_reference_unique'
                    AND conrelid = 'public.platform_commissions'::regclass) THEN
    RAISE EXCEPTION '1015 aborted: platform_commissions_reference_unique is missing, so the credit insert has no idempotency key';
  END IF;
  IF to_regprocedure('public.cashier_return_sale(uuid,text,jsonb,text,uuid)') IS NULL
     OR to_regprocedure('public.cashier_return_undo(uuid,uuid,uuid)') IS NULL THEN
    RAISE EXCEPTION '1015 aborted: one of the two callers is not installed, so the 5-argument form would have nothing to call it';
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
    RAISE EXCEPTION '1015 aborted: % also call _pos_return_commission and this file does not re-point them', v_others;
  END IF;

  -- ── 1. The status list has to admit the credit row ───────────────────────
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_reference_type_check'
                    AND conrelid = 'public.platform_commissions'::regclass
                    AND pg_get_constraintdef(oid) LIKE '%pos_sale_return%') THEN
    ALTER TABLE public.platform_commissions
      DROP CONSTRAINT platform_commissions_reference_type_check;
    ALTER TABLE public.platform_commissions
      ADD CONSTRAINT platform_commissions_reference_type_check
      CHECK (reference_type = ANY (ARRAY['order'::text, 'order_driver'::text, 'ride'::text,
                                         'service_booking'::text, 'pos_sale'::text,
                                         'pos_sale_return'::text]));
  END IF;

  -- ── 2. The 5-argument function, from the live body ───────────────────────
  v_new := replace(v_def, v_sig_old, v_sig_new);
  v_new := replace(v_new, v_anchor, v_replacement);
  IF position(v_sig_new IN v_new) = 0 OR position('pos_sale_return' IN v_new) = 0 THEN
    RAISE EXCEPTION '1015 aborted: the rebuilt definition did not take the new signature and the credit branch';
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
    RAISE EXCEPTION '1015: the 4-argument _pos_return_commission survived';
  END IF;
  IF to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric,uuid)') IS NULL THEN
    RAISE EXCEPTION '1015: the 5-argument _pos_return_commission was not installed';
  END IF;
  v_def := pg_get_functiondef('public._pos_return_commission(uuid,numeric,numeric,numeric,uuid)'::regprocedure);
  IF position('pos_sale_return' IN v_def) = 0 OR position('p_return_id IS NULL' IN v_def) = 0 THEN
    RAISE EXCEPTION '1015: the installed body does not carry the credit branch';
  END IF;
  IF position('IF v_pc.status = ''settled'' THEN RETURN ''settled''; END IF;' IN v_def) > 0 THEN
    RAISE EXCEPTION '1015: the installed body still returns early on a settled row with no credit';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conname = 'platform_commissions_reference_type_check'
                    AND conrelid = 'public.platform_commissions'::regclass
                    AND pg_get_constraintdef(oid) LIKE '%pos_sale_return%') THEN
    RAISE EXCEPTION '1015: the reference_type check does not admit pos_sale_return';
  END IF;
  IF position('v_rnew, v_id)' IN pg_get_functiondef('public.cashier_return_sale(uuid,text,jsonb,text,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1015: cashier_return_sale does not pass the return header id';
  END IF;
  IF position('v_rafter, v_r.id)' IN pg_get_functiondef('public.cashier_return_undo(uuid,uuid,uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1015: cashier_return_undo does not pass the return it is undoing';
  END IF;
END
$migration$;
