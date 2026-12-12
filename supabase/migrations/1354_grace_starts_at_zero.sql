-- 1354: the 12-hour grace starts at zero, not below it.
--
-- Number: 1354 by the recorded procedure (CONTRIBUTING "Migration numbers",
-- re-verified live 2026-12-12 ~09:22 EET on master
-- 5dbfff7a079f177136defc34af57c4842a1c2868): highest on master is 1353;
-- claimed by open PRs (754 listed): 1357, 1360-1365, 1367 and 1370;
-- 1354 unclaimed, the next free. Provisional until merge,
-- as the procedure states; the merge-time allocator/DB keeper settles it.
-- No production application by this lane.
--
-- Owner rule (MEMORY §4): an empty commission wallet gets a warning, then
-- 12 hours of grace, then the account goes offline. On master the episode
-- starts only BELOW zero: `v_new < 0` in _dwallet_post (749:931,935) and
-- _mwallet_post (533:239, patched by 749:3999-4006), so a wallet landing
-- exactly on zero -- the common case, balance exactly equal to the
-- commission -- never starts the clock, never warns and never locks.
-- Worse, _driver_lock_state (749:897) and _merchant_lock_state (533:204)
-- answer 'grace' whenever `v_debt <= 0`, so even an episode that exists
-- can never warn or lock while the balance sits at exactly zero.
--
-- Fix, anchor patches with exactly-once guards (749/1256 style), no body
-- re-issued:
--   1. Episode start: `v_new < 0` -> `v_new <= 0` (start line and the
--      grace-hours snapshot line, both wallets).
--   2. Episode clear: `v_new >= COALESCE(v_buf, 0)` ->
--      `v_new > 0 AND v_new >= COALESCE(v_buf, 0)` on all four clear
--      lines (grace_started_at, grace_hours_at_start, locked_at,
--      override_until). Without this, unlock_buffer's default 0
--      (749:800 / 533:17) would start and clear the episode in the same
--      posting at exactly zero. A positive balance below a positive
--      buffer still keeps the episode, exactly as before.
--   3. Lock state: `ELSIF v_debt <= 0` -> `ELSIF a.balance > 0`. At
--      exactly zero the time checks now run (warning at the lead, locked
--      at grace end, sweep takes the captain offline); a positive
--      balance below the buffer stays 'grace' and never locks, as before.
--   4. Backfill: existing accounts sitting at balance <= 0 with no
--      episode get grace_started_at = now() and the resolved snapshot,
--      so the rule reaches wallets already empty today instead of only
--      the next posting. They get the full 12 hours from application.
--
-- Test: supabase/tests/1354_grace_starts_at_zero_test.sql, plus the 1-14
-- section of sql_test_gaps_cash_window_test.sql flipped in the same PR
-- (it asserted zero starts nothing; that assertion is this defect).
-- Rollback: supabase/rollback/1354_grace_starts_at_zero_rollback.sql
-- (restores below-zero start; episodes started at zero keep their clock
-- until a posting clears them -- stated there, not hidden).

DO $grace1354$
DECLARE
  v_def text; v_new text; v_fn text;
  v_pairs text[][] := ARRAY[
    -- episode start + snapshot (both post functions)
    ['grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()',
     'grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()'],
    ['grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN',
     'grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN'],
    -- episode clear lines: zero must not clear what zero started
    ['WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END',
     'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END'],
    ['WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END',
     'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END'],
    ['WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END',
     'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END'],
    ['WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END',
     'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END']
  ];
  i integer;
BEGIN
  FOREACH v_fn IN ARRAY ARRAY[
    'public._dwallet_post(uuid, text, numeric, uuid, text, uuid)',
    'public._mwallet_post(uuid, text, numeric, uuid, text, uuid)']
  LOOP
    v_def := pg_get_functiondef(v_fn::regprocedure);
    IF position('v_new <= 0 AND grace_started_at IS NULL' in v_def) > 0 THEN
      RAISE NOTICE '1354: % already patched (grace at zero)', v_fn;
      CONTINUE;
    END IF;
    v_new := v_def;
    FOR i IN 1 .. array_length(v_pairs, 1) LOOP
      IF (length(v_new) - length(replace(v_new, v_pairs[i][1], ''))) / length(v_pairs[i][1]) <> 1 THEN
        RAISE EXCEPTION '1354: anchor % does not appear exactly once in live % (body drifted); refusing to guess', i, v_fn;
      END IF;
      v_new := replace(v_new, v_pairs[i][1], v_pairs[i][2]);
    END LOOP;
    EXECUTE v_new;
    IF position('v_new <= 0 AND grace_started_at IS NULL' in pg_get_functiondef(v_fn::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1354: patch did not land on %', v_fn;
    END IF;
  END LOOP;

  FOREACH v_fn IN ARRAY ARRAY[
    'public._driver_lock_state(uuid)',
    'public._merchant_lock_state(uuid)']
  LOOP
    v_def := pg_get_functiondef(v_fn::regprocedure);
    IF position('ELSIF a.balance > 0 THEN' in v_def) > 0 THEN
      RAISE NOTICE '1354: % already patched (zero can lock)', v_fn;
      CONTINUE;
    END IF;
    IF (length(v_def) - length(replace(v_def, 'ELSIF v_debt <= 0 THEN', ''))) / length('ELSIF v_debt <= 0 THEN') <> 1 THEN
      RAISE EXCEPTION '1354: lock-state anchor does not appear exactly once in live % (body drifted); refusing to guess', v_fn;
    END IF;
    EXECUTE replace(v_def, 'ELSIF v_debt <= 0 THEN', 'ELSIF a.balance > 0 THEN');
    IF position('ELSIF a.balance > 0 THEN' in pg_get_functiondef(v_fn::regprocedure)) = 0 THEN
      RAISE EXCEPTION '1354: lock-state patch did not land on %', v_fn;
    END IF;
  END LOOP;
END
$grace1354$;

-- Backfill: wallets already empty (or below) with no running episode start
-- their 12 hours at application time, snapshot included.
UPDATE public.driver_commission_accounts a
   SET grace_started_at = now(),
       grace_hours_at_start = public._resolve_grace_hours('driver', a.driver_id, public._driver_region(a.driver_id)),
       updated_at = now()
 WHERE a.balance <= 0 AND a.grace_started_at IS NULL;

UPDATE public.merchant_commission_accounts a
   SET grace_started_at = now(),
       grace_hours_at_start = public._resolve_grace_hours('merchant', a.merchant_id, public._merchant_region(a.merchant_id)),
       updated_at = now()
 WHERE a.balance <= 0 AND a.grace_started_at IS NULL;
