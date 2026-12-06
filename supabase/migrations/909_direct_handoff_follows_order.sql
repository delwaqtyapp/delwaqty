-- 909: on a reassign, a direct order's handoff follows the order.
--
-- 894 creates a handoff from the order's goods obligation, and 904 refuses a
-- confirmation when the two name different captains. A direct order is the case
-- 894's producer does not cover: 533 inserts its handoff for a flow-2 order and
-- the order carries no goods obligation at all (533's own fixture asserts that at
-- 533_merchant_commission_wallet_test.sql:80, and then confirms the handoff on
-- the same order at 213). Reassign that order and the handoff keeps the captain
-- who was reassigned away: the captain now holding the order is not a party to
-- his own handover, confirm_handoff answers him NOT_FOUND, and the handover is
-- stranded - the failure 904 exists to catch, reached from the other side.
--
-- 907 moves an open obligation and its handoff together. This adds the case where
-- there is no obligation to move: the handoff is the only row, and it follows the
-- order. A handover that has already happened - both_confirmed or resolved - does
-- not move: those two people agreed to it and there is nothing left to key.
--
-- The orders trigger is the reassign point every path goes through. This file
-- patches the block 907 installed, so it must run after 907 and refuses loudly
-- without it.
DO $direct909$
DECLARE
  v_def text;
  v_anchor constant text := $q$  -- 907:END$q$;
  v_new constant text := $q$  -- 907:END
  -- 909:START
  -- A direct order carries a handoff and no goods obligation (533's fixture
  -- asserts it), so 907's block above has nothing to key. The handoff is the only
  -- row and it follows the order: without this, the captain now holding the order
  -- is not a party to his own handover, confirm_handoff answers him NOT_FOUND,
  -- and the handover is stranded.
  IF NEW.driver_id IS NOT NULL AND v_prev IS NOT NULL AND v_prev <> NEW.driver_id
     AND NOT EXISTS (SELECT 1 FROM public.driver_obligations o
                      WHERE o.order_id = NEW.id AND o.kind = 'goods')
     AND EXISTS (SELECT 1 FROM public.direct_handoffs h
                  WHERE h.order_id = NEW.id AND h.state NOT IN ('both_confirmed', 'resolved')) THEN
    UPDATE public.direct_handoffs
       SET driver_id = NEW.driver_id
     WHERE order_id = NEW.id AND driver_id IS DISTINCT FROM NEW.driver_id
       AND state NOT IN ('both_confirmed', 'resolved');
  END IF;
  -- 909:END$q$;
BEGIN
  v_def := pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);
  IF position('909:START' in v_def) > 0 THEN
    RAISE NOTICE '909: a direct order''s handoff already follows the order';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_anchor, ''))) / length(v_anchor) <> 1 THEN
    RAISE EXCEPTION '909: the block 907 installs is not in the orders trigger. This file must run after 907; nothing has been changed by this attempt';
  END IF;
  EXECUTE replace(v_def, v_anchor, v_new);
  RAISE NOTICE '909: a reassigned direct order''s handoff follows the order';
END $direct909$;

-- ── postcheck: the case with no obligation is covered ──────────────────────
DO $check909$
DECLARE
  v_src text;
BEGIN
  v_src := pg_get_functiondef('public._trg_order_driver_insurance_reserve()'::regprocedure);
  IF position('909:START' in v_src) = 0 THEN
    RAISE EXCEPTION '909 postcheck: the orders trigger does not move a direct order''s handoff on a reassign';
  END IF;
  IF position('direct_handoffs' in v_src) = 0 THEN
    RAISE EXCEPTION '909 postcheck: the re-key does not touch the handoff';
  END IF;
  -- and it must still be the case that a settled handover is left alone
  IF position('both_confirmed' in v_src) = 0 THEN
    RAISE EXCEPTION '909 postcheck: the block does not exempt a handover that already happened';
  END IF;
END $check909$;
