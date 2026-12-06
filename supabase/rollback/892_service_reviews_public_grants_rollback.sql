-- Rollback for migration 892: the anon/authenticated REFERENCES and TRIGGER
-- grants on public.service_reviews_public.
--
-- Two halves, both exact. A missing record is a refusal, not an empty restore: a
-- rollback that commits having restored nothing cannot tell "there was nothing to
-- restore" from "I did not restore anything", and it reports the second as the
-- first.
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
  r        record;
  v_pairs  int := 0;
  v_replaced text;
BEGIN
  -- A missing record is not "nothing to restore": it means this file cannot tell
  -- what 892 removed. Committing in that state would report success while leaving
  -- the privileges revoked, so it stops here and says which record is missing.
  IF to_regclass('public._892_revoked') IS NULL THEN
    RAISE EXCEPTION '892 rollback: public._892_revoked is missing, so the grants 892 removed are not '
      'recorded anywhere. Refusing to commit a rollback that would restore nothing.';
  END IF;
  -- A view that is gone with nothing recorded against it is a chain that stopped
  -- before 587: 892 revoked nothing, so there is nothing to put back. A view that is
  -- gone while grants are recorded against it is a restore that cannot happen.
  EXECUTE 'SELECT count(*) FROM public._892_revoked' INTO v_pairs;
  IF to_regclass('public.service_reviews_public') IS NULL THEN
    IF v_pairs = 0 THEN
      RAISE NOTICE '892 rollback: service_reviews_public is absent and no grant was recorded against it, nothing to restore';
      RETURN;
    END IF;
    RAISE EXCEPTION '892 rollback: public.service_reviews_public is absent but % grant(s) are recorded as '
      'removed from it, so they cannot be restored. Refusing to commit a rollback that would restore nothing.', v_pairs;
  END IF;

  SELECT string_agg(DISTINCT x.schema_name || '.' || x.relname, ', ')
    INTO v_replaced
    FROM public._892_revoked x
   WHERE to_regclass(format('%I.%I', x.schema_name, x.relname)) IS DISTINCT FROM x.rel_oid;
  ASSERT v_replaced IS NULL,
    '892 rollback: these relations are no longer the ones 892 acted on, so they must not be given its '
    'grants: ' || coalesce(v_replaced, '');

  -- The relation check is in the SELECT, not only in the ASSERT above, so that a
  -- hand-run that carries on past that raise still cannot hand a replacement the
  -- grants recorded against the original.
  v_pairs := 0;
  FOR r IN SELECT grantee, privilege, column_name FROM public._892_revoked x
            WHERE to_regclass(format('%I.%I', x.schema_name, x.relname)) = x.rel_oid
            ORDER BY grantee, privilege, column_name LOOP
    IF r.column_name = '' THEN
      EXECUTE format('GRANT %s ON TABLE public.service_reviews_public TO %I', r.privilege, r.grantee);
    ELSE
      -- a column-level grant the table-level revoke took with it
      EXECUTE format('GRANT %s (%I) ON TABLE public.service_reviews_public TO %I',
                     r.privilege, r.column_name, r.grantee);
    END IF;
    v_pairs := v_pairs + 1;
  END LOOP;
  RAISE NOTICE '892 rollback: re-granted % recorded grant(s) on public.service_reviews_public', v_pairs;
END
$rb$;

-- ─── the pins the restore moved, put back from the record ────────────────
-- The dump above is the before picture, printed and compared. The value that is
-- written back is the one 892 recorded before it moved the pin, because that is
-- the value that matches the surface this rollback just restored; recomputing it
-- from the live state would be a re-pin wearing a rollback's clothes.
DO $rb$
DECLARE
  v_other  text;
  v_unheld text;
  v_moved  int := 0;
  r        record;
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

  -- The pins describe the surface. Restoring them while any recorded grant is
  -- still missing would make the pin say "restored" about a surface that was not
  -- restored, so this half checks its own precondition before it writes anything.
  SELECT string_agg(x.schema_name || '.' || x.relname || ':'
                    || CASE WHEN x.column_name = '' THEN '' ELSE x.column_name || ':' END
                    || x.grantee || ':' || x.privilege, ', ' ORDER BY 1)
    INTO v_unheld
    FROM public._892_revoked x
   WHERE NOT (CASE WHEN x.column_name = ''
                   THEN has_table_privilege(x.grantee, format('%I.%I', x.schema_name, x.relname), x.privilege)
                   ELSE has_column_privilege(x.grantee, format('%I.%I', x.schema_name, x.relname),
                                             x.column_name, x.privilege)
              END);
  IF v_unheld IS NOT NULL THEN
    RAISE EXCEPTION '892 rollback: these recorded grants are still not held (%), so the pins are not '
      'restored: they would then describe a surface this rollback did not restore.', v_unheld;
  END IF;

  IF to_regclass('public._892_pin_before') IS NULL THEN
    RAISE EXCEPTION '892 rollback: public._892_pin_before is missing, so the pin 892 re-took is not '
      'recorded. Refusing to commit a rollback that would leave the pin describing the revoked surface.';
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
