-- Rollback for migration 892: the anon/authenticated REFERENCES and TRIGGER
-- grants on public.service_reviews_public.
--
-- This is a plain grant removal, so the rollback is the grant: it restores what
-- the baseline dump gave that one view, on the same two roles, and touches no
-- other relation.
--
-- The pin half is an assertion, not a re-pin. 892's header says this relation is
-- not in the pinned set, so restoring the grant cannot move a pin; a loop that
-- re-took every row whose hash differed would write a table that had already
-- drifted as the new baseline, and cashier_policy_pin_drift() would stop
-- reporting it. The precheck and the postcheck below say that out loud: any
-- drift here is somebody else's change, and this file refuses rather than
-- absorbing it.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DO $rb$
DECLARE
  v_drift text;
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RAISE NOTICE '892 rollback: no pin table in this database, nothing to assert';
    RETURN;
  END IF;
  SELECT string_agg(table_name, ', ' ORDER BY table_name) INTO v_drift
    FROM public.cashier_policy_pin_drift();
  ASSERT v_drift IS NULL,
    '892 rollback: a cashier policy pin had already drifted before this rollback (' || v_drift || ')';
END
$rb$;

DO $rb$
BEGIN
  IF to_regclass('public.service_reviews_public') IS NULL THEN
    RAISE NOTICE '892 rollback: service_reviews_public is absent, nothing to restore';
    RETURN;
  END IF;
  GRANT REFERENCES, TRIGGER ON TABLE public.service_reviews_public TO anon, authenticated;
  RAISE NOTICE '892 rollback: re-granted REFERENCES/TRIGGER on public.service_reviews_public';
END
$rb$;

DO $rb$
DECLARE
  v_drift text;
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN RETURN; END IF;
  SELECT string_agg(table_name, ', ' ORDER BY table_name) INTO v_drift
    FROM public.cashier_policy_pin_drift();
  ASSERT v_drift IS NULL,
    '892 rollback: restoring this grant moved a pin (' || v_drift
    || '); that means the relation is in the pinned set after all, and the pin has to be re-taken by hand, reviewed';
  RAISE NOTICE '892 rollback: no pin moved';
END
$rb$;
