-- Run after migration 892. Fixtures rolled back.
--
-- 892 revokes REFERENCES and TRIGGER from anon and authenticated on
-- public.service_reviews_public, records exactly what it took, and re-takes the
-- 471 pin for that view only after proving the revoke is the only change. This
-- file checks the parts a green apply cannot show:
--
--   A. the record tables exist, carry the columns the rollback reads, and are
--      closed to every client role by RLS as well as by the revokes;
--   B. the record is true against the catalog: every row names the relation it
--      acted on, and the grant it names is gone;
--   C. the replay guard raises on a second apply, and the one-row baseline marker
--      is present and closed, because that marker is what stops a replay from
--      recording a grant made after the original apply;
--   D. a table-level REFERENCES revoke takes the column-level grant with it, and
--      re-granting the recorded column row puts it back, WITH GRANT OPTION
--      included. That is the mechanism the record and the rollback rely on,
--      proven here on a scratch relation;
--   E. the pin describes the surface the revoke left, and the recorded baseline
--      is not that value, so it was written once and not overwritten.

BEGIN;

DO $$
DECLARE
  v_bad     text;
  v_rows    int;
  v_guard   boolean := false;
  v_has_pin boolean;
  v_oid     oid := to_regclass('public.service_reviews_public');
BEGIN
  -- ─── A. the record exists and is closed ────────────────────────────────
  ASSERT to_regclass('public._892_revoked') IS NOT NULL
     AND to_regclass('public._892_pin_before') IS NOT NULL
     AND to_regclass('public._892_baseline') IS NOT NULL,
    '892: the record tables are missing, so the rollback has nothing to restore from';

  -- the marker is what makes the baseline a one-time record: present means a
  -- replay records nothing, absent means this database was never fully applied
  ASSERT (SELECT count(*) FROM public._892_baseline) = 1,
    '892: _892_baseline holds ' || (SELECT count(*) FROM public._892_baseline)
    || ' rows; a missing marker means a replay would record grants made after the apply';

  SELECT string_agg(w.col, ', ' ORDER BY w.col) INTO v_bad
    FROM unnest(ARRAY['schema_name', 'relname', 'grantee', 'privilege', 'rel_oid', 'column_name']) AS w(col)
   WHERE NOT EXISTS (SELECT 1 FROM information_schema.columns i
                      WHERE i.table_schema = 'public' AND i.table_name = '_892_revoked'
                        AND i.column_name = w.col);
  ASSERT v_bad IS NULL,
    '892: _892_revoked is missing columns the rollback reads: ' || coalesce(v_bad, '');

  SELECT string_agg(c.relname, ', ' ORDER BY c.relname) INTO v_bad
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND c.relname IN ('_892_revoked', '_892_pin_before', '_892_baseline')
     AND NOT c.relrowsecurity;
  ASSERT v_bad IS NULL,
    '892: these record tables do not have RLS enabled: ' || coalesce(v_bad, '');

  ASSERT NOT has_table_privilege('anon', 'public._892_revoked', 'SELECT')
     AND NOT has_table_privilege('authenticated', 'public._892_revoked', 'SELECT')
     AND NOT has_table_privilege('service_role', 'public._892_revoked', 'SELECT')
     AND NOT has_table_privilege('anon', 'public._892_pin_before', 'SELECT')
     AND NOT has_table_privilege('authenticated', 'public._892_pin_before', 'SELECT')
     AND NOT has_table_privilege('service_role', 'public._892_pin_before', 'SELECT')
     AND NOT has_table_privilege('anon', 'public._892_baseline', 'SELECT')
     AND NOT has_table_privilege('authenticated', 'public._892_baseline', 'SELECT')
     AND NOT has_table_privilege('service_role', 'public._892_baseline', 'SELECT'),
    '892: a client role can read the record tables';

  ASSERT NOT has_function_privilege('anon', 'public._892_replay_guard()', 'EXECUTE')
     AND NOT has_function_privilege('authenticated', 'public._892_replay_guard()', 'EXECUTE'),
    '892: a client role can run the replay guard';

  -- ─── B. the record is true against the catalog ─────────────────────────
  SELECT string_agg(DISTINCT r.schema_name || '.' || r.relname, ', ' ORDER BY r.schema_name || '.' || r.relname)
    INTO v_bad
    FROM public._892_revoked r
   WHERE to_regclass(format('%I.%I', r.schema_name, r.relname)) IS DISTINCT FROM r.rel_oid;
  ASSERT v_bad IS NULL,
    '892: the record names relations that are no longer the ones it acted on: ' || coalesce(v_bad, '');

  SELECT string_agg(r.schema_name || '.' || r.relname
                    || CASE WHEN r.column_name = '' THEN '' ELSE '.' || r.column_name END
                    || ':' || r.grantee || ':' || r.privilege, ', ' ORDER BY 1)
    INTO v_bad
    FROM public._892_revoked r
   WHERE CASE WHEN r.column_name = ''
              THEN has_table_privilege(r.grantee, format('%I.%I', r.schema_name, r.relname), r.privilege)
              ELSE has_column_privilege(r.grantee, format('%I.%I', r.schema_name, r.relname),
                                        r.column_name, r.privilege)
         END;
  ASSERT v_bad IS NULL,
    '892: these recorded grants are still held, so the record and the revoke disagree: ' || coalesce(v_bad, '');

  SELECT string_agg(DISTINCT r.schema_name || '.' || r.relname || '.' || r.column_name, ', ')
    INTO v_bad
    FROM public._892_revoked r
   WHERE r.column_name <> ''
     AND NOT EXISTS (SELECT 1 FROM pg_attribute a
                      WHERE a.attrelid = to_regclass(format('%I.%I', r.schema_name, r.relname))
                        AND a.attname = r.column_name AND a.attnum > 0 AND NOT a.attisdropped);
  ASSERT v_bad IS NULL,
    '892: the record names columns that do not exist, so the rollback would fail on them: ' || coalesce(v_bad, '');

  -- ─── C. the replay guard raises once the record has rows ───────────────
  SELECT count(*) INTO v_rows FROM public._892_revoked;
  BEGIN
    PERFORM public._892_replay_guard();
  EXCEPTION WHEN raise_exception THEN
    v_guard := true;
  END;
  ASSERT v_guard = (v_rows > 0),
    CASE WHEN v_rows > 0
         THEN '892: the replay guard did not raise with ' || v_rows || ' recorded rows, so a second apply would rewrite the rollback baseline'
         ELSE '892: the replay guard raised on an empty record, so a first apply would be refused'
    END;

  -- ─── D. the column-level round trip, on a scratch relation ─────────────
  -- The record carries a column row only when one was held, so the file's own
  -- database cannot show the mechanism. This does, on a relation it creates and
  -- drops inside this transaction.
  CREATE TABLE public._892_probe (id int);
  GRANT REFERENCES (id) ON public._892_probe TO anon WITH GRANT OPTION;
  ASSERT has_column_privilege('anon', 'public._892_probe', 'id', 'REFERENCES'),
    '892: the probe grant did not land, so the rest of this check proves nothing';
  REVOKE REFERENCES ON TABLE public._892_probe FROM anon;
  ASSERT NOT has_column_privilege('anon', 'public._892_probe', 'id', 'REFERENCES'),
    '892: a table-level REFERENCES revoke left the column-level grant in place, so the column rows in the record would be unnecessary';
  ASSERT NOT has_column_privilege('anon', 'public._892_probe', 'id', 'REFERENCES WITH GRANT OPTION'),
    '892: the grant option survived the revoke, so recording it would be unnecessary';
  GRANT REFERENCES (id) ON public._892_probe TO anon WITH GRANT OPTION;
  ASSERT has_column_privilege('anon', 'public._892_probe', 'id', 'REFERENCES WITH GRANT OPTION'),
    '892: re-granting the recorded column row without its grant option restores the privilege but not the authority to delegate it';
  DROP TABLE public._892_probe;

  -- ─── E. the pin describes what the revoke left ─────────────────────────
  IF to_regclass('public.cashier_policy_pins') IS NOT NULL AND v_oid IS NOT NULL THEN
    SELECT EXISTS (SELECT 1 FROM public.cashier_policy_pins WHERE table_name = 'service_reviews_public')
      INTO v_has_pin;
    -- only meaningful when something was actually revoked: with an empty record the
    -- pin has no reason to move, and the baseline is correctly equal to it
    IF v_has_pin AND v_rows > 0 THEN
      ASSERT (SELECT pin FROM public.cashier_policy_pins WHERE table_name = 'service_reviews_public')
             = public._cashier_policy_set_md5('service_reviews_public'),
        '892: the pin for service_reviews_public does not describe the surface the revoke left';
      -- EXISTS, not a scalar comparison: a missing baseline row makes the scalar
      -- subquery NULL, and NULL IS DISTINCT FROM the live pin would pass while there
      -- is no baseline to roll back to at all.
      ASSERT EXISTS (SELECT 1 FROM public._892_pin_before b
                      WHERE b.table_name = 'service_reviews_public'
                        AND b.pin IS DISTINCT FROM
                            (SELECT p.pin FROM public.cashier_policy_pins p
                              WHERE p.table_name = 'service_reviews_public')),
        '892: no recorded baseline row for service_reviews_public differs from the live pin, so either the baseline is missing or it was overwritten';
    END IF;
  END IF;
END $$;

ROLLBACK;
