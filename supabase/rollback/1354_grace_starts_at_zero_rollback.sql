-- Rollback for 1354_grace_starts_at_zero.sql.
--
-- Restores the below-zero episode start and the zero-debt 'grace' answer.
-- This REOPENS the defect 1354 closed: a wallet landing exactly on zero
-- starts no clock, and an episode at exactly zero never warns or locks.
-- Episodes 1354 backfilled at zero keep their grace_started_at; under the
-- restored bodies they read 'grace' forever until a posting clears them
-- (balance >= unlock_buffer clears, buffer default 0). That residue is
-- stated, not silently cleaned: clearing clocks is a money-adjacent
-- decision for whoever rolls back, with the rows visible by
-- balance = 0 AND grace_started_at IS NOT NULL.
-- Anchor patches with exactly-once guards, reverse of the migration.

DO $grace1354rb$
DECLARE
  v_def text; v_new text; v_fn text;
  v_pairs text[][] := ARRAY[
    ['grace_started_at = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN now()',
     'grace_started_at = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN now()'],
    ['grace_hours_at_start = CASE WHEN v_new <= 0 AND grace_started_at IS NULL THEN',
     'grace_hours_at_start = CASE WHEN v_new < 0 AND grace_started_at IS NULL THEN'],
    ['WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END',
     'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_started_at END'],
    ['WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END',
     'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE grace_hours_at_start END'],
    ['WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END',
     'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE locked_at END'],
    ['WHEN v_new > 0 AND v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END',
     'WHEN v_new >= COALESCE(v_buf, 0) THEN NULL ELSE override_until END']
  ];
  i integer;
BEGIN
  FOREACH v_fn IN ARRAY ARRAY[
    'public._dwallet_post(uuid, text, numeric, uuid, text, uuid)',
    'public._mwallet_post(uuid, text, numeric, uuid, text, uuid)']
  LOOP
    v_def := pg_get_functiondef(v_fn::regprocedure);
    IF position('v_new <= 0 AND grace_started_at IS NULL' in v_def) = 0 THEN
      RAISE NOTICE '1354 rollback: % not patched, nothing to restore', v_fn;
      CONTINUE;
    END IF;
    v_new := v_def;
    FOR i IN 1 .. array_length(v_pairs, 1) LOOP
      IF (length(v_new) - length(replace(v_new, v_pairs[i][1], ''))) / length(v_pairs[i][1]) <> 1 THEN
        RAISE EXCEPTION '1354 rollback: anchor % does not appear exactly once in live % (body drifted); refusing to guess', i, v_fn;
      END IF;
      v_new := replace(v_new, v_pairs[i][1], v_pairs[i][2]);
    END LOOP;
    EXECUTE v_new;
  END LOOP;

  FOREACH v_fn IN ARRAY ARRAY[
    'public._driver_lock_state(uuid)',
    'public._merchant_lock_state(uuid)']
  LOOP
    v_def := pg_get_functiondef(v_fn::regprocedure);
    IF position('ELSIF a.balance > 0 THEN' in v_def) = 0 THEN
      RAISE NOTICE '1354 rollback: % not patched, nothing to restore', v_fn;
      CONTINUE;
    END IF;
    IF (length(v_def) - length(replace(v_def, 'ELSIF a.balance > 0 THEN', ''))) / length('ELSIF a.balance > 0 THEN') <> 1 THEN
      RAISE EXCEPTION '1354 rollback: lock-state anchor does not appear exactly once in live % (body drifted); refusing to guess', v_fn;
    END IF;
    EXECUTE replace(v_def, 'ELSIF a.balance > 0 THEN', 'ELSIF v_debt <= 0 THEN');
  END LOOP;
END
$grace1354rb$;
