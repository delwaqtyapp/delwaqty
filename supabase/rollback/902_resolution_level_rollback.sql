-- 902 rollback: take the level out of the posting contract, and leave the
-- column and the report where they are.
--
-- RUN THIS BEFORE 901'S ROLLBACK. 902's patch sits on top of 901's: the posting
-- body returns `merchant_level` from the resolution 902 installed, and the
-- settlement writes it. 901's rollback drops the resolver that resolution came
-- from, so undoing 901 first leaves a posting body returning a field nothing
-- produces. 901's rollback refuses in that order and names this file.
--
-- WHAT THIS REVERSES. The three edits 902 made to
-- _749_post_remittance_commissions (the DECLARE, the rate line and the RETURN
-- row) go back to the shape 901 leaves: one call to _require_commission_rate,
-- refusing a missing rate with the same 749 message, and no level in the
-- return. The settlement writer goes back to calling the posting function with
-- PERFORM and writing nothing. Both bodies are restored before anything is
-- dropped, so a stale anchor costs a refusal rather than a half-applied undo.
--
-- WHAT THIS DOES NOT REVERSE, on purpose. driver_obligations.resolution_level
-- and _settlements_without_a_configured_rule() stay. Dropping the column would
-- destroy the only record of which level priced each settled charge, and that
-- record cannot be rebuilt: the settlement is past and the configuration may
-- have changed since. A nullable column that nothing writes is inert, and a
-- re-apply of 902 picks it up as it is. The report function is dropped because
-- it is 902's own and nothing else reads it.

-- ── Refuse before touching anything if 901 is already gone ────────────────

DO $rollback$
DECLARE
  poster_v_def text;
  poster_v_r_decl constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;
  v_mres jsonb;   -- 902: the resolution the merchant's rate came from$q$;
  poster_v_a_decl constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;$q$;
  poster_v_r_rate constant text := $q$  -- 902: one resolution, and the level it answered at travels with the rate.
  v_mres := public._commission_rate_resolution('merchant', p_merchant, public._merchant_region(p_merchant));
  IF (v_mres->>'rate') IS NULL THEN
    RAISE EXCEPTION '749: no platform commission rate for % (seed missing): no active commission_rules row and no commission_rates row answered for it', 'merchant';
  END IF;
  v_mr := (v_mres->>'rate')::numeric;$q$;
  poster_v_a_rate constant text := $q$  v_mr := public._require_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));$q$;
  poster_v_r_ret constant text := $q$    'merchant_rate', v_mr, 'merchant_commission', v_mc,
    'merchant_level', CASE WHEN v_mw IS NOT NULL THEN v_mres->>'level' END);$q$;
  poster_v_a_ret constant text := $q$    'merchant_rate', v_mr, 'merchant_commission', v_mc);$q$;
  writer_v_def text;
  writer_v_r_decl constant text := $q$DECLARE ob public.driver_obligations%ROWTYPE; v_post jsonb;   -- 902$q$;
  writer_v_a_decl constant text := $q$DECLARE ob public.driver_obligations%ROWTYPE;$q$;
  writer_v_r_post constant text := $q$    v_post := public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);
    -- 902: the level that answered for the merchant's rate comes back from the
    -- posting call itself, so the column describes the money that was posted.
    -- COALESCE, because the debit may already carry the level the path that
    -- created it recorded: a direct order is charged at delivery or at payment
    -- confirmation by _direct_commission_post, and the settlement then prices
    -- nothing. Overwriting there would replace the level that priced the money
    -- with one from a call that took nothing.
    UPDATE public.driver_obligations
       SET resolution_level = COALESCE(v_post->>'merchant_level', resolution_level)
     WHERE id = p_obligation_id
       AND v_post ? 'merchant_level';$q$;
  writer_v_a_post constant text := $q$    PERFORM public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);$q$;
  direct_v_def text;
  direct_v_r_decl constant text := $q$  v_merchant_owner uuid; v_driver_uid uuid;
  v_mres jsonb;   -- 902: the resolution the merchant rate came from$q$;
  direct_v_a_decl constant text := $q$  v_merchant_owner uuid; v_driver_uid uuid;$q$;
  direct_v_r_rate constant text := $q$  -- 902: the level comes from the resolution that prices the debit, so this
  -- path records the provenance of the money it charges.
  v_mres := public._commission_rate_resolution('merchant', o.merchant_id, public._merchant_region(o.merchant_id));
  IF (v_mres->>'rate') IS NULL THEN
    RAISE EXCEPTION '749: no platform commission rate for % (seed missing)', 'merchant';
  END IF;
  v_m_rate := (v_mres->>'rate')::numeric;$q$;
  direct_v_a_rate constant text := $q$  v_m_rate := public._require_commission_rate('merchant', o.merchant_id, public._merchant_region(o.merchant_id));$q$;
  direct_v_r_post constant text := $q$  -- 902: the debit and its level are written by the same call. A replay returns
  -- NULL here and records nothing, leaving the level the original charge wrote.
  IF public._mwallet_post(o.merchant_id, 'commission', -v_m, p_order_id, 'order delivered', NULL) IS NOT NULL THEN
    UPDATE public.driver_obligations
       SET resolution_level = v_mres->>'level'
     WHERE order_id = p_order_id AND kind = 'goods'
       AND resolution_level IS NULL;
  END IF;$q$;
  direct_v_a_post constant text := $q$  PERFORM public._mwallet_post(o.merchant_id, 'commission', -v_m, p_order_id, 'order delivered', NULL);$q$;
  check_v_bad text[] := ARRAY[]::text[];
  check_v_post text;
  check_v_settle text;
  check_v_direct text;
