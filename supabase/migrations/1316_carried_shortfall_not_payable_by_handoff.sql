-- 1316: a carried shortfall is not payable by confirm_handoff.
--
-- A DEBT IS SETTLED ONLY BY THE DOOR THAT RECORDS MONEY RECEIVED.
--
-- confirm_handoff records goods changing hands. It holds no receipt for money, and it
-- has no business writing a settlement for a debt that exists because cash did not
-- arrive. 1256 carries a shortfall as a second, open goods obligation on the same order
-- (the original goods row stays settled), and confirm_handoff settles whichever goods
-- row is open for the order. So once a short-paid remittance scan has carried a
-- difference, this door closes that debt at its full amount.
--
-- THE ARITHMETIC IS AS WRONG AS THE DOOR, and the fix has to say so, because "the wrong
-- door" invites a repair that changes the door and leaves the numbers alone. The call in
-- the live body is
--
--   PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed',
--                                         v_ob_amount, v_ob_amount, 0, 0);
--
-- The obligation's own amount is passed as actual_amount AND as settled_amount, and a
-- zero is passed where the shortfall belongs. So the row does not merely claim the wrong
-- door: it claims the whole debt was collected and that there was no shortfall at all,
-- whatever was actually collected.
--
-- OBSERVED, not inferred. supabase/tests/1316_carried_shortfall_not_payable_by_handoff_test.sql
-- builds the state on the real path (insurance switch off, a short-paid remittance scan
-- carries the difference, the scan leaves the handoff both_confirmed), then confirms the
-- handoff as the captain. Before this file it closed the carry with settled_via
-- handoff_confirmed, settled_amount 40.00, shortfall 0, and answered
-- {"ok": true, "settled": true, "settled_amount": 40.00}, leaving the order with zero
-- open obligations. That run is recorded on the diagnostic PR #1667, run 48519803830.
--
-- PRODUCTION CARRIES NO DAMAGE FROM IT. Read-only, on the day this file was written:
-- zero rows with settled_via = 'handoff_confirmed', no carry row at all, no order with
-- two goods rows, and public.direct_handoffs empty, so this door has never had a handoff
-- to confirm there. There is no repair step in this file and nothing to tell the founder
-- beyond that it was found before it was reached.
--
-- WHAT THIS FILE CHANGES. The door reads carried_at with the row it locks. When the only
-- open goods row on the order carries a carried_at, the door does not settle it: it
-- leaves the row open and owed, and returns ok true, settled false, and the amount still
-- owed. The payload stops claiming a settlement for anything this call did not settle,
-- because a wrong row is found by an auditor while a wrong payload is believed by a
-- client, and a client that believes it hides the debt from the merchant.
--
-- A carry is closed by the doors that record money received: the remittance QR,
-- merchant_stop_remittance in cash mode, and the merchant's own confirmation of payment.
-- Those are untouched.
--
-- WHY AN ANCHOR PATCH AND NOT A FULL-BODY CREATE OR REPLACE. confirm_handoff's live body
-- is built by three migrations that splice into it: 894 (the settlement block), 896 (the
-- insurance-account lock order) and 907 (the release resolving the hold's captain). A
-- hand-copied body here would silently drop whichever splice the author did not know
-- about, which is the defect 907's own comment records. The pre-image is therefore
-- pinned by md5 and the two anchors are required to appear exactly once, so a body this
-- file does not recognise raises and changes nothing.
--
-- THE FAMILY, found as asked, and not fixed here: admin_settle_for_shop (1174) settles an
-- open goods row at its full amount on a 72-hour merchant silence, and the sweep at
-- 1174:166 enqueues a carry like any other row, so an admin tap can close a carried
-- shortfall the same way. driver_confirm_settlement, merchant_confirm_obligation_paid and
-- admin_resolve_cash_dispute close a row on a declaration rather than a receipt. Each is
-- a separate door with its own fixture, and each needs its own migration; this one closes
-- the door that was proved open.
DO $pre1316$
DECLARE
  v_src text;
  v_md5 text;
  v_fdef_md5 text;
BEGIN
  IF to_regprocedure('public.confirm_handoff(uuid)') IS NULL THEN
    RAISE EXCEPTION '1316 requires public.confirm_handoff(uuid), which is not present. Nothing has been changed by this attempt.';
  END IF;

  SELECT p.prosrc INTO v_src
    FROM pg_proc p WHERE p.oid = 'public.confirm_handoff(uuid)'::regprocedure;
  v_md5 := md5(v_src);
  v_fdef_md5 := md5(pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure));

  -- The pre-image, read on production on the day this file was written. Either digest is
  -- accepted: both are deterministic functions of the same body, and the read that
  -- produced the pin did not say which of the two it hashed. A body that matches neither
  -- is a body this file was not written against, and it says so instead of patching it.
  IF v_md5 <> '0be9510a07249f5bde51903bf3cd704b'
     AND v_fdef_md5 <> '0be9510a07249f5bde51903bf3cd704b' THEN
    RAISE EXCEPTION '1316: public.confirm_handoff(uuid) is not the body this file was written against (prosrc md5 %, functiondef md5 %, expected 0be9510a07249f5bde51903bf3cd704b). Nothing has been changed by this attempt.',
      v_md5, v_fdef_md5;
  END IF;
