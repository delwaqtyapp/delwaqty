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
--      Merchant rows update before driver rows: 894's global lock
--      order ranks merchant_commission_accounts above
--      driver_commission_accounts (894:48-54,155-159), and a
--      settlement running during application takes the pair in that
--      order; the reverse order here would deadlock against it.
--   5. Cap comparisons require positive debt (HOLD fix, code
--      7647667114 / security 7647667513): debt_cap = 0 is a permitted
--      owner configuration (CHECK debt_cap BETWEEN 0 AND 100000,
--      533:31 / 749:815; owner setters accept 0, 533:579 / 749:1079).
--      With point 3 alone, a zero balance falls past a.balance > 0
--      into v_debt >= v_cap with v_debt = GREATEST(-0, 0) = 0, so
--      0 >= 0 would lock a zero wallet instantly -- no warning, no
--      12 hours -- cancelling the owner rule this migration exists
--      for. Before 1354 the v_debt <= 0 branch shielded zero from
--      the cap check. So both cap comparisons (lock at v_cap,
--      warning at 0.8 * v_cap) gain a v_debt > 0 condition: zero
--      warns and locks by time only, and a real negative debt keeps
--      instant cap enforcement, at cap 0 included.
--
-- Test: supabase/tests/1354_grace_starts_at_zero_test.sql, plus the 1-14
-- section of sql_test_gaps_cash_window_test.sql flipped in the same PR
-- (it asserted zero starts nothing; that assertion is this defect).
-- Rollback: supabase/rollback/1354_grace_starts_at_zero_rollback.sql
-- (restores below-zero start; episodes started at zero keep their clock
-- until a posting clears them -- stated there, not hidden).

