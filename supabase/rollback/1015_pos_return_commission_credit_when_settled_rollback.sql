-- Rollback of 1015_pos_return_commission_credit_when_settled.
--
-- Reverse order of the forward file: re-point both callers back to the
-- 4-argument form, rebuild the 4-argument body from the 5-argument one by the
-- exact inverse of the surgery that made it, drop the 5-argument overload, and
-- narrow the reference_type check again.
--
-- It REFUSES by name if any 'pos_sale_return' credit row exists, because
-- narrowing the check constraint would fail on those rows anyway, and because
-- deleting rows from the commission ledger is not a rollback - the credit may
-- already have been netted in a payout. When that count is not zero the decision
-- is an accounting one and belongs to whoever owns the money, not to a rollback
-- script. Empty the table of those rows first if the intent is a clean revert.
--
-- The code side reverts with the same commit: supabase/tests/985_pos_credit_sale_test.sql
-- passes a fifth argument (NULL) in three places, and that must go back when the
-- 5-argument form does.
DO $rollback$
DECLARE
  v_def text;
  v_new text;
  v_hits integer;
  v_anchor constant text := 'IF v_pc.status = ''settled'' THEN RETURN ''settled''; END IF;';
v_branch constant text :=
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
  v_sig_new constant text := '_pos_return_commission(p_sale_id uuid, p_total numeric, p_returned_before numeric, p_returned_after numeric, p_return_id uuid)';
  v_sig_old constant text := '_pos_return_commission(p_sale_id uuid, p_total numeric, p_returned_before numeric, p_returned_after numeric)';
  v_caller_new constant text := 'public._pos_return_commission(v_sale.id, v_t, v_rprev, v_rnew, v_id)';
  v_caller_old constant text := 'public._pos_return_commission(v_sale.id, v_t, v_rprev, v_rnew)';
  v_undo_new constant text := 'public._pos_return_commission(v_sale.id, v_sale.total_amount, v_rbefore, v_rafter, v_r.id)';
  v_undo_old constant text := 'public._pos_return_commission(v_sale.id, v_sale.total_amount, v_rbefore, v_rafter)';
  v_fn record;
  v_rows bigint;
BEGIN
  IF to_regprocedure('public._pos_return_commission(uuid,numeric,numeric,numeric,uuid)') IS NULL THEN
    RAISE EXCEPTION '1015 rollback aborted: the 5-argument _pos_return_commission is not installed, so this rollback does not apply';
  END IF;

  SELECT count(*) INTO v_rows FROM public.platform_commissions WHERE reference_type = 'pos_sale_return';
  IF v_rows > 0 THEN
    RAISE EXCEPTION '1015 rollback refused: % pos_sale_return credit row(s) exist. Narrowing the reference_type check would fail on them, and deleting them is a money decision, not a rollback. Settle or reverse them first.', v_rows;
  END IF;

  v_def := pg_get_functiondef('public._pos_return_commission(uuid,numeric,numeric,numeric,uuid)'::regprocedure);
  v_hits := (length(v_def) - length(replace(v_def, 'reference_type, reference_id, gross_amount', ''))) / length('reference_type, reference_id, gross_amount');
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1015 rollback aborted: the credit insert matched % times in the installed body, expected exactly 1', v_hits;
  END IF;

  -- Callers back to the 4-argument form first, so no moment exists where a caller
  -- names a function that is not there.
  FOR v_fn IN
    SELECT p.oid::regprocedure AS fn, pg_get_functiondef(p.oid) AS def
      FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND p.proname IN ('cashier_return_sale', 'cashier_return_undo')
  LOOP
    v_new := replace(v_fn.def, v_caller_new, v_caller_old);
    v_new := replace(v_new, v_undo_new, v_undo_old);
    IF v_new <> v_fn.def THEN
      EXECUTE v_new;
    END IF;
  END LOOP;

  -- Rebuild the 4-argument body by the exact inverse of the forward surgery: the
  -- branch text below is byte for byte what the forward file wrote, so the match
  -- is counted and refused unless it is the one the forward file left there.
  -- A pattern that says "from here to the next RETURN 'settled'" is not enough:
  -- the branch contains that line itself.
  v_hits := (length(v_def) - length(replace(v_def, v_branch, ''))) / length(v_branch);
  IF v_hits <> 1 THEN
    RAISE EXCEPTION '1015 rollback aborted: the credit branch matched % times in the installed body, expected exactly 1', v_hits;
  END IF;
  v_new := replace(v_def, v_branch, v_anchor);
  v_new := replace(v_new, v_sig_new, v_sig_old);
  IF position('pos_sale_return' IN v_new) > 0 OR position(v_anchor IN v_new) = 0 THEN
    RAISE EXCEPTION '1015 rollback aborted: the rebuilt 4-argument body still carries the credit branch, or lost the early return';
  END IF;
  EXECUTE v_new;

  EXECUTE 'REVOKE ALL ON FUNCTION public._pos_return_commission(uuid, numeric, numeric, numeric, uuid) FROM PUBLIC, anon, authenticated, service_role';
  EXECUTE 'DROP FUNCTION public._pos_return_commission(uuid, numeric, numeric, numeric, uuid)';
  EXECUTE 'REVOKE ALL ON FUNCTION public._pos_return_commission(uuid, numeric, numeric, numeric) FROM PUBLIC, anon, authenticated, service_role';

  ALTER TABLE public.platform_commissions
    DROP CONSTRAINT platform_commissions_reference_type_check;
  ALTER TABLE public.platform_commissions
    ADD CONSTRAINT platform_commissions_reference_type_check
    CHECK (reference_type = ANY (ARRAY['order'::text, 'order_driver'::text, 'ride'::text,
                                       'service_booking'::text, 'pos_sale'::text]));
END
$rollback$;
