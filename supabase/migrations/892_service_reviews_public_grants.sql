-- 892: close the one anon REFERENCES/TRIGGER grant that is ours to close.
--
-- 449's section 6 sweeps public for anon REFERENCES and TRIGGER. Twelve grant
-- rows survive on six relations. Five of those relations are extension objects
-- owned by supabase_admin, and no migration can revoke them: the applier is
-- postgres with is_superuser off, it is not the owner and not a member of the
-- owner role. 449 names those five as measured residue and asserts the list in
-- both directions.
--
-- The sixth is service_reviews_public: a view created by 587/588 and owned by
-- the role that applies migrations. That one is ours, and this file closes it.
--
-- Why nobody had found it: every sweep in this repo audits INSERT, UPDATE,
-- DELETE, TRUNCATE and MAINTAIN and stops there - 667's default-privilege sweep
-- and 864's relation sweep both do. REFERENCES and TRIGGER are the two
-- privileges nobody has ever looked at, so a view created after the last sweep
-- kept the grants the baseline dump gave it. The next sweep someone writes
-- should start from all seven privileges and not from the five.
--
-- Only this relation. The same two privileges from anon and authenticated on
-- everything else a migration can reach - 116 relations in public, two in
-- supabase_functions, and the applier's default ACL in public - are 906's, which
-- also re-pins the pinned set that a revoke there moves. This file stays about
-- the one view, and it moves no pin of its own.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ─── precheck: nothing has drifted, so any pin that moves below is ours ────
-- Without this, the re-pin block at the end would take whatever the database
-- currently says and write it as the baseline, which is how an unrelated change
-- gets laundered into a pin and stops being reported by cashier_policy_pin_drift().
DO $mig$
DECLARE
  v_drift text;
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RAISE NOTICE '892: no pin table in this database, nothing to assert';
    RETURN;
  END IF;
  SELECT string_agg(table_name, ', ' ORDER BY table_name) INTO v_drift
    FROM public.cashier_policy_pin_drift();
  ASSERT v_drift IS NULL,
    '892: a cashier policy pin had already drifted before this migration (' || v_drift
    || '); re-pinning it here would make someone else''s change the new baseline';
END
$mig$;

DO $mig$
BEGIN
  IF to_regclass('public.service_reviews_public') IS NULL THEN
    RAISE NOTICE '892: service_reviews_public is absent, nothing to revoke';
    RETURN;
  END IF;

  REVOKE REFERENCES, TRIGGER ON TABLE public.service_reviews_public FROM anon, authenticated;
  RAISE NOTICE '892: revoked REFERENCES/TRIGGER on public.service_reviews_public from anon and authenticated';
END
$mig$;

-- The pin hash covers REFERENCES and TRIGGER, so a revoke on a pinned relation
-- drifts its pin. This relation is not in the pinned set, so the expected
-- outcome here is (none). The block still handles the case where a database does
-- pin it: that pin moved because of the revoke above, the precheck proved
-- nothing had drifted before it, so it is this migration's to write. Any OTHER
-- pin that moved is refused, because this migration did not cause it.
DO $mig$
DECLARE
  r       record;
  v_live  text;
  v_moved text[] := '{}';
  v_other text[] := '{}';
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RAISE NOTICE '892: no pin table in this database, nothing to re-take';
    RETURN;
  END IF;

  FOR r IN SELECT table_name, pin FROM public.cashier_policy_pins ORDER BY table_name LOOP
    v_live := public._cashier_policy_set_md5(r.table_name);
    IF v_live IS DISTINCT FROM r.pin THEN
      IF r.table_name = 'service_reviews_public' THEN
        UPDATE public.cashier_policy_pins SET pin = v_live, pinned_at = now()
         WHERE table_name = r.table_name;
        v_moved := v_moved || r.table_name;
        RAISE NOTICE '892: re-pinned % from % to %', r.table_name, r.pin, v_live;
      ELSE
        v_other := v_other || r.table_name;
      END IF;
    END IF;
  END LOOP;

  ASSERT v_other = '{}',
    '892: these pins moved for a reason this migration did not cause: '
    || array_to_string(v_other, ', ');
  RAISE NOTICE '892: re-pinned %', coalesce(array_to_string(v_moved, ', '), '(none)');
END
$mig$;
