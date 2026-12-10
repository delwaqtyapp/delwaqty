-- 1347 rollback: confirm_handoff goes back to the body it had before this file,
-- the two settle paths lose the orders-row lock, the remittance scan goes back to
-- a FOR ... FOR UPDATE loop that locks orders as it walks them, and the mismatch
-- helper this file created is dropped.
--
-- Every restore is pinned on both sides. confirm_handoff is restored from a copy
-- of its pre-image rather than cut out of the new body, because the new body is
-- not the old one plus a span: it is a different body, so there is no span to cut.
-- The copy is pinned by md5(prosrc) on both ends - the restore only runs when the
-- deployed body is the one this file installed, and the postcheck asserts the
-- body that came back is the one the migration replaced. A rollback that carries
-- a copy and no pin is a rollback that silently restores the wrong body the first
-- time someone edits the migration.
--
-- The scan and the two settle paths are cut by their markers rather than restored
-- from copies: those changes are spans inside bodies this file does not own, and
-- a copy of a body it does not own goes stale the moment anything else touches it.
--
-- No BEGIN/COMMIT anywhere: the runner applies --single-transaction and a COMMIT
-- here would end its transaction early.
--
-- PRODUCED BY: money chain lane

DO $r1347_pre$
DECLARE
  v_def text;
BEGIN
  IF to_regprocedure('public._1347_handoff_refusal(uuid, boolean)') IS NULL THEN
    RAISE NOTICE '1347 rollback: _1347_handoff_refusal is not present, so there is nothing to drop';
    RETURN;
  END IF;
  v_def := pg_get_functiondef('public._1347_handoff_refusal(uuid, boolean)'::regprocedure);
  IF position('COMPLAINT_OPEN' in v_def) = 0
     OR position('CAPTAIN_CHANGED' in v_def) = 0
     OR position('IF NOT p_settles THEN RETURN NULL; END IF;' in v_def) = 0 THEN
    RAISE EXCEPTION '1347 rollback: public._1347_handoff_refusal(uuid, boolean) is not the body 1347 installed - the mismatch rule it exists for is not in it - so this file will not drop it; nothing has been changed by this attempt';
  END IF;
END
$r1347_pre$;

DO $rollback$
DECLARE
  v_def text;
  v_from int;
  v_to   int;

  v_ch_pre_md5  constant text := '0be9510a07249f5bde51903bf3cd704b';
  v_ch_post_md5 constant text := '56872422cb4e72ba073f64d71d20c6d6';
  v_ch_pre_body constant text := $ch$CREATE OR REPLACE FUNCTION public.confirm_handoff(p_order_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;
  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;   -- 894
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED'); END IF;
  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  v_is_m := EXISTS (SELECT 1 FROM public.merchants m WHERE m.id = h.merchant_id AND m.owner_user_id = v_uid);
  v_is_d := EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = h.driver_id AND d.user_id = v_uid);
  IF NOT v_is_m AND NOT v_is_d THEN RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND'); END IF;
  IF h.state IN ('complaint', 'resolved') THEN RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE'); END IF;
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
    SELECT id, amount INTO v_ob_id, v_ob_amount
      FROM public.driver_obligations
     WHERE order_id = p_order_id AND kind = 'goods' AND status = 'open'
     FOR UPDATE;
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
  v_ok_anchor constant text := '  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;';
  v_ok_span constant text := '  -- 1347: the orders row, then the obligation. admin_settle_customer_refusal
  -- takes the orders row first and the captain''s account after it; a settle
  -- that locked the obligation first and asked for the order afterwards would
  -- hold one row the other path locks second and wait for the row it locks
  -- first - one pair of rows in two orders, which is a deadlock, not a wait.
  PERFORM 1 FROM public.orders o
   WHERE o.id = (SELECT ob2.order_id FROM public.driver_obligations ob2
                  WHERE ob2.id = p_obligation_id)
     FOR UPDATE;
  SELECT * INTO ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;';
  v_qr_decl_b constant text := $q$  ob RECORD; v_cash numeric; v_short numeric; v_consumed numeric; v_excess numeric;
  v_ob_row_ids uuid[]; v_ob_row_id uuid; v_ob_order_ids uuid[]; v_ob_ids_pre uuid[];$q$;
  v_qr_decl_a constant text := $q$  ob RECORD; v_cash numeric; v_short numeric; v_consumed numeric; v_excess numeric;$q$;
  v_qr_loop_b constant text := $q$  -- The whole open set is locked in one statement before the first
  -- insurance lock. The scan takes the captain's account with every order it
  -- settles, so a scan that locked orders as it reached them could hold that
  -- account while it waited for an order another settlement held: 40P01, at
  -- the first batch the cursor fetches. On PostgreSQL 16.2 that batch is ten
  -- rows, so the boundary is 10 and 11 open obligations, as the harness measures
  -- and as this file's header states. See this file's
  -- header and the harness beside it.
  SELECT array_agg(s.id) INTO v_ob_row_ids FROM (
    SELECT id FROM public.driver_obligations
     WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
     ORDER BY due_at ASC, created_at ASC, id ASC FOR UPDATE) s;
  FOREACH v_ob_row_id IN ARRAY COALESCE(v_ob_row_ids, ARRAY[]::uuid[]) LOOP
    SELECT * INTO ob FROM public.driver_obligations WHERE id = v_ob_row_id;$q$;
  v_qr_loop_a constant text := $q$  FOR ob IN SELECT * FROM public.driver_obligations
             WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
             ORDER BY due_at ASC, created_at ASC FOR UPDATE LOOP$q$;

  v_hf_lock_a constant text := $q$  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$q$;
