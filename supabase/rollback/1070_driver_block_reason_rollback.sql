-- 861 rollback: put the dispatch gate back the way it was and drop the helper.
--
-- The gate is restored by splicing, not by re-declaring the whole function, for the same reason
-- 861 patched it that way: 706's same-merchant cap and 749's re-aim live in that body, and a
-- wholesale rewrite would silently drop them. The two original gate blocks are pinned below,
-- copied from master's 000_baseline.sql and from 749's replacement text at PR 611 head.
--
-- Order matters: the function is restored first, then the helper is dropped, so nothing is left
-- calling a function that no longer exists.

DO $rb$
DECLARE
  v_def text;
  v_tail text;
  v_start integer;
  v_end integer;
  v_block text;
BEGIN
  v_def := pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure);
  IF position('861: one helper' in v_def) = 0 THEN
    RAISE NOTICE '861 rollback: the gate does not ask the helper, nothing to restore';
  ELSE
    v_start := position('      -- 861: one helper' in v_def);
    v_tail := substr(v_def, v_start);
    v_end := position(chr(10) || '    ORDER BY dist_km ASC' in v_tail);
    IF v_end = 0 THEN
      RAISE EXCEPTION '861 rollback: end marker not found (body drifted)';
    END IF;
    IF position('v_goods_value numeric;' in v_def) > 0 THEN
      -- 749 is in the database: restore its re-aimed gate, capacity check and all.
      v_block := $blk749$      -- Settlement gate (cash only): no overdue open obligation and the
      -- weighted open total (open=1x, disputed=0.5x) stays within the ceiling.
      -- 749: the gate is KEPT and re-aimed (§4d): due_at is now the fixed
      -- 2h merchant deadline (§4a), and a third condition is added — the
      -- insurance capacity check (§4m): available insurance >= the order's
      -- goods value. Under-insured captains are skipped, not blocked. When
      -- the owner toggle is OFF, the capacity check is skipped (the dispatch
      -- falls back to the old gate). A withdrawal-suspended captain (§4p)
      -- is not offered cash orders. A locked captain (§4e) is not offered
      -- cash orders either — the lock is checked here directly, not via the
      -- sweep (LESSON-019).
      AND (
        NOT v_is_cash
        OR (
          NOT EXISTS (
            SELECT 1 FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status = 'open' AND ob.due_at < now()
          )
          AND COALESCE((
            SELECT sum(CASE WHEN ob.status = 'open' THEN ob.amount ELSE ob.amount / 2 END)
              FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status IN ('open','disputed')
          ), 0) <= v_ceiling
          AND NOT public._driver_insurance_withdrawal_suspended(d.id)
          AND (public._driver_lock_state(d.id)->>'state') IS DISTINCT FROM 'locked'
          AND (
            NOT public._insurance_enabled()
            OR v_goods_value IS NULL
            OR (SELECT o_available FROM public._driver_insurance_available(d.id)) >= v_goods_value
          )
        )
      )$blk749$;
    ELSE
      -- baseline body: restore the original two-term settlement gate.
      v_block := $blkbase$      -- Settlement gate (cash only): no overdue open obligation and the
      -- weighted open total (open=1x, disputed=0.5x) stays within the ceiling.
      AND (
        NOT v_is_cash
        OR (
          NOT EXISTS (
            SELECT 1 FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status = 'open' AND ob.due_at < now()
          )
          AND COALESCE((
            SELECT sum(CASE WHEN ob.status = 'open' THEN ob.amount ELSE ob.amount / 2 END)
              FROM public.driver_obligations ob
             WHERE ob.driver_id = d.id AND ob.status IN ('open','disputed')
          ), 0) <= v_ceiling
        )
      )$blkbase$;
    END IF;
    v_def := substr(v_def, 1, v_start - 1) || v_block || substr(v_tail, v_end);
    EXECUTE v_def;
    IF position('861: one helper' in pg_get_functiondef('public._dispatch_delivery_internal(uuid,numeric,integer)'::regprocedure)) > 0 THEN
      RAISE EXCEPTION '861 rollback: the gate still asks the helper';
    END IF;
  END IF;
END $rb$;

DROP FUNCTION IF EXISTS public.my_block_reason();
-- Both signatures, on purpose. 861 ships the three-argument form; the two-argument form only
-- exists on a database that took an earlier draft. Dropping the old one alone would be a no-op
-- that reports success - IF EXISTS makes it silent - and would leave a stray overload behind,
-- which also makes any one-argument call fail as "not unique".
DROP FUNCTION IF EXISTS public.driver_block_reason(uuid, numeric, boolean);
DROP FUNCTION IF EXISTS public.driver_block_reason(uuid, numeric);
