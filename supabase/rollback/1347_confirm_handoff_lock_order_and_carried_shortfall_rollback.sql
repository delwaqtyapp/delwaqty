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
-- The scan and the two settle paths reverse exact spans and keep unrelated
-- changes in those bodies. The scan restores the 896 pre-total lock too.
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

  v_ch_pre_md5  constant text := '0be9510a07249f5bde51903bf3cd704b';
  v_ch_post_md5 constant text := 'ff2c09bd58df42ae283587a806d94361';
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
  v_ob_row_ids uuid[]; v_ob_row_id uuid; v_ob_order_ids uuid[]; v_ob_ids_pre uuid[]; v_account_id uuid; v_account_ids uuid[];$q$;
  v_qr_decl_a constant text := $q$  ob RECORD; v_cash numeric; v_short numeric; v_consumed numeric; v_excess numeric;$q$;
  v_qr_loop_b constant text := $q$  -- 1347: both insurance helpers can reach the reservation holder even when
  -- the reservation is released. Lock every reachable account in driver-id
  -- order before the first wallet. Reassignment uses this same order.
  SELECT array_agg(q.id ORDER BY q.id) INTO v_account_ids FROM (
    SELECT v_d AS id UNION
    SELECT r.driver_id FROM public.driver_insurance_reservations r
     WHERE r.order_id = ANY (COALESCE(v_ob_order_ids, ARRAY[]::uuid[]))
       AND r.driver_id IS NOT NULL
  ) q;
  FOREACH v_account_id IN ARRAY v_account_ids LOOP
    INSERT INTO public.driver_insurance_accounts (driver_id) VALUES (v_account_id)
      ON CONFLICT (driver_id) DO NOTHING;
    PERFORM 1 FROM public.driver_insurance_accounts a WHERE a.driver_id = v_account_id FOR UPDATE;
  END LOOP;
  PERFORM 1 FROM public.driver_insurance_reservations r
   WHERE r.order_id = ANY (COALESCE(v_ob_order_ids, ARRAY[]::uuid[]))
   ORDER BY r.order_id FOR UPDATE;
  IF EXISTS (SELECT 1 FROM public.driver_insurance_reservations r
              WHERE r.order_id = ANY (COALESCE(v_ob_order_ids, ARRAY[]::uuid[]))
                AND r.driver_id IS NOT NULL AND NOT (r.driver_id = ANY(v_account_ids))) THEN
    RAISE EXCEPTION '1347: reservation ownership changed while taking the scan locks; scan again';
  END IF;
  FOREACH v_ob_row_id IN ARRAY COALESCE(v_ob_row_ids, ARRAY[]::uuid[]) LOOP
    SELECT * INTO ob FROM public.driver_obligations WHERE id = v_ob_row_id;$q$;
  v_qr_total_a constant text := $q$  -- 896: lock the obligation set BEFORE reading the total, so the total the
  -- token is validated against is the set this transaction holds. Read first and
  -- lock second, and a concurrent confirmation can settle rows in between: the
  -- token is then consumed against a set that no longer exists. Same rows, same
  -- order as the loop below.
  PERFORM 1 FROM public.driver_obligations
   WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
   ORDER BY due_at ASC, created_at ASC
   FOR UPDATE;
  SELECT COALESCE(sum(amount), 0) INTO v_total FROM public.driver_obligations
   WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open';$q$;
  v_qr_total_b constant text := $q$  -- 1347: snapshot ids without locks, then take orders in id order.
  SELECT array_agg(o.order_id), array_agg(o.id ORDER BY o.id)
    INTO v_ob_order_ids, v_ob_ids_pre
    FROM public.driver_obligations o
   WHERE o.driver_id = v_d AND o.merchant_id = v_m AND o.kind = 'goods' AND o.status = 'open';
  PERFORM 1 FROM public.orders o
   WHERE o.id = ANY (COALESCE(v_ob_order_ids, ARRAY[]::uuid[]))
   ORDER BY o.id FOR UPDATE;
  SELECT array_agg(s.id ORDER BY s.due_at, s.created_at, s.id), COALESCE(sum(s.amount), 0)
    INTO v_ob_row_ids, v_total FROM (
      SELECT id, due_at, created_at, amount FROM public.driver_obligations
       WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
       ORDER BY due_at ASC, created_at ASC, id ASC FOR UPDATE) s;
  IF (SELECT array_agg(x ORDER BY x) FROM unnest(v_ob_row_ids) x)
     IS DISTINCT FROM v_ob_ids_pre THEN
    RAISE EXCEPTION '1347: the open set changed while taking its locks; scan again';
  END IF;$q$;
  v_qr_loop_a constant text := $q$  FOR ob IN SELECT * FROM public.driver_obligations
             WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
             ORDER BY due_at ASC, created_at ASC FOR UPDATE LOOP$q$;

  v_hf_lock_a constant text := $q$  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$q$;
