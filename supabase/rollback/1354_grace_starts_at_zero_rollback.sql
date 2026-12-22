-- Rollback for 1354_grace_starts_at_zero.sql.
--
-- Restores the below-zero episode start, the zero-debt 'grace' answer,
-- and the unguarded cap comparisons (the restored v_debt <= 0 branch
-- shields zero from them again, so debt_cap = 0 cannot lock a zero
-- wallet under the restored bodies either).
-- This REOPENS the defect 1354 closed: a wallet landing exactly on zero
-- starts no clock, and an episode at exactly zero never warns or locks.
-- Episodes 1354 backfilled at zero keep their grace_started_at; under the
-- restored bodies they read 'grace' forever until a posting clears them
-- (balance >= unlock_buffer clears, buffer default 0). That residue is
-- stated, not silently cleaned: clearing clocks is a money-adjacent
-- decision for whoever rolls back, with the rows visible by
-- balance = 0 AND grace_started_at IS NOT NULL.
-- Anchor patches with exactly-once guards, reverse of the migration.

DO $grace1354rb_dpost$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._dwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure);
  IF position('v_new <= 0 AND grace_started_at IS NULL' in v_def) = 0 THEN
    RAISE NOTICE '1354 rollback: _dwallet_post not patched, nothing to restore';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, 'grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()', ''))) / length('grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 1 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()', 'grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()');
  IF (length(v_def) - length(replace(v_def, 'grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN', ''))) / length('grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 2 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN', 'grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END', ''))) / length('WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 3 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END', 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END', ''))) / length('WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 4 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END', 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END', ''))) / length('WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 5 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END', 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END', ''))) / length('WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 6 does not appear exactly once in live _dwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END', 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END');
  EXECUTE v_def;
END
$grace1354rb_dpost$;
DO $grace1354rb_mpost$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._mwallet_post(uuid, text, numeric, uuid, text, uuid)'::regprocedure);
  IF position('v_new <= 0 AND grace_started_at IS NULL' in v_def) = 0 THEN
    RAISE NOTICE '1354 rollback: _mwallet_post not patched, nothing to restore';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, 'grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()', ''))) / length('grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 1 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()', 'grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()');
  IF (length(v_def) - length(replace(v_def, 'grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN', ''))) / length('grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 2 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN', 'grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END', ''))) / length('WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 3 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END', 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END', ''))) / length('WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 4 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END', 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END', ''))) / length('WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 5 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END', 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END');
  IF (length(v_def) - length(replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END', ''))) / length('WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: anchor 6 does not appear exactly once in live _mwallet_post (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END', 'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END');
  EXECUTE v_def;
END
$grace1354rb_mpost$;
DO $grace1354rb_dlock$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._driver_lock_state(uuid)'::regprocedure);
  IF position('ELSIF a.balance > 0 THEN' in v_def) = 0 THEN
    RAISE NOTICE '1354 rollback: _driver_lock_state not patched, nothing to restore';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, 'ELSIF a.balance > 0 THEN', ''))) / length('ELSIF a.balance > 0 THEN') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: lock-state anchor 1 does not appear exactly once in live _driver_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF a.balance > 0 THEN', 'ELSIF v_debt <= 0 THEN');
  IF (length(v_def) - length(replace(v_def, 'ELSIF now() >= v_end OR (v_debt > 0 AND v_debt >= v_cap) THEN', ''))) / length('ELSIF now() >= v_end OR (v_debt > 0 AND v_debt >= v_cap) THEN') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: lock-state anchor 2 does not appear exactly once in live _driver_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF now() >= v_end OR (v_debt > 0 AND v_debt >= v_cap) THEN', 'ELSIF now() >= v_end OR v_debt >= v_cap THEN');
  IF (length(v_def) - length(replace(v_def, 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR (v_debt > 0 AND v_debt >= 0.8 * v_cap) THEN', ''))) / length('ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR (v_debt > 0 AND v_debt >= 0.8 * v_cap) THEN') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: lock-state anchor 3 does not appear exactly once in live _driver_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR (v_debt > 0 AND v_debt >= 0.8 * v_cap) THEN', 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN');
  EXECUTE v_def;
END
$grace1354rb_dlock$;
DO $grace1354rb_mlock$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public._merchant_lock_state(uuid)'::regprocedure);
  IF position('ELSIF a.balance > 0 THEN' in v_def) = 0 THEN
    RAISE NOTICE '1354 rollback: _merchant_lock_state not patched, nothing to restore';
    RETURN;
  END IF;
  IF (length(v_def) - length(replace(v_def, 'ELSIF a.balance > 0 THEN', ''))) / length('ELSIF a.balance > 0 THEN') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: lock-state anchor 1 does not appear exactly once in live _merchant_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF a.balance > 0 THEN', 'ELSIF v_debt <= 0 THEN');
  IF (length(v_def) - length(replace(v_def, 'ELSIF now() >= v_end OR (v_debt > 0 AND v_debt >= v_cap) THEN', ''))) / length('ELSIF now() >= v_end OR (v_debt > 0 AND v_debt >= v_cap) THEN') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: lock-state anchor 2 does not appear exactly once in live _merchant_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF now() >= v_end OR (v_debt > 0 AND v_debt >= v_cap) THEN', 'ELSIF now() >= v_end OR v_debt >= v_cap THEN');
  IF (length(v_def) - length(replace(v_def, 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR (v_debt > 0 AND v_debt >= 0.8 * v_cap) THEN', ''))) / length('ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR (v_debt > 0 AND v_debt >= 0.8 * v_cap) THEN') <> 1 THEN
    RAISE EXCEPTION '1354 rollback: lock-state anchor 3 does not appear exactly once in live _merchant_lock_state (body drifted); refusing to guess';
  END IF;
  v_def := replace(v_def, 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR (v_debt > 0 AND v_debt >= 0.8 * v_cap) THEN', 'ELSIF now() >= v_end - make_interval(hours => s.warn_lead_hours) OR v_debt >= 0.8 * v_cap THEN');
  EXECUTE v_def;
END
$grace1354rb_mlock$;
