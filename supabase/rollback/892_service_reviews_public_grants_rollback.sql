-- Rollback for migration 892: the anon/authenticated REFERENCES and TRIGGER
-- grants on public.service_reviews_public.
--
-- Two halves, both exact.
--
-- The grants: 892 recorded the (grantee, privilege) pairs it actually removed in
-- public._892_revoked. This file grants those pairs and no others. Granting to
-- both roles regardless of which held the privilege would restore more than 892
-- removed, which is the same defect in the other direction.
--
-- The pin: 892 re-takes this view's pin when the database pins it, because a
-- revoke moves the hash. Restoring the grant moves the hash again, so a rollback
-- that only asserts "no pin moved" fails in exactly the state 892 supports. This
-- file dumps the pin table before it touches anything, restores the grant, then
-- puts back the pin rows that the restore moved - as the values they held before,
-- copied from the dump, not recomputed from the live state. A row that moved for
-- any other reason is refused rather than restored, and the before/after dump is
-- printed for both.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ─── precheck: nothing had drifted before this rollback ───────────────────
DO $rb$
DECLARE
  v_drift text;
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RAISE NOTICE '892 rollback: no pin table in this database, nothing to assert';
    RETURN;
  END IF;
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  ASSERT v_drift IS NULL,
    '892 rollback: a cashier policy pin had already drifted before this rollback ('
    || v_drift || '); restoring the grant here would hide that change';
END
$rb$;

-- ─── the before dump ─────────────────────────────────────────────────────
DROP TABLE IF EXISTS pg_temp._892_pin_before;
CREATE TABLE pg_temp._892_pin_before (table_name text, pin text, pinned_at timestamptz);

DO $rb$
DECLARE
  v_rows int;
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RETURN;
  END IF;
  INSERT INTO pg_temp._892_pin_before (table_name, pin, pinned_at)
  SELECT table_name, pin, pinned_at FROM public.cashier_policy_pins;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RAISE NOTICE '892 rollback: dumped % pin rows before restoring anything', v_rows;
END
$rb$;

-- ─── the grants, exactly the recorded pairs ──────────────────────────────
DO $rb$
DECLARE
  r       record;
  v_pairs int := 0;
BEGIN
  IF to_regclass('public._892_revoked') IS NULL THEN
    RAISE NOTICE '892 rollback: no _892_revoked record, nothing to restore';
    RETURN;
  END IF;
  IF to_regclass('public.service_reviews_public') IS NULL THEN
    RAISE NOTICE '892 rollback: service_reviews_public is absent, nothing to restore';
    RETURN;
  END IF;

  FOR r IN SELECT grantee, privilege FROM public._892_revoked ORDER BY grantee, privilege LOOP
    EXECUTE format('GRANT %s ON TABLE public.service_reviews_public TO %I', r.privilege, r.grantee);
    v_pairs := v_pairs + 1;
  END LOOP;
  RAISE NOTICE '892 rollback: re-granted % recorded (grantee, privilege) pairs on public.service_reviews_public', v_pairs;
END
$rb$;

-- ─── the pins the restore moved, put back from the record ────────────────
-- The dump above is the before picture, printed and compared. The value that is
-- written back is the one 892 recorded before it moved the pin, because that is
-- the value that matches the surface this rollback just restored; recomputing it
-- from the live state would be a re-pin wearing a rollback's clothes.
DO $rb$
DECLARE
  v_other text;
  v_moved int := 0;
  r       record;
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RETURN;
  END IF;

  -- Only the view this rollback re-granted on may have moved. Anything else is
  -- somebody else's change and is not this file's to absorb.
  SELECT string_agg(p.table_name, ', ' ORDER BY p.table_name) INTO v_other
    FROM public.cashier_policy_pins p
    JOIN pg_temp._892_pin_before b USING (table_name)
   WHERE p.pin IS DISTINCT FROM b.pin
     AND p.table_name <> 'service_reviews_public';
  ASSERT v_other IS NULL,
    '892 rollback: these pins moved while restoring the grant, and this rollback did not cause it: '
    || coalesce(v_other, '');

  IF to_regclass('public._892_pin_before') IS NULL THEN
    RAISE NOTICE '892 rollback: no _892_pin_before record, nothing to restore on the pin side';
  ELSE
    FOR r IN SELECT p.table_name, p.pin AS pin_after, b.pin AS pin_recorded
               FROM public.cashier_policy_pins p
               JOIN public._892_pin_before b USING (table_name) LOOP
      RAISE NOTICE '892 rollback: pin for % reads % and was % before 892; restoring the recorded value',
        r.table_name, r.pin_after, r.pin_recorded;
    END LOOP;

    UPDATE public.cashier_policy_pins p
       SET pin = b.pin, pinned_at = b.pinned_at
      FROM public._892_pin_before b
     WHERE p.table_name = b.table_name
       AND (p.pin IS DISTINCT FROM b.pin OR p.pinned_at IS DISTINCT FROM b.pinned_at);
    GET DIAGNOSTICS v_moved = ROW_COUNT;
    RAISE NOTICE '892 rollback: restored % pin row(s) from the record', v_moved;

    SELECT string_agg(p.table_name, ', ' ORDER BY p.table_name) INTO v_other
      FROM public.cashier_policy_pins p
      JOIN public._892_pin_before b USING (table_name)
     WHERE p.pin IS DISTINCT FROM b.pin;
    ASSERT v_other IS NULL,
      '892 rollback: these pins do not match the recorded value: ' || coalesce(v_other, '');
  END IF;

  SELECT string_agg(d, ', ' ORDER BY d) INTO v_other
    FROM public.cashier_policy_pin_drift() AS d;
  ASSERT v_other IS NULL,
    '892 rollback: a pin drifts after the restore: ' || coalesce(v_other, '');
END
$rb$;

DROP TABLE IF EXISTS public._892_revoked;
DROP TABLE IF EXISTS public._892_pin_before;