BEGIN
  -- ── 1. the scan back to the loop ─────────────────────────────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('array_agg(s.id) INTO v_ob_row_ids' in v_def) = 0 THEN
    RAISE NOTICE '1347 rollback: the scan is already the loop 749 shipped';
  ELSE
    -- The account lock 1347 added before the loop is cut by its markers, not
    -- restored from a copy: the copy in this file would go stale the moment the
    -- migration's text changed, and then the rollback refuses on its own deploy.
    v_from := position('  -- 1347:ACCOUNT:START' in v_def);
    v_to   := position('  -- 1347:ACCOUNT:END' in v_def);
    IF v_from > 0 OR v_to > 0 THEN
      IF v_from = 0 OR v_to = 0 OR v_to < v_from THEN
        RAISE EXCEPTION '1347 rollback: the scan carries one of the account-lock markers but not the other (start=%, end=%); nothing has been changed by this attempt', v_from, v_to;
      END IF;
      -- the marker lines and the newline after the closing one, so what is left
      -- is byte for byte the text 1347 found
      v_def := substr(v_def, 1, v_from - 1)
            || substr(v_def, v_to + length('  -- 1347:ACCOUNT:END') + 1);
    END IF;
    -- The orders block sits before the obligations read, not inside the account
    -- span, so it is cut by markers of its own. Cutting it before the guard
    -- below is what makes that guard match: with the block still in the body,
    -- the patched text it names has the block in the middle of it.
    v_from := position('  -- 1347:ORDERS:START' in v_def);
    v_to   := position('  -- 1347:ORDERS:END' in v_def);
    IF v_from > 0 OR v_to > 0 THEN
      IF v_from = 0 OR v_to = 0 OR v_to < v_from THEN
        RAISE EXCEPTION '1347 rollback: the scan carries one of the orders-lock markers but not the other (start=%, end=%); nothing has been changed by this attempt', v_from, v_to;
      END IF;
      v_def := substr(v_def, 1, v_from - 1)
            || substr(v_def, v_to + length('  -- 1347:ORDERS:END') + 1);
    END IF;
    -- the guard reads the body after the cut: the account block sits inside the
    -- loop span, so the patched text it names only matches once the block is gone
    IF position(v_qr_loop_b in v_def) = 0 OR position(v_qr_decl_b in v_def) = 0 THEN
      RAISE EXCEPTION '1347 rollback: the scan''s patched text is not in the deployed body. Something other than 1347 changed it; nothing has been changed by this attempt';
    END IF;
    v_def := replace(v_def, v_qr_loop_b, v_qr_loop_a);
    v_def := replace(v_def, v_qr_decl_b, v_qr_decl_a);
    EXECUTE v_def;
    RAISE NOTICE '1347 rollback: the scan locks orders as it walks them again';
  END IF;

  -- ── 2. confirm_handoff back to the body this file replaced ──────────────
  DECLARE
    v_ch_now text;
  BEGIN
    SELECT md5(prosrc) INTO v_ch_now FROM pg_proc
     WHERE oid = 'public.confirm_handoff(uuid)'::regprocedure;
    IF v_ch_now = v_ch_pre_md5 THEN
      RAISE NOTICE '1347 rollback: confirm_handoff is already the body this file replaced';
    ELSIF v_ch_now IS DISTINCT FROM v_ch_post_md5 THEN
      RAISE EXCEPTION '1347 rollback: the deployed confirm_handoff is neither the body 1347 installed (md5 %) nor the body it replaced (md5 %); it is md5 %. Something else rewrote it, so this file will not restore a body over that change; nothing has been changed by this attempt', v_ch_post_md5, v_ch_pre_md5, v_ch_now;
    ELSE
      EXECUTE v_ch_pre_body;
      RAISE NOTICE '1347 rollback: confirm_handoff takes the obligation and the handoff row first again';
    END IF;
  END;

  -- ── 3. the two settle paths lose the orders-row lock ─────────────────────
  DECLARE
    v_ok_fn text[] := ARRAY['public.merchant_stop_remittance(uuid,numeric,text,text,uuid)',
                            'public.admin_settle_from_insurance(uuid)'];
    v_ok_one text;
    v_ok_def text;
  BEGIN
    FOREACH v_ok_one IN ARRAY v_ok_fn LOOP
      v_ok_def := pg_get_functiondef(v_ok_one::regprocedure);
      IF position(v_ok_span in v_ok_def) = 0 THEN
        RAISE NOTICE '1347 rollback: % does not carry the orders-row lock', v_ok_one;
        CONTINUE;
      END IF;
      EXECUTE replace(v_ok_def, v_ok_span, v_ok_anchor);
      RAISE NOTICE '1347 rollback: % takes the obligation first again', v_ok_one;
    END LOOP;
  END;

  -- ── postcheck: the pre-1347 text is what is installed ───────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('FOR ob IN SELECT * FROM public.driver_obligations' in v_def) = 0 THEN
    RAISE EXCEPTION '1347 rollback postcheck: the scan has no FOR ... FOR UPDATE loop';
  END IF;
  IF position('array_agg(s.id) INTO v_ob_row_ids' in v_def) > 0 THEN
    RAISE EXCEPTION '1347 rollback postcheck: the scan still locks its set in one statement';
  END IF;
  IF position('v_ob_row_ids uuid[]' in v_def) > 0 THEN
    RAISE EXCEPTION '1347 rollback postcheck: the scan still declares the set variables';
  END IF;
  IF position('1347:ACCOUNT:START' in v_def) > 0 OR position('1347:ORDERS:START' in v_def) > 0 THEN
    RAISE EXCEPTION '1347 rollback postcheck: the scan still carries the lock blocks this file installed';
  END IF;

  DECLARE
    v_ch_after text;
  BEGIN
    SELECT md5(prosrc) INTO v_ch_after FROM pg_proc
     WHERE oid = 'public.confirm_handoff(uuid)'::regprocedure;
    IF v_ch_after IS DISTINCT FROM v_ch_pre_md5 THEN
      RAISE EXCEPTION '1347 rollback postcheck: confirm_handoff is md5 % and not the body this file replaced (md5 %)', v_ch_after, v_ch_pre_md5;
    END IF;
  END;

  DECLARE
    v_ok_one2 text;
  BEGIN
    FOREACH v_ok_one2 IN ARRAY ARRAY['public.merchant_stop_remittance(uuid,numeric,text,text,uuid)',
                                     'public.admin_settle_from_insurance(uuid)'] LOOP
      IF position('-- 1347: the orders row, then the obligation'
                  in pg_get_functiondef(v_ok_one2::regprocedure)) > 0 THEN
        RAISE EXCEPTION '1347 rollback postcheck: % still takes the orders row first', v_ok_one2;
      END IF;
    END LOOP;
  END;