BEGIN
  -- == pre ============================================================
  <<pre>>
  BEGIN
      IF to_regprocedure('public._require_commission_rate(text,uuid,uuid,uuid,text)') IS NULL THEN
        RAISE EXCEPTION '902 rollback: _require_commission_rate is missing, which means 901 has already been rolled back. This file must run before 901''s. Nothing has been changed by this attempt.';
      END IF;
  END;
  -- ── The posting body: back to 901's single refusing call ──────────────────
  -- == poster =========================================================
  <<poster>>
  BEGIN
      poster_v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
      IF position('merchant_level' in poster_v_def) = 0 THEN
        RAISE NOTICE '902 rollback: the posting body already returns no level';
        EXIT poster;
      END IF;
      IF (length(poster_v_def) - length(replace(poster_v_def, poster_v_r_rate, ''))) / length(poster_v_r_rate) <> 1 THEN
        RAISE EXCEPTION '902 rollback: the 902 rate block not found exactly once (body drifted). Nothing has been changed by this attempt.';
      END IF;
      IF (length(poster_v_def) - length(replace(poster_v_def, poster_v_r_ret, ''))) / length(poster_v_r_ret) <> 1 THEN
        RAISE EXCEPTION '902 rollback: the 902 RETURN row not found exactly once (body drifted). Nothing has been changed by this attempt.';
      END IF;
      IF (length(poster_v_def) - length(replace(poster_v_def, poster_v_r_decl, ''))) / length(poster_v_r_decl) <> 1 THEN
        RAISE EXCEPTION '902 rollback: the 902 DECLARE anchor not found exactly once (body drifted). Nothing has been changed by this attempt.';
      END IF;
      EXECUTE replace(replace(replace(poster_v_def, poster_v_r_rate, poster_v_a_rate), poster_v_r_ret, poster_v_a_ret), poster_v_r_decl, poster_v_a_decl);
  END;
  -- ── The settlement writer: back to PERFORM, writing no level ──────────────
  -- == writer =========================================================
  <<writer>>
  BEGIN
      writer_v_def := pg_get_functiondef('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure);
      IF position('v_post ?' in writer_v_def) = 0 THEN
        RAISE NOTICE '902 rollback: the settlement already records no level';
        EXIT writer;
      END IF;
      IF (length(writer_v_def) - length(replace(writer_v_def, writer_v_r_post, ''))) / length(writer_v_r_post) <> 1 THEN
        RAISE EXCEPTION '902 rollback: the 902 settlement post block not found exactly once (body drifted). Nothing has been changed by this attempt.';
      END IF;
      IF (length(writer_v_def) - length(replace(writer_v_def, writer_v_r_decl, ''))) / length(writer_v_r_decl) <> 1 THEN
        RAISE EXCEPTION '902 rollback: the 902 settlement DECLARE anchor not found exactly once (body drifted). Nothing has been changed by this attempt.';
      END IF;
      EXECUTE replace(replace(writer_v_def, writer_v_r_post, writer_v_a_post), writer_v_r_decl, writer_v_a_decl);
  END;
  -- ── The direct-payment post: back to the refusing call, recording no level ─
  -- == direct =========================================================
  <<direct>>
  BEGIN
      direct_v_def := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
      IF position('resolution_level = v_mres->>''level''' in direct_v_def) = 0 THEN
        RAISE NOTICE '902 rollback: the direct post records no level';
        EXIT direct;
      END IF;
      IF (length(direct_v_def) - length(replace(direct_v_def, direct_v_r_decl, ''))) / length(direct_v_r_decl) <> 1 THEN
        RAISE EXCEPTION '902 rollback: the 902 direct DECLARE anchor not found exactly once (body drifted). Nothing has been changed by this attempt.';
      END IF;
      IF (length(direct_v_def) - length(replace(direct_v_def, direct_v_r_rate, ''))) / length(direct_v_r_rate) <> 1 THEN
        RAISE EXCEPTION '902 rollback: the 902 direct rate block not found exactly once (body drifted). Nothing has been changed by this attempt.';
      END IF;
      IF (length(direct_v_def) - length(replace(direct_v_def, direct_v_r_post, ''))) / length(direct_v_r_post) <> 1 THEN
        RAISE EXCEPTION '902 rollback: the 902 direct wallet block not found exactly once (body drifted). Nothing has been changed by this attempt.';
      END IF;
      EXECUTE replace(replace(replace(direct_v_def, direct_v_r_rate, direct_v_a_rate), direct_v_r_post, direct_v_a_post), direct_v_r_decl, direct_v_a_decl);
  END;
  -- ── The report 902 added ─────────────────────────────────────────────────
  -- == ddl ============================================================
  EXECUTE $ddl$DROP FUNCTION IF EXISTS public._settlements_without_a_configured_rule();$ddl$;
  -- ── Postcheck ────────────────────────────────────────────────────────────
  -- == check ==========================================================
  <<check>>
  BEGIN
      check_v_post := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
      check_v_settle := pg_get_functiondef('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure);
      IF position('merchant_level' in check_v_post) > 0 THEN
        check_v_bad := array_append(check_v_bad, 'the posting body still returns a level');
      END IF;
      IF position('_commission_rate_resolution' in check_v_post) > 0 THEN
        check_v_bad := array_append(check_v_bad, 'the posting body still resolves for a level');
      END IF;
      IF position('_require_commission_rate' in check_v_post) = 0 THEN
        check_v_bad := array_append(check_v_bad, 'the posting body no longer refuses a missing merchant rate');
      END IF;
      IF position('resolution_level' in check_v_settle) > 0 THEN
        check_v_bad := array_append(check_v_bad, 'the settlement still writes a level');
      END IF;
      check_v_direct := pg_get_functiondef('public._direct_commission_post(uuid)'::regprocedure);
      IF position('resolution_level' in check_v_direct) > 0 THEN
        check_v_bad := array_append(check_v_bad, 'the direct post still records a level');
      END IF;
      IF position('_commission_rate_resolution' in check_v_direct) > 0 THEN
        check_v_bad := array_append(check_v_bad, 'the direct post still resolves for a level');
      END IF;
      IF position('_require_commission_rate' in check_v_direct) = 0 THEN
        check_v_bad := array_append(check_v_bad, 'the direct post no longer refuses a missing merchant rate');
      END IF;
      IF to_regprocedure('public._settlements_without_a_configured_rule()') IS NOT NULL THEN
        check_v_bad := array_append(check_v_bad, 'the reconciliation report still exists');
      END IF;
      -- the column is kept on purpose; say so rather than silently leaving it
      IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                      WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                        AND column_name = 'resolution_level') THEN
        RAISE NOTICE '902 rollback: resolution_level is already gone; the recorded levels went with it';
      END IF;
      IF array_length(check_v_bad, 1) > 0 THEN
        RAISE EXCEPTION '902 rollback postcheck: %', array_to_string(check_v_bad, '; ');
      END IF;
  END;
END $rollback$;