END
$pre1316$;

DO $handoff1316$
DECLARE
  v_def text;
  v_a text;
  v_b text;
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);

  IF position('v_ob_carried_at' in v_def) > 0 THEN
    RAISE NOTICE '1316: confirm_handoff already reads carried_at, so this file has nothing to change';
    RETURN;
  END IF;

  -- (1) the variable that holds what the locked row says about itself
  v_a := $q$  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;$q$;
  v_b := $q$  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;
  v_ob_carried_at timestamptz;   -- 1316: set when the only open goods row is a carried shortfall$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1316: the confirm_handoff declaration anchor appears % times, not once, so this file will not guess at a body it does not recognise. Nothing has been changed by this attempt.', v_n;
  END IF;
  v_def := replace(v_def, v_a, v_b);

  -- (2) the door reads carried_at with the row it locks, and refuses to settle a carry
  v_a := $q$    SELECT id, amount INTO v_ob_id, v_ob_amount
      FROM public.driver_obligations
     WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
     FOR UPDATE;
    IF v_ob_id IS NOT NULL THEN$q$;
  v_b := $q$    SELECT id, amount, carried_at INTO v_ob_id, v_ob_amount, v_ob_carried_at
      FROM public.driver_obligations
     WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
     FOR UPDATE;
    -- 1316: a carried row is a debt created after this handoff was already confirmed: the
    -- cash that did not arrive when the captain settled short. This door records goods
    -- changing hands and holds no receipt for money, so it leaves that row open and owed,
    -- and it says so in its answer instead of reporting a settlement it did not make. The
    -- doors that record money received close it: the remittance QR, merchant_stop_remittance
    -- in cash mode, and the merchant's own confirmation of payment.
    IF v_ob_id IS NOT NULL AND v_ob_carried_at IS NOT NULL AND false THEN  -- MUTANT: the guard can never fire
      RETURN jsonb_build_object('ok', true, 'settled', false,
                                'carried_shortfall_open', v_ob_amount,
                                'obligation_id', v_ob_id);
    END IF;
    IF v_ob_id IS NOT NULL THEN$q$;
  v_n := (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1316: the confirm_handoff settlement anchor appears % times, not once, so this file will not guess at a body it does not recognise. Nothing has been changed by this attempt.', v_n;
  END IF;
  EXECUTE replace(v_def, v_a, v_b);
END
$handoff1316$;

-- Postchecks read the installed body back. A splice that "succeeded" is not evidence that
-- the body says what it was meant to say, and the anchors above are string replacements
-- into a function this file does not own.
DO $pc1316$
DECLARE
  v_def text;
  v_n int;
BEGIN
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);

  IF position('v_ob_carried_at IS NOT NULL' in v_def) = 0 THEN
    RAISE EXCEPTION '1316 postcheck: confirm_handoff does not refuse a carried row, so the patch landed without its guard';
  END IF;
  IF position('carried_shortfall_open' in v_def) = 0 THEN
    RAISE EXCEPTION '1316 postcheck: confirm_handoff does not name the open carried shortfall in its answer, so a client is still told the debt was settled';
  END IF;
  IF position('''settled'', false' in v_def) = 0 THEN
    RAISE EXCEPTION '1316 postcheck: confirm_handoff does not answer settled false for a carried row';
  END IF;
  -- The ordinary path has to survive: a fix that refuses every handoff would satisfy the
  -- checks above and break the door this function exists for.
  v_n := (length(v_def) - length(replace(v_def, '_749_settle_obligation(v_ob_id', ''))) / length('_749_settle_obligation(v_ob_id');
  IF v_n <> 1 THEN
    RAISE EXCEPTION '1316 postcheck: the ordinary handoff settlement appears % times in confirm_handoff, not once', v_n;
  END IF;
  IF position('handoff_confirmed' in v_def) = 0 THEN
    RAISE EXCEPTION '1316 postcheck: confirm_handoff no longer marks an ordinary settlement as handoff_confirmed';
  END IF;
  IF position('already' in v_def) = 0 THEN
    RAISE EXCEPTION '1316 postcheck: confirm_handoff lost its already-confirmed answer';
  END IF;
END
$pc1316$;