END
$rollback$;

-- ── drop the helper 1347 created ─────────────────────────────────────────────
-- 1347 creates public._1347_handoff_refusal(uuid, boolean), a SECURITY DEFINER function that
-- confirm_handoff calls. Restoring the two bodies leaves it in place with nothing calling it, so a
-- rollback that stops above this point leaves an object behind that this migration is the only
-- reason for - and the next reader has to work out whether something still depends on it. It is
-- dropped only when the body is the one 1347 installed: a function of that name that some later
-- change rewrote is not this file's to delete, and deleting it would take that change with it.
-- The precondition above refused unless this is 1347's body, and confirm_handoff is back to 894's
-- body above, so nothing calls it any more. plpgsql bodies are not dependency-tracked, so the drop
-- is not blocked by the reference that used to exist.
DROP FUNCTION IF EXISTS public._1347_handoff_refusal(uuid, boolean);
DO $r1347_drop$
BEGIN
  IF to_regprocedure('public._1347_handoff_refusal(uuid, boolean)') IS NOT NULL THEN
    RAISE EXCEPTION '1347 rollback postcheck: the mismatch helper 1347 created is still installed';
  END IF;
  RAISE NOTICE '1347 rollback: the mismatch helper 1347 created is dropped';
END
$r1347_drop$;
