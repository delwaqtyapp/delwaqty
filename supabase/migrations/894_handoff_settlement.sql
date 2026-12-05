-- 894: the 833 hook from 749's design note. Settlement follows the handoff
--      confirmation the app already calls.
--
-- 749 hung the captain's commission on _749_settle_obligation, not on the QR
-- scan, and said so: the charge follows settlement wherever settlement
-- happens. Its design note then named a 833 migration that would make
-- confirm_handoff (533) call that primitive, because confirm_handoff is the
-- path the product actually takes - the captain's "سلّمت الكاش للمحل" and the
-- shop's "استلمت" - and it settles nothing today.
--
-- That migration was never written. This is it, numbered 894 because 833 is
-- below everything already applied; a file numbered 833 would sort under 877,
-- 881 and 888 and would never run on an environment that already has them.
--
-- What it does: in the same transaction where a handoff reaches
-- both_confirmed, the order's open 'goods' obligation is settled through
-- _749_settle_obligation, which posts the captain's commission and the
-- merchant's in one place. The amount is the full obligation amount, because
-- that is the only amount two confirmations can attest. A shortfall is one
-- party's claim and stays with merchant_stop_remittance, which carries the
-- amount and the mode.
--
-- A half-confirmed handoff settles nothing: one side saying "I handed it over"
-- or "I received it" is not a handover, and paying a captain for one the
-- merchant never accepted is the failure this shape exists to prevent.
--
-- No second guard is needed for a repeat confirm: _749_settle_obligation acts
-- only on an obligation whose status is still open, so the second call finds
-- nothing to settle and posts nothing. The response says already.

DO $handoff$
DECLARE
  v_def text;
  v_a_decl constant text := $q$DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;$q$;
  v_r_decl constant text := $q$DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;
  v_state text; v_ob_id uuid; v_ob_amount numeric;   -- 894$q$;
  v_a_ret constant text := $q$  RETURN jsonb_build_object('ok', true);$q$;
  v_r_ret constant text := $q$  -- 894 (the 833 hook from 749's design note): both sides confirmed the
  -- handover, so the order's goods obligation settles here and the commission
  -- is charged once, through the same primitive the QR scan uses. A
  -- half-confirmed handoff never reaches this block.
  SELECT state INTO v_state FROM public.direct_handoffs WHERE order_id = p_order_id;
  IF v_state = 'both_confirmed' THEN
    SELECT id, amount INTO v_ob_id, v_ob_amount
      FROM public.driver_obligations
     WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
     FOR UPDATE;
    IF v_ob_id IS NOT NULL THEN
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);
      RETURN jsonb_build_object('ok', true, 'settled', true, 'settled_amount', v_ob_amount);
    END IF;
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  RETURN jsonb_build_object('ok', true);$q$;
BEGIN
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('handoff_confirmed' in v_def) > 0 THEN
    RAISE NOTICE '894: confirm_handoff already settles the handoff';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_decl, ''))) / length(v_a_decl) <> 1 THEN
    RAISE EXCEPTION '894: confirm_handoff DECLARE anchor not found exactly once';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a_ret, ''))) / length(v_a_ret) <> 1 THEN
    RAISE EXCEPTION '894: confirm_handoff RETURN anchor not found exactly once';
  END IF;
  EXECUTE replace(replace(v_def, v_a_decl, v_r_decl), v_a_ret, v_r_ret);
END $handoff$;

DO $check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_def text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
BEGIN
  IF position('public._749_settle_obligation' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff does not settle through _749_settle_obligation');
  END IF;
  IF position('handoff_confirmed' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff does not mark the settlement path');
  END IF;
  IF position('v_ob_amount, v_ob_amount, 0, 0' in v_def) = 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff does not settle the full obligation amount');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '894 postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check$;
