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
-- Only this relation. Revoking the same two privileges from authenticated on
-- the cashier tables is the same hole in a different place, but those tables are
-- covered by cashier_policy_pins, whose hash includes REFERENCES and TRIGGER,
-- so closing them is a re-pin of the whole pinned set and belongs in its own
-- reviewed migration rather than riding along with this one.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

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

-- The pin hash covers REFERENCES and TRIGGER, so a revoke on a pinned table
-- drifts its pin. service_reviews_public is not in the pinned set, so this
-- should report (none); it is here so that a database where it IS pinned gets
-- its pin re-taken by this migration instead of going red in a test file that
-- has nothing to do with the change. Only pins that actually moved are written,
-- and each one is named in the log.
DO $mig$
DECLARE
  r       record;
  v_live  text;
  v_repin text[] := '{}';
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN
    RAISE NOTICE '892: no pin table in this database, nothing to re-pin';
    RETURN;
  END IF;

  FOR r IN SELECT table_name, pin FROM public.cashier_policy_pins ORDER BY table_name LOOP
    v_live := public._cashier_policy_set_md5(r.table_name);
    IF v_live IS DISTINCT FROM r.pin THEN
      UPDATE public.cashier_policy_pins SET pin = v_live, pinned_at = now()
       WHERE table_name = r.table_name;
      v_repin := v_repin || r.table_name;
    END IF;
  END LOOP;

  RAISE NOTICE '892: re-pinned %', coalesce(array_to_string(v_repin, ', '), '(none)');
END
$mig$;
