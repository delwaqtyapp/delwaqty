-- Rollback for 894: the handoff confirmation settles nothing again, the cash
-- handoff producer is gone, and the poster takes the driver rate lookup before
-- the merchant wallet again.
--
-- ORDER, AND WHY IT IS NOT 894 FIRST. Two migrations that run after 894 splice
-- text into the block 894 inserted into confirm_handoff:
--   896 adds the driver insurance account lock inside 894's settle block, and
--   907 replaces 894's insurance release line with one that resolves the
--       reservation's holder.
-- Reversing 894 while either is applied deletes their text and leaves a body
-- neither of them expects. So this file refuses, by name, until 907 and 896 are
-- reversed first. The reverse order for the chain is 913 (which replaces the
-- body whole, if it is applied), then 907, then 896, then 894.
--
-- WHAT IT RESTORES. The producer trigger and its function are dropped first, so
-- a goods obligation no longer writes a direct_handoffs row. Then
-- confirm_handoff loses the three insertions 894 made, by exact inverse
-- replacement, and _749_post_remittance_commissions loses the merchant-wallet
-- lock 894 put in front of the driver rate lookup.
--
-- WHY INVERSE REPLACEMENT AND NOT A PINNED BODY. Every replacement is guarded by
-- a count: the text 894 inserted must appear exactly once in the installed body
-- before it is removed. A body that has moved since 894 aborts the rollback
-- instead of restoring the wrong thing. The bodies are not copied back from a
-- stored pre-image, because the body this rollback sees depends on every
-- migration that ran after 894.
--
-- PROOF. md5(prosrc) and length of both bodies are printed before and after, so a
-- rehearsal can compare the post-image against a snapshot taken before the
-- rollback. The postcheck then asserts the structural property directly: each
-- text 894 replaced is present exactly once again, and each text it inserted is
-- gone. Round-tripped offline against the tree: 533's confirm_handoff body
-- (md5 409ebe8d3d13e351825b95703c2c62ba) and 749's poster body
-- (md5 26aa5548d310985210ae2d437a2a0ffc) each take 894's forward replacement and
-- this file's inverse back to the identical bytes.
--
-- WHAT IT CANNOT DO. direct_handoffs rows the producer already wrote stay. They
-- are real handovers between a captain and a shop, and deleting them would
-- destroy the record of money that changed hands. The goods obligations they
-- settled stay settled for the same reason. A rolled-back environment keeps the
-- settlements it made and stops making new ones.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

-- ─── 0. guards, before anything is dropped or replaced ───────────────────
DO $rb894_guard$
DECLARE
  v_co text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_po text := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  v_n int;
