-- 895 rollback: take the level out of the posting contract, and leave the
-- column and the report where they are.
--
-- RUN THIS BEFORE 888'S ROLLBACK. 895's patch sits on top of 888's: the posting
-- body returns `merchant_level` from the resolution 895 installed, and the
-- settlement writes it. 888's rollback drops the resolver that resolution came
-- from, so undoing 888 first leaves a posting body returning a field nothing
-- produces. 888's rollback refuses in that order and names this file.
--
-- WHAT THIS REVERSES. The three edits 895 made to
-- _749_post_remittance_commissions (the DECLARE, the rate line and the RETURN
-- row) go back to the shape 888 leaves: one call to _require_commission_rate,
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
-- re-apply of 895 picks it up as it is. The report function is dropped because
-- it is 895's own and nothing else reads it.

-- ── Refuse before touching anything if 888 is already gone ────────────────
DO $pre$
BEGIN
  IF to_regprocedure('public._require_commission_rate(text,uuid,uuid,uuid,text)') IS NULL THEN
    RAISE EXCEPTION '895 rollback: _require_commission_rate is missing, which means 888 has already been rolled back. This file must run before 888''s. Nothing has been changed by this attempt.';
  END IF;
END $pre$;

-- ── The posting body: back to 888's single refusing call ──────────────────
DO $poster$
DECLARE
  v_def text;
  v_r_decl constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;
  v_mres jsonb;   -- 895: the resolution the merchant's rate came from$q$;
  v_a_decl constant text := $q$DECLARE v_dr numeric; v_mr numeric; v_dc numeric; v_mc numeric; v_base numeric; v_mw numeric;$q$;
  v_r_rate constant text := $q$  -- 895: one resolution, and the level it answered at travels with the rate.
  v_mres := public._commission_rate_resolution('merchant', p_merchant, public._merchant_region(p_merchant));
  IF (v_mres->>'rate') IS NULL THEN
    RAISE EXCEPTION '749: no platform commission rate for % (seed missing): no active commission_rules row and no commission_rates row answered for it', 'merchant';
  END IF;
  v_mr := (v_mres->>'rate')::numeric;$q$;
  v_a_rate constant text := $q$  v_mr := public._require_commission_rate('merchant', p_merchant, public._merchant_region(p_merchant));$q$;
  v_r_ret constant text := $q$    'merchant_rate', v_mr, 'merchant_commission', v_mc,
    'merchant_level', CASE WHEN v_mw IS NOT NULL THEN v_mres->>'level' END);$q$;
  v_a_ret constant text := $q$    'merchant_rate', v_mr, 'merchant_commission', v_mc);$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  IF position('merchant_level' in v_def) = 0 THEN
    RAISE NOTICE '895 rollback: the posting body already returns no level';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r_rate, ''))) / length(v_r_rate) <> 1 THEN
    RAISE EXCEPTION '895 rollback: the 895 rate block not found exactly once (body drifted). Nothing has been changed by this attempt.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r_ret, ''))) / length(v_r_ret) <> 1 THEN
    RAISE EXCEPTION '895 rollback: the 895 RETURN row not found exactly once (body drifted). Nothing has been changed by this attempt.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r_decl, ''))) / length(v_r_decl) <> 1 THEN
    RAISE EXCEPTION '895 rollback: the 895 DECLARE anchor not found exactly once (body drifted). Nothing has been changed by this attempt.';
  END IF;
  EXECUTE replace(replace(replace(v_def, v_r_rate, v_a_rate), v_r_ret, v_a_ret), v_r_decl, v_a_decl);
END $poster$;

-- ── The settlement writer: back to PERFORM, writing no level ──────────────
DO $writer$
DECLARE
  v_def text;
  v_r_decl constant text := $q$DECLARE ob public.driver_obligations%ROWTYPE; v_post jsonb;   -- 895$q$;
  v_a_decl constant text := $q$DECLARE ob public.driver_obligations%ROWTYPE;$q$;
  v_r_post constant text := $q$    v_post := public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);
    -- 895: the level that answered for the merchant's rate comes back from the
    -- posting call itself, so the column describes the money that was posted.
    UPDATE public.driver_obligations
       SET resolution_level = v_post->>'merchant_level'
     WHERE id = p_obligation_id
       AND v_post ? 'merchant_level';$q$;
  v_a_post constant text := $q$    PERFORM public._749_post_remittance_commissions(ob.driver_id, ob.merchant_id, ob.order_id, ob.amount);$q$;
BEGIN
  v_def := pg_get_functiondef('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure);
  IF position('v_post ?' in v_def) = 0 THEN
    RAISE NOTICE '895 rollback: the settlement already records no level';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r_post, ''))) / length(v_r_post) <> 1 THEN
    RAISE EXCEPTION '895 rollback: the 895 settlement post block not found exactly once (body drifted). Nothing has been changed by this attempt.';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_r_decl, ''))) / length(v_r_decl) <> 1 THEN
    RAISE EXCEPTION '895 rollback: the 895 settlement DECLARE anchor not found exactly once (body drifted). Nothing has been changed by this attempt.';
  END IF;
  EXECUTE replace(replace(v_def, v_r_post, v_a_post), v_r_decl, v_a_decl);
END $writer$;

-- ── The report 895 added ─────────────────────────────────────────────────
DROP FUNCTION IF EXISTS public._settlements_without_a_configured_rule();

-- ── Postcheck ────────────────────────────────────────────────────────────
DO $check$
DECLARE
  v_bad text[] := ARRAY[]::text[];
  v_post text;
  v_settle text;
BEGIN
  v_post := pg_get_functiondef('public._749_post_remittance_commissions(uuid,uuid,uuid,numeric)'::regprocedure);
  v_settle := pg_get_functiondef('public._749_settle_obligation(uuid,text,numeric,numeric,numeric,numeric)'::regprocedure);
  IF position('merchant_level' in v_post) > 0 THEN
    v_bad := array_append(v_bad, 'the posting body still returns a level');
  END IF;
  IF position('_commission_rate_resolution' in v_post) > 0 THEN
    v_bad := array_append(v_bad, 'the posting body still resolves for a level');
  END IF;
  IF position('_require_commission_rate' in v_post) = 0 THEN
    v_bad := array_append(v_bad, 'the posting body no longer refuses a missing merchant rate');
  END IF;
  IF position('resolution_level' in v_settle) > 0 THEN
    v_bad := array_append(v_bad, 'the settlement still writes a level');
  END IF;
  IF to_regprocedure('public._settlements_without_a_configured_rule()') IS NOT NULL THEN
    v_bad := array_append(v_bad, 'the reconciliation report still exists');
  END IF;
  -- the column is kept on purpose; say so rather than silently leaving it
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'driver_obligations'
                    AND column_name = 'resolution_level') THEN
    RAISE NOTICE '895 rollback: resolution_level is already gone; the recorded levels went with it';
  END IF;
  IF array_length(v_bad, 1) > 0 THEN
    RAISE EXCEPTION '895 rollback postcheck: %', array_to_string(v_bad, '; ');
  END IF;
END $check$;