DO $grace1354_dpost$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._dwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure);
  IF position('v_new <= 0 AND grace_started_at IS NULL' in v_def) > 0 THEN
    RAISE NOTICE '1354: _dwallet_post already patched (grace at zero)';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, 'grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()', ''))) / length('grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 1 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()', 'grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()');
  IF (length(v_def) - length(replace(v_def, 'grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN', ''))) / length('grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 2 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN', 'grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END', ''))) / length('WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 3 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END', 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END', ''))) / length('WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 4 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END', 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END', ''))) / length('WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 5 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END', 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END', ''))) / length('WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 6 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END', 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END');
  EXECUTE v_def;
  IF position('v_new <= 0 AND grace_started_at IS NULL' in pg_get_functiondef('public._dwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1354: patch did not land on _dwallet_post';
  END IF;
END
$grace1354_dpost$;
DO $grace1354_mpost$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure);
  IF position('v_new <= 0 AND grace_started_at IS NULL' in v_def) > 0 THEN
    RAISE NOTICE '1354: _mwallet_post already patched (grace at zero)';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, 'grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()', ''))) / length('grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 1 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()', 'grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()');
  IF (length(v_def) - length(replace(v_def, 'grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN', ''))) / length('grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 2 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN', 'grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END', ''))) / length('WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 3 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END', 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END', ''))) / length('WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 4 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END', 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END', ''))) / length('WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 5 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END', 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END', ''))) / length('WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END') <> 1 THEN
    RAISE EXCEPTION '1354: anchor 6 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END', 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END');
  EXECUTE v_def;
  IF position('v_new <= 0 AND grace_started_at IS NULL' in pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1354: patch did not land on _mwallet_post';
  END IF;
END
$grace1354_mpost$;
DO $grace1354_dlock$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._driver_lock_state(uuid)'::regprocedure);
  IF position('ELSIF a.balance > 0 THEN' in v_def) > 0
     AND position('(v_debt > 0 AND v_debt >= v_cap)' in v_def) > 0
     AND position('(v_debt > 0 AND v_debt >= 0.8 * v_cap)' in v_def) > 0 THEN
    RAISE NOTICE '1354: _driver_lock_state already patched (zero can lock, cap needs positive debt)';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, 'ELSIF v_debt <= 0 THEN', ''))) / length('ELSIF v_debt <= 0 THEN') <> 1 THEN
    RAISE EXCEPTION '1354: lock-state anchor 1 does not appear exactly once in live _driver_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF v_debt <= 0 THEN', 'ELSIF a.balance > 0 THEN');
  IF (length(v_def) - length(replace(v_def, 'ELSIF now() >= v_end OR v_debt >= v_cap THEN', ''))) / length('ELSIF now() >= v_end OR v_debt >= v_cap THEN') <> 1 THEN
    RAISE EXCEPTION '1354: lock-state anchor 2 does not appear exactly once in live _driver_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF now() >= v_end OR v_debt >= v_cap THEN', 'ELSIF now() >= v_end OR (v_debt > 0 AND v_debt >= v_cap) THEN');
  IF (length(v_def) - length(replace(v_def, 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN', ''))) / length('ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN') <> 1 THEN
    RAISE EXCEPTION '1354: lock-state anchor 3 does not appear exactly once in live _driver_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN', 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR (v_debt > 0 AND v_debt >= 0.8 * v_cap) THEN');
  EXECUTE v_def;
  IF position('ELSIF a.balance > 0 THEN' in pg_get_functiondef('public._driver_lock_state(uuid)'::regprocedure)) = 0
     OR position('(v_debt > 0 AND v_debt >= v_cap)' in pg_get_functiondef('public._driver_lock_state(uuid)'::regprocedure)) = 0
     OR position('(v_debt > 0 AND v_debt >= 0.8 * v_cap)' in pg_get_functiondef('public._driver_lock_state(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1354: lock-state patch did not land on _driver_lock_state';
  END IF;
END
$grace1354_dlock$;
DO $grace1354_mlock$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure);
  IF position('ELSIF a.balance > 0 THEN' in v_def) > 0
     AND position('(v_debt > 0 AND v_debt >= v_cap)' in v_def) > 0
     AND position('(v_debt > 0 AND v_debt >= 0.8 * v_cap)' in v_def) > 0 THEN
    RAISE NOTICE '1354: _merchant_lock_state already patched (zero can lock, cap needs positive debt)';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, 'ELSIF v_debt <= 0 THEN', ''))) / length('ELSIF v_debt <= 0 THEN') <> 1 THEN
    RAISE EXCEPTION '1354: lock-state anchor 1 does not appear exactly once in live _merchant_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF v_debt <= 0 THEN', 'ELSIF a.balance > 0 THEN');
  IF (length(v_def) - length(replace(v_def, 'ELSIF now() >= v_end OR v_debt >= v_cap THEN', ''))) / length('ELSIF now() >= v_end OR v_debt >= v_cap THEN') <> 1 THEN
    RAISE EXCEPTION '1354: lock-state anchor 2 does not appear exactly once in live _merchant_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF now() >= v_end OR v_debt >= v_cap THEN', 'ELSIF now() >= v_end OR (v_debt > 0 AND v_debt >= v_cap) THEN');
  IF (length(v_def) - length(replace(v_def, 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN', ''))) / length('ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN') <> 1 THEN
    RAISE EXCEPTION '1354: lock-state anchor 3 does not appear exactly once in live _merchant_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN', 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR (v_debt > 0 AND v_debt >= 0.8 * v_cap) THEN');
  EXECUTE v_def;
  IF position('ELSIF a.balance > 0 THEN' in pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure)) = 0
     OR position('(v_debt > 0 AND v_debt >= v_cap)' in pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure)) = 0
     OR position('(v_debt > 0 AND v_debt >= 0.8 * v_cap)' in pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '1354: lock-state patch did not land on _merchant_lock_state';
  END IF;
END
$grace1354_mlock$;
-- Backfill: wallets already empty (or below) with no running episode start
-- their 12 hours at application time, snapshot included. Merchant rows
-- first, driver rows second: 894's global lock order (894:48-54) ranks
-- merchant_commission_accounts above driver_commission_accounts, and every
-- settlement path takes the pair in that order (894:155-159); updating in
-- the reverse order here would deadlock against a settlement running
-- during application.
UPDATE public.merchant_commission_accounts a
   SET grace_started_at = now(),
       grace_hours_at_start = public._resolve_grace_hours('merchant', a.merchant_id, public._merchant_region(a.merchant_id)),
       updated_at = now()
 WHERE a.balance <= 0 AND a.grace_started_at IS NULL;

UPDATE public.driver_commission_accounts a
   SET grace_started_at = now(),
       grace_hours_at_start = public._resolve_grace_hours('driver', a.driver_id, public._driver_region(a.driver_id)),
       updated_at = now()
 WHERE a.balance <= 0 AND a.grace_started_at IS NULL;