BEGIN
  IF position('handoff_confirmed' in v_co) = 0
     AND position('the merchant wallet is the higher-ranked lock' in v_po) = 0
     AND NOT EXISTS (SELECT 1 FROM pg_trigger
                      WHERE tgname = 'cash_handoff_after_goods_obligation' AND NOT tgisinternal)
     AND to_regprocedure('public._cash_handoff_from_goods_obligation()') IS NULL THEN
    RAISE NOTICE '894 rollback: already rolled back, nothing to do';
    RETURN;
  END IF;

  -- 907 splices 894's insurance release line; reversing 894 would delete it.
  IF position('rr.driver_id FROM public.driver_insurance_reservations rr' in v_co) > 0 THEN
    RAISE EXCEPTION '894 rollback: 907 is applied - it replaces the insurance release line inside the block 894 inserted, so reversing 894 would delete 907. Reverse 907 first.';
  END IF;
  -- 896 splices the insurance account lock inside 894's settle block.
  IF position('driver_insurance_accounts WHERE driver_id = v_drv FOR UPDATE' in v_co) > 0 THEN
    RAISE EXCEPTION '894 rollback: 896 is applied - it adds the insurance account lock inside the block 894 inserted, so reversing 894 would delete 896. Reverse 907 and 896 first.';
  END IF;

  RAISE NOTICE '894 rollback pre-image: confirm_handoff md5(prosrc)=% len=%',
    md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.confirm_handoff(uuid)'::regprocedure)),
    length((SELECT prosrc FROM pg_proc WHERE oid = 'public.confirm_handoff(uuid)'::regprocedure));
  RAISE NOTICE '894 rollback pre-image: poster md5(prosrc)=% len=%',
    md5((SELECT prosrc FROM pg_proc WHERE oid = 'public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure)),
    length((SELECT prosrc FROM pg_proc WHERE oid = 'public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure));
  v_n := (length(v_co) - length(replace(v_co, $rbr_decl$DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;
  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;   -- 894$rbr_decl$, ''))) / length($rbr_decl$DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;
  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;   -- 894$rbr_decl$);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '894 rollback: confirm_handoff DECLARE insertion found % times, expected exactly once', v_n;
  END IF;
  v_n := (length(v_co) - length(replace(v_co, $rbr_lock$  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$rbr_lock$, ''))) / length($rbr_lock$  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$rbr_lock$);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '894 rollback: confirm_handoff lock insertion found % times, expected exactly once', v_n;
  END IF;
  v_n := (length(v_co) - length(replace(v_co, $rbr_ret$  -- 894 (the 833 hook from 749's design note): both sides confirmed the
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
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);
      -- the order's insurance hold is the captain's money, and an order that is
      -- settled must not keep holding it (review on #759). The QR path releases
      -- it in the same breath; this path settles the same obligation, so it
      -- releases it too. _driver_insurance_release is idempotent.
      IF v_drv IS NOT NULL THEN
        PERFORM public._driver_insurance_release(v_drv, p_order_id);
      END IF;
      RETURN jsonb_build_object('ok', true, 'settled', true, 'settled_amount', v_ob_amount);
    END IF;
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  RETURN jsonb_build_object('ok', true);$rbr_ret$, ''))) / length($rbr_ret$  -- 894 (the 833 hook from 749's design note): both sides confirmed the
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
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);
      -- the order's insurance hold is the captain's money, and an order that is
      -- settled must not keep holding it (review on #759). The QR path releases
      -- it in the same breath; this path settles the same obligation, so it
      -- releases it too. _driver_insurance_release is idempotent.
      IF v_drv IS NOT NULL THEN
        PERFORM public._driver_insurance_release(v_drv, p_order_id);
      END IF;
      RETURN jsonb_build_object('ok', true, 'settled', true, 'settled_amount', v_ob_amount);
    END IF;
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  RETURN jsonb_build_object('ok', true);$rbr_ret$);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '894 rollback: confirm_handoff RETURN insertion found % times, expected exactly once', v_n;
  END IF;
  v_n := (length(v_po) - length(replace(v_po, $rbp_r$  -- 894: the merchant wallet is the higher-ranked lock in the global order
  -- (obligations, handoffs, insurance reservations, insurance accounts,
  -- merchant wallet, driver wallet, platform_commissions), so it is taken
  -- before any driver lock. stop_remittance and admin_settle_from_insurance
  -- already take it first through _merchant_cash_credit; the QR scan and the
  -- handoff confirmation did not, and two settlements on one order then
  -- deadlock on the two wallet rows while holding one of them.
  INSERT INTO public.merchant_commission_accounts (merchant_id)
  VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  PERFORM 1 FROM public.merchant_commission_accounts
   WHERE merchant_id = p_merchant FOR UPDATE;
  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$rbp_r$, ''))) / length($rbp_r$  -- 894: the merchant wallet is the higher-ranked lock in the global order
  -- (obligations, handoffs, insurance reservations, insurance accounts,
  -- merchant wallet, driver wallet, platform_commissions), so it is taken
  -- before any driver lock. stop_remittance and admin_settle_from_insurance
  -- already take it first through _merchant_cash_credit; the QR scan and the
  -- handoff confirmation did not, and two settlements on one order then
  -- deadlock on the two wallet rows while holding one of them.
  INSERT INTO public.merchant_commission_accounts (merchant_id)
  VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  PERFORM 1 FROM public.merchant_commission_accounts
   WHERE merchant_id = p_merchant FOR UPDATE;
  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$rbp_r$);
  IF v_n <> 1 THEN
    RAISE EXCEPTION '894 rollback: poster lock insertion found % times, expected exactly once', v_n;
  END IF;
  RAISE NOTICE '894 rollback: guards passed';
END
$rb894_guard$;

-- ─── 1. the producer stops producing ─────────────────────────────────────
DROP TRIGGER IF EXISTS cash_handoff_after_goods_obligation ON public.driver_obligations;

-- ─── 2. confirm_handoff returns to its pre-894 body ──────────────────────
DO $rb894_handoff$
DECLARE
  v_def text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
BEGIN
  IF position('handoff_confirmed' in v_def) = 0 THEN
    RAISE NOTICE '894 rollback: confirm_handoff already restored';
    RETURN;
  END IF;
  EXECUTE replace(replace(replace(v_def,
    $rb_r_decl$DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;
  v_state text; v_ob_id uuid; v_ob_amount numeric; v_drv uuid;   -- 894$rb_r_decl$, $rb_a_decl$DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;$rb_a_decl$),
    $rb_r_lock$  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$rb_r_lock$, $rb_a_lock$  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$rb_a_lock$),
    $rb_r_ret$  -- 894 (the 833 hook from 749's design note): both sides confirmed the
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
      PERFORM public._749_settle_obligation(v_ob_id, 'handoff_confirmed', v_ob_amount, v_ob_amount, 0, 0);
      -- the order's insurance hold is the captain's money, and an order that is
      -- settled must not keep holding it (review on #759). The QR path releases
      -- it in the same breath; this path settles the same obligation, so it
      -- releases it too. _driver_insurance_release is idempotent.
      IF v_drv IS NOT NULL THEN
        PERFORM public._driver_insurance_release(v_drv, p_order_id);
      END IF;
      RETURN jsonb_build_object('ok', true, 'settled', true, 'settled_amount', v_ob_amount);
    END IF;
    RETURN jsonb_build_object('ok', true, 'already', true);
  END IF;
  RETURN jsonb_build_object('ok', true);$rb_r_ret$, $rb_a_ret$  RETURN jsonb_build_object('ok', true);$rb_a_ret$);
END
$rb894_handoff$;

-- ─── 3. the poster loses the merchant-wallet lock ────────────────────────
DO $rb894_poster$
DECLARE
  v_def text := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
BEGIN
  IF position('the merchant wallet is the higher-ranked lock' in v_def) = 0 THEN
    RAISE NOTICE '894 rollback: poster already restored';
    RETURN;
  END IF;
  EXECUTE replace(v_def, $rb_p_r$  -- 894: the merchant wallet is the higher-ranked lock in the global order
  -- (obligations, handoffs, insurance reservations, insurance accounts,
  -- merchant wallet, driver wallet, platform_commissions), so it is taken
  -- before any driver lock. stop_remittance and admin_settle_from_insurance
  -- already take it first through _merchant_cash_credit; the QR scan and the
  -- handoff confirmation did not, and two settlements on one order then
  -- deadlock on the two wallet rows while holding one of them.
  INSERT INTO public.merchant_commission_accounts (merchant_id)
  VALUES (p_merchant) ON CONFLICT (merchant_id) DO NOTHING;
  PERFORM 1 FROM public.merchant_commission_accounts
   WHERE merchant_id = p_merchant FOR UPDATE;
  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$rb_p_r$, $rb_p_a$  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$rb_p_a$);
END
$rb894_poster$;

-- ─── 4. the producer function goes once nothing calls it ─────────────────
DROP FUNCTION IF EXISTS public._cash_handoff_from_goods_obligation();

-- ─── 5. postcheck: the pre-894 text is back, exactly ─────────────────────
DO $rb894_check$
DECLARE
  v_co text := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  v_po text := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  v_bad text[] := ARRAY[]::text[];
  v_n int;
BEGIN
  IF position('handoff_confirmed' in v_co) > 0 THEN
    v_bad := array_append(v_bad, 'confirm_handoff still settles the handoff');
  END IF;
  IF position('the merchant wallet is the higher-ranked lock' in v_po) > 0 THEN
    v_bad := array_append(v_bad, 'the poster still takes the merchant wallet first');
  END IF;
  v_n := (length(v_co) - length(replace(v_co, $rba_declc$DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;$rba_declc$, ''))) / length($rba_declc$DECLARE h public.direct_handoffs%ROWTYPE; v_uid uuid := auth.uid(); v_is_m boolean; v_is_d boolean;$rba_declc$);
  IF v_n <> 1 THEN
    v_bad := array_append(v_bad, 'confirm_handoff DECLARE text is present ' || v_n || ' times, expected exactly once');
  END IF;
  v_n := (length(v_co) - length(replace(v_co, $rba_lockc$  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$rba_lockc$, ''))) / length($rba_lockc$  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$rba_lockc$);
  IF v_n <> 1 THEN
    v_bad := array_append(v_bad, 'confirm_handoff lock text is present ' || v_n || ' times, expected exactly once');
  END IF;
  v_n := (length(v_co) - length(replace(v_co, $rba_retc$  RETURN jsonb_build_object('ok', true);$rba_retc$, ''))) / length($rba_retc$  RETURN jsonb_build_object('ok', true);$rba_retc$);
  IF v_n <> 1 THEN
    v_bad := array_append(v_bad, 'confirm_handoff RETURN text is present ' || v_n || ' times, expected exactly once');
  END IF;
  v_n := (length(v_po) - length(replace(v_po, $rbp_ac$  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$rbp_ac$, ''))) / length($rbp_ac$  v_dr := public._resolve_commission_rate('driver', p_driver, public._driver_region(p_driver));$rbp_ac$);
  IF v_n <> 1 THEN
    v_bad := array_append(v_bad, 'the poster rate lookup is present ' || v_n || ' times, expected exactly once');
  END IF;
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgname = 'cash_handoff_after_goods_obligation' AND NOT tgisinternal) THEN
    v_bad := array_append(v_bad, 'the producer trigger survived');
  END IF;
  IF to_regprocedure('public._cash_handoff_from_goods_obligation()') IS NOT NULL THEN
    v_bad := array_append(v_bad, 'the producer function survived');
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '894 rollback postcheck: %', array_to_string(v_bad, '; ');
  END IF;
  RAISE NOTICE '894 rollback post-image: confirm_handoff md5(prosrc)=% len=%',
    md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.confirm_handoff(uuid)'::regprocedure)),
    length((SELECT prosrc FROM pg_proc WHERE oid = 'public.confirm_handoff(uuid)'::regprocedure));
  RAISE NOTICE '894 rollback post-image: poster md5(prosrc)=% len=%',
    md5((SELECT prosrc FROM pg_proc WHERE oid = 'public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure)),
    length((SELECT prosrc FROM pg_proc WHERE oid = 'public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure));
  RAISE NOTICE '894 rollback: done';
END
$rb894_check$;
