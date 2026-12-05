-- Rollback for migration 892: the anon/authenticated REFERENCES and TRIGGER
-- grants on public.service_reviews_public.
--
-- This is a plain grant removal, so the rollback is the grant. It restores what
-- the baseline dump gave the view, on the same two roles, and re-takes any pin
-- that moved as a result, by the same rule 892 used: only pins that actually
-- differ are written, and each one is named in the log.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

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
  r       record;
  v_live  text;
  v_repin text[] := '{}';
BEGIN
  IF to_regclass('public.cashier_policy_pins') IS NULL THEN RETURN; END IF;
  FOR r IN SELECT table_name, pin FROM public.cashier_policy_pins ORDER BY table_name LOOP
    v_live := public._cashier_policy_set_md5(r.table_name);
    IF v_live IS DISTINCT FROM r.pin THEN
      UPDATE public.cashier_policy_pins SET pin = v_live, pinned_at = now()
       WHERE table_name = r.table_name;
      v_repin := v_repin || r.table_name;
    END IF;
  END LOOP;
  RAISE NOTICE '892 rollback: re-pinned %', coalesce(array_to_string(v_repin, ', '), '(none)');
END
$rb$;