BEGIN
  -- ── 1. the scan back to the loop ─────────────────────────────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position(v_qr_total_a in v_def) > 0 AND position(v_qr_loop_a in v_def) > 0
     AND position(v_qr_decl_b in v_def) = 0 AND position(v_qr_total_b in v_def) = 0
     AND position(v_qr_loop_b in v_def) = 0 THEN
    RAISE NOTICE '1347 rollback: the scan has its pre-1347 lock order';
  ELSE
    IF (length(v_def) - length(replace(v_def, v_qr_total_b, ''))) / length(v_qr_total_b) <> 1
       OR (length(v_def) - length(replace(v_def, v_qr_loop_b, ''))) / length(v_qr_loop_b) <> 1
       OR (length(v_def) - length(replace(v_def, v_qr_decl_b, ''))) / length(v_qr_decl_b) <> 1 THEN
      RAISE EXCEPTION '1347 rollback: the scan has drifted; refusing a partial restore';
    END IF;
    EXECUTE replace(replace(replace(v_def, v_qr_total_b, v_qr_total_a),
                            v_qr_loop_b, v_qr_loop_a), v_qr_decl_b, v_qr_decl_a);
    RAISE NOTICE '1347 rollback: restored the 896 pre-total lock and the pre-1347 loop';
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
                            'public.admin_settle_from_insurance(uuid,text)'];
    v_ok_one text;
    v_ok_def text;
    v_ok_expected text;
  BEGIN
    FOREACH v_ok_one IN ARRAY v_ok_fn LOOP
      v_ok_expected := v_ok_span;
      IF v_ok_one LIKE 'public.merchant_stop_remittance(%' THEN
        v_ok_expected := replace(v_ok_expected, 'WHERE ob2.id = p_obligation_id)',
                                               'WHERE ob2.id = p_obligation_id AND ob2.merchant_id = v_m)');
        v_ok_expected := replace(v_ok_expected, 'WHERE id = p_obligation_id FOR UPDATE;',
                                               'WHERE id = p_obligation_id AND merchant_id = v_m FOR UPDATE;');
      END IF;
      v_ok_def := pg_get_functiondef(v_ok_one::regprocedure);
      IF position(v_ok_expected in v_ok_def) = 0 THEN
        RAISE NOTICE '1347 rollback: % does not carry the orders-row lock', v_ok_one;
        CONTINUE;
      END IF;
      IF (length(v_ok_def) - length(replace(v_ok_def, v_ok_expected, ''))) / length(v_ok_expected) <> 1 THEN
        RAISE EXCEPTION '1347 rollback: % has a duplicate lock span', v_ok_one;
      END IF;
      EXECUTE replace(v_ok_def, v_ok_expected, v_ok_anchor);
      RAISE NOTICE '1347 rollback: % takes the obligation first again', v_ok_one;
    END LOOP;
  END;

  -- ── postcheck: the pre-1347 text is what is installed ───────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('FOR ob IN SELECT * FROM public.driver_obligations' in v_def) = 0 THEN
    RAISE EXCEPTION '1347 rollback postcheck: the scan has no FOR ... FOR UPDATE loop';
  END IF;
  IF position(v_qr_total_a in v_def) = 0 OR position(v_qr_loop_a in v_def) = 0
     OR position(v_qr_decl_b in v_def) <> 0 OR position(v_qr_total_b in v_def) <> 0
     OR position(v_qr_loop_b in v_def) <> 0 THEN
    RAISE EXCEPTION '1347 rollback postcheck: the pre-1347 QR lock sequence was not restored';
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
                                     'public.admin_settle_from_insurance(uuid,text)'] LOOP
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
