-- Rollback for migration 906: put back exactly what 906 recorded, and nothing else.
--
-- 906 wrote three small tables before it changed anything:
--   _906_revoked        the (schema, relation, grantee) pairs it revoked
--   _906_pin_before     the pin rows as they stood before the re-pin
--   _906_default_before the applier's default ACL rows in public it dropped
--
-- The rollback restores those rows and only those rows. It does not re-grant
-- every relation that looks like it should have the privilege, and it does not
-- recompute pins from whatever the database currently says: either of those
-- would restore more than 906 removed, and the second would write a drifted
-- table as the baseline. The pin restore is a copy of the dump, then an
-- assertion that every row matches it.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DO $pre$
DECLARE
  v_drift text;
BEGIN
  IF to_regclass('public._906_pin_before') IS NULL THEN
    RAISE EXCEPTION '906 rollback: _906_pin_before is missing, so there is no recorded state to restore';
  END IF;
  -- the function returns SETOF text: alias it before aggregating
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  ASSERT v_drift IS NULL,
    '906 rollback: a cashier policy pin had already drifted before this rollback (' || v_drift
    || '); restoring the recorded pins would hide that change';
END
$pre$;

-- ─── 1. the grants 906 removed, to the grantees that actually held them ────
DO $grant$
DECLARE
  r       record;
  v_count int := 0;
BEGIN
  FOR r IN SELECT schema_name, relname, grantee FROM public._906_revoked ORDER BY 1, 2, 3 LOOP
    EXECUTE format('GRANT REFERENCES, TRIGGER ON TABLE %I.%I TO %I',
                   r.schema_name, r.relname, r.grantee);
    v_count := v_count + 1;
  END LOOP;
  RAISE NOTICE '906 rollback: re-granted % recorded (relation, grantee) pairs', v_count;
  ASSERT v_count > 0, '906 rollback: _906_revoked is empty, nothing was recorded to restore';
END
$grant$;

-- ─── 2. the default ACL rows 906 dropped, as recorded ─────────────────────
DO $defaults$
DECLARE
  r       record;
  v_count int := 0;
BEGIN
  FOR r IN SELECT grantee, privileges FROM public._906_default_before ORDER BY grantee LOOP
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA public GRANT %s ON TABLES TO %I',
                   current_user, array_to_string(r.privileges, ', '), r.grantee);
    v_count := v_count + 1;
  END LOOP;
  RAISE NOTICE '906 rollback: restored % default ACL rows in public', v_count;
END
$defaults$;

-- ─── 3. the pins, copied from the dump rather than recomputed ─────────────
DO $pin$
DECLARE
  v_rows int;
  v_bad  text;
BEGIN
  UPDATE public.cashier_policy_pins p
     SET pin = b.pin, pinned_at = b.pinned_at
    FROM public._906_pin_before b
   WHERE p.table_name = b.table_name
     AND (p.pin IS DISTINCT FROM b.pin OR p.pinned_at IS DISTINCT FROM b.pinned_at);
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  RAISE NOTICE '906 rollback: restored % pin rows from the pre-906 dump', v_rows;

  SELECT string_agg(p.table_name, ', ' ORDER BY p.table_name) INTO v_bad
    FROM public.cashier_policy_pins p
    JOIN public._906_pin_before b USING (table_name)
   WHERE p.pin IS DISTINCT FROM b.pin;
  ASSERT v_bad IS NULL,
    '906 rollback: these pins do not match the pre-906 dump: ' || coalesce(v_bad, '');
END
$pin$;

-- ─── 4. postcheck, then drop the bookkeeping ──────────────────────────────
DO $chk$
DECLARE
  v_missing text;
  v_drift   text;
BEGIN
  -- every recorded pair holds both privileges again
  SELECT string_agg(r.schema_name || '.' || r.relname || ':' || r.grantee, ', ' ORDER BY 1)
    INTO v_missing
    FROM public._906_revoked r
   WHERE NOT (has_table_privilege(r.grantee, format('%I.%I', r.schema_name, r.relname), 'REFERENCES')
              AND has_table_privilege(r.grantee, format('%I.%I', r.schema_name, r.relname), 'TRIGGER'));
  ASSERT v_missing IS NULL,
    '906 rollback: these recorded pairs did not get both privileges back: ' || coalesce(v_missing, '');

  -- the function returns SETOF text: alias it before aggregating
  SELECT string_agg(d, ', ' ORDER BY d) INTO v_drift
    FROM public.cashier_policy_pin_drift() AS d;
  ASSERT v_drift IS NULL,
    '906 rollback: a pin still drifts after the restore: ' || coalesce(v_drift, '');
END
$chk$;

DROP TABLE public._906_revoked;
DROP TABLE public._906_pin_before;
DROP TABLE public._906_default_before;
DROP TABLE public._906_surface_before;
