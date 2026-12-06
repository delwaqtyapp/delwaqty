-- 904 rollback: the remittance scan goes back to a FOR ... FOR UPDATE loop
-- that locks orders as it walks them, and confirm_handoff goes back to taking
-- the handoff row before the captain's insurance account.
--
-- Restore only: 904 creates no object, so there is nothing to drop. One DO
-- block, no BEGIN/COMMIT (the runner applies --single-transaction and a
-- COMMIT here would end its transaction early). The postcheck reads both
-- bodies back and proves the pre-904 text is what is installed.
DO $rollback$
DECLARE
  v_def text;
  v_from int;
  v_to   int;

  v_qr_decl_b constant text := $q$  ob RECORD; v_cash numeric; v_short numeric; v_consumed numeric; v_excess numeric;
  v_ob_row_ids uuid[]; v_ob_row_id uuid;$q$;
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
     ORDER BY due_at ASC, created_at ASC FOR UPDATE) s;
  FOREACH v_ob_row_id IN ARRAY COALESCE(v_ob_row_ids, ARRAY[]::uuid[]) LOOP
    SELECT * INTO ob FROM public.driver_obligations WHERE id = v_ob_row_id;$q$;
  v_qr_loop_a constant text := $q$  FOR ob IN SELECT * FROM public.driver_obligations
             WHERE driver_id = v_d AND merchant_id = v_m AND kind = 'goods' AND status = 'open'
             ORDER BY due_at ASC, created_at ASC FOR UPDATE LOOP$q$;
  v_qr_full_b constant text := $q$  END LOOP;

  -- 904: the token is marked used before the loop, and the amount was compared
  -- with the open set before that. The set is locked only when the loop starts,
  -- so an obligation that leaves it in between - a reassignment is one way -
  -- leaves part of the token unapplied while the token is already spent and the
  -- caller is told ok. Rescanning then answers 'already', so the captain is short
  -- and nothing says so. Raising rolls the whole scan back, used_at included:
  -- nothing is settled, the token stays usable, and the next scan sees the set as
  -- it is. A partial application is worse than a refusal.
  IF v_cash_left > 0 THEN
    RAISE EXCEPTION '904: one of these orders changed while the token was being scanned, so nothing was taken and nothing was settled (% of % left unapplied). The token is still unused; scan again', round(v_cash_left, 2), tok.amount;
  END IF;

  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;$q$;
  v_qr_full_a constant text := $q$  END LOOP;

  SELECT owner_user_id INTO v_m_user FROM public.merchants WHERE id = v_m;$q$;
  v_hf_lock_a constant text := $q$  PERFORM 1 FROM public.driver_obligations
   WHERE order_id = p_order_id AND kind = 'goods' FOR UPDATE;
  SELECT * INTO h FROM public.direct_handoffs WHERE order_id = p_order_id FOR UPDATE;$q$;
BEGIN
  -- ── 1. the scan back to the loop ─────────────────────────────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('array_agg(s.id) INTO v_ob_row_ids' in v_def) = 0 THEN
    RAISE NOTICE '904 rollback: the scan is already the loop 749 shipped';
  ELSE
    -- The account lock 904 added before the loop is cut by its markers, not
    -- restored from a copy: the copy in this file would go stale the moment the
    -- migration's text changed, and then the rollback refuses on its own deploy.
    v_from := position('  -- 904:ACCOUNT:START' in v_def);
    v_to   := position('  -- 904:ACCOUNT:END' in v_def);
    IF v_from > 0 OR v_to > 0 THEN
      IF v_from = 0 OR v_to = 0 OR v_to < v_from THEN
        RAISE EXCEPTION '904 rollback: the scan carries one of the account-lock markers but not the other (start=%, end=%); nothing has been changed by this attempt', v_from, v_to;
      END IF;
      -- the marker lines and the newline after the closing one, so what is left
      -- is byte for byte the text 904 found
      v_def := substr(v_def, 1, v_from - 1)
            || substr(v_def, v_to + length('  -- 904:ACCOUNT:END') + 1);
    END IF;
    -- the guard reads the body after the cut: the account block sits inside the
    -- loop span, so the patched text it names only matches once the block is gone
    IF position(v_qr_loop_b in v_def) = 0 OR position(v_qr_decl_b in v_def) = 0 THEN
      RAISE EXCEPTION '904 rollback: the scan''s patched text is not in the deployed body. Something other than 904 changed it; nothing has been changed by this attempt';
    END IF;
    v_def := replace(v_def, v_qr_full_b, v_qr_full_a);
    v_def := replace(v_def, v_qr_loop_b, v_qr_loop_a);
    v_def := replace(v_def, v_qr_decl_b, v_qr_decl_a);
    EXECUTE v_def;
    RAISE NOTICE '904 rollback: the scan locks orders as it walks them again';
  END IF;

  -- ── 2. confirm_handoff back to handoff-then-account ─────────────────────
  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('public.driver_insurance_accounts a' in v_def) = 0 THEN
    RAISE NOTICE '904 rollback: confirm_handoff is already the 894 shape';
  ELSE
    -- The span 904 installed is marked in the body, so this file cuts it rather
    -- than carrying a second copy of it: a copy is what goes stale the moment
    -- the migration changes, and then the rollback refuses on its own deploy.
    -- the markers are searched with their indentation: cutting from the bare
    -- dashes would leave the line's own two spaces behind and the restored body
    -- would differ from 894's by whitespace
    v_from := position('  -- 904:START' in v_def);
    v_to   := position('  -- 904:END' in v_def);
    IF v_from = 0 OR v_to = 0 OR v_to < v_from THEN
      RAISE EXCEPTION '904 rollback: confirm_handoff takes the account but the span 904 marked is not in the body (start=%, end=%); nothing has been changed by this attempt', v_from, v_to;
    END IF;
    v_def := substr(v_def, 1, v_from - 1) || v_hf_lock_a || substr(v_def, v_to + length('  -- 904:END'));
    EXECUTE v_def;
    RAISE NOTICE '904 rollback: confirm_handoff takes the handoff row before the account again';
  END IF;

  -- ── postcheck: the pre-904 text is what is installed ────────────────────
  v_def := pg_get_functiondef('public.captain_confirm_remittance_qr(text)'::regprocedure);
  IF position('FOR ob IN SELECT * FROM public.driver_obligations' in v_def) = 0 THEN
    RAISE EXCEPTION '904 rollback postcheck: the scan has no FOR ... FOR UPDATE loop';
  END IF;
  IF position('array_agg(s.id) INTO v_ob_row_ids' in v_def) > 0 THEN
    RAISE EXCEPTION '904 rollback postcheck: the scan still locks its set in one statement';
  END IF;
  IF position('v_ob_row_ids uuid[]' in v_def) > 0 THEN
    RAISE EXCEPTION '904 rollback postcheck: the scan still declares the set variables';
  END IF;
  IF position('904:ACCOUNT:START' in v_def) > 0 THEN
    RAISE EXCEPTION '904 rollback postcheck: the scan still takes the account before its loop';
  END IF;

  v_def := pg_get_functiondef('public.confirm_handoff(uuid)'::regprocedure);
  IF position('public.driver_insurance_accounts a' in v_def) > 0 THEN
    RAISE EXCEPTION '904 rollback postcheck: confirm_handoff still locks the account';
  END IF;
  IF position(v_hf_lock_a in v_def) = 0 THEN
    RAISE EXCEPTION '904 rollback postcheck: confirm_handoff''s 894 lock pair did not come back';
  END IF;
END
$rollback$;
