-- Run after migration 943. Everything is rolled back.
--
-- Written to run on any database, not only on production: the audited tables may be
-- missing in a partial schema, and the migration skips them by design. So the delete and
-- truncate paths are proved on a temporary probe table carrying the same triggers, and
-- the real-table test only runs where the real table exists.
--
-- Verifies:
--   A. every table in the list that EXISTS here carries both triggers, and
--      audit.trigger_coverage agrees with reality (instrumented true for what is present,
--      false with a reason for what is not);
--   B. a DELETE writes one audit row with the right table, operation, transaction id and
--      old-row image;
--   C. a TRUNCATE writes exactly one audit row - the row trigger does not fire on it, so
--      this is the only proof that the statement trigger is wired;
--   D. no application role can insert, update or delete on audit.row_deletions, and
--      anon/authenticated cannot read it;
--   E. a rolled-back delete leaves no audit row: the audit write is in the same
--      transaction as the delete, deliberately;
--   F. on a real audited table where one exists (supabase_migrations.schema_migrations),
--      the same delete path works through the deployed trigger, not just the probe;
--   G. retention: a row older than audit.retention_days() is purged, a row inside the
--      window is not, a second purge removes nothing, and no application role can call the
--      purge - an app role that can erase the trail defeats the table.
BEGIN;

CREATE FUNCTION pg_temp.must_fail(stmt text, label text, st text DEFAULT '42501')
RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  BEGIN
    EXECUTE stmt;
  EXCEPTION WHEN OTHERS THEN
    IF SQLSTATE <> st THEN
      RAISE EXCEPTION 'wrong error for %: got % (%), expected %', label, SQLSTATE, SQLERRM, st;
    END IF;
    RETURN;
  END;
  RAISE EXCEPTION 'expected failure but succeeded: %', label;
END $f$;

-- A. coverage ---------------------------------------------------------------
DO $$
DECLARE
  t         text;
  n         int;
  present   int := 0;
  bad       text[] := '{}';
  cov       boolean;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'public.orders','public.rides','public.payment_transactions',
    'public.wallet_funding_requests','public.platform_commissions',
    'public.merchant_commission_ledger','public.pos_sale_payments',
    'supabase_migrations.schema_migrations']
  LOOP
    SELECT instrumented INTO cov FROM audit.trigger_coverage WHERE table_name = t;
    IF cov IS NULL THEN
      bad := bad || format('%s missing from audit.trigger_coverage', t);
    END IF;

    IF to_regclass(t) IS NULL THEN
      IF cov IS TRUE THEN
        bad := bad || format('%s does not exist but coverage says instrumented', t);
      END IF;
      CONTINUE;
    END IF;

    present := present + 1;
    IF cov IS NOT TRUE THEN
      bad := bad || format('%s exists but coverage says not instrumented', t);
    END IF;

    SELECT count(*) INTO n
      FROM pg_trigger tg
      JOIN pg_class c ON c.oid = tg.tgrelid
      JOIN pg_namespace ns ON ns.oid = c.relnamespace
     WHERE NOT tg.tgisinternal
       AND tg.tgname IN ('trg_audit_delete','trg_audit_truncate')
       AND (ns.nspname || '.' || c.relname) = t;
    IF n <> 2 THEN
      bad := bad || format('%s has %s trigger(s), expected 2', t, n);
    END IF;
  END LOOP;

  IF array_length(bad, 1) IS NOT NULL THEN
    RAISE EXCEPTION 'A: % problem(s): %', array_length(bad, 1), array_to_string(bad, ' | ');
  END IF;
  RAISE NOTICE 'A: % of 8 audited table(s) present here, all instrumented', present;
END $$;

-- B and C. the delete and truncate paths, on a probe ------------------------
CREATE TABLE pg_temp.audit_probe (id int primary key, note text);
CREATE TRIGGER trg_audit_delete AFTER DELETE ON pg_temp.audit_probe
  FOR EACH ROW EXECUTE FUNCTION audit.log_row_deletion();
CREATE TRIGGER trg_audit_truncate AFTER TRUNCATE ON pg_temp.audit_probe
  FOR EACH STATEMENT EXECUTE FUNCTION audit.log_truncate();

INSERT INTO pg_temp.audit_probe VALUES (1,'one'), (2,'two'), (3,'three');
DELETE FROM pg_temp.audit_probe WHERE id = 2;

DO $$
DECLARE
  r audit.row_deletions;
BEGIN
  SELECT * INTO r FROM audit.row_deletions
   WHERE table_name = 'audit_probe' AND operation = 'DELETE'
   ORDER BY id DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'B: no audit row for the deleted probe row';
  END IF;
  IF r.old_row IS NULL THEN
    RAISE EXCEPTION 'B: the audit row for a DELETE carries no old_row image - it says a row was deleted and not which one';
  END IF;
  IF r.old_row ->> 'id' <> '2' OR r.old_row ->> 'note' <> 'two' THEN
    RAISE EXCEPTION 'B: old_row is %, expected id 2 / note two', r.old_row;
  END IF;
  IF r.txid <> txid_current() THEN
    RAISE EXCEPTION 'B: audit txid % is not this transaction %', r.txid, txid_current();
  END IF;
  IF r.session_user_name IS NULL OR r.occurred_at IS NULL THEN
    RAISE EXCEPTION 'B: audit row is missing session_user or occurred_at';
  END IF;
END $$;

TRUNCATE pg_temp.audit_probe;

DO $$
DECLARE
  n int;
BEGIN
  SELECT count(*) INTO n FROM audit.row_deletions
   WHERE table_name = 'audit_probe' AND operation = 'TRUNCATE';
  IF n <> 1 THEN
    RAISE EXCEPTION 'C: expected exactly 1 truncate audit row, found %', n;
  END IF;
  IF EXISTS (SELECT 1 FROM audit.row_deletions
              WHERE table_name = 'audit_probe' AND operation = 'TRUNCATE'
                AND old_row IS NOT NULL) THEN
    RAISE EXCEPTION 'C: truncate row carries an old_row image; it should not';
  END IF;
END $$;

-- D. application roles ------------------------------------------------------
DO $$
DECLARE
  rid bigint;
BEGIN
  SELECT id INTO rid FROM audit.row_deletions ORDER BY id LIMIT 1;

  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.must_fail(
    $q$INSERT INTO audit.row_deletions (table_schema, table_name, operation)
       VALUES ('public','orders','DELETE')$q$, 'D: authenticated insert');
  PERFORM pg_temp.must_fail(
    format($q$DELETE FROM audit.row_deletions WHERE id = %s$q$, rid), 'D: authenticated delete');
  PERFORM pg_temp.must_fail(
    format($q$UPDATE audit.row_deletions SET table_name = 'x' WHERE id = %s$q$, rid),
    'D: authenticated update');
  PERFORM pg_temp.must_fail(
    $q$SELECT count(*) FROM audit.row_deletions$q$, 'D: authenticated select');

  PERFORM set_config('role','anon',true);
  PERFORM pg_temp.must_fail(
    $q$INSERT INTO audit.row_deletions (table_schema, table_name, operation)
       VALUES ('public','orders','DELETE')$q$, 'D: anon insert');
  PERFORM pg_temp.must_fail(
    $q$SELECT count(*) FROM audit.row_deletions$q$, 'D: anon select');

  PERFORM set_config('role','none',true);
END $$;

-- E. a rolled-back delete leaves no audit row ------------------------------
DO $$
DECLARE
  before_n int;
  after_n  int;
BEGIN
  SELECT count(*) INTO before_n FROM audit.row_deletions;
  BEGIN
    INSERT INTO pg_temp.audit_probe VALUES (99,'rolled back');
    DELETE FROM pg_temp.audit_probe WHERE id = 99;
    RAISE EXCEPTION 'rollback marker';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'rollback marker' THEN RAISE; END IF;
  END;
  SELECT count(*) INTO after_n FROM audit.row_deletions;
  IF after_n <> before_n THEN
    RAISE EXCEPTION 'E: a rolled-back delete left % audit row(s)', after_n - before_n;
  END IF;
END $$;

-- F. the deployed trigger on a real table, where that table exists ----------
DO $$
DECLARE
  r audit.row_deletions;
BEGIN
  IF to_regclass('supabase_migrations.schema_migrations') IS NULL THEN
    RAISE NOTICE 'F: skipped - supabase_migrations.schema_migrations is not in this database';
    RETURN;
  END IF;

  INSERT INTO supabase_migrations.schema_migrations (version, name)
  VALUES ('943999', 'audit trigger test row');
  DELETE FROM supabase_migrations.schema_migrations WHERE version = '943999';

  SELECT * INTO r FROM audit.row_deletions
   WHERE table_name = 'schema_migrations' AND old_row ->> 'version' = '943999'
   ORDER BY id DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'F: no audit row for the deleted schema_migrations row';
  END IF;
  IF r.old_row IS NULL THEN
    RAISE EXCEPTION 'F: the deployed trigger wrote an audit row with no old_row image';
  END IF;
  IF r.table_schema <> 'supabase_migrations' OR r.operation <> 'DELETE' THEN
    RAISE EXCEPTION 'F: audit row is % / %, expected supabase_migrations / DELETE',
      r.table_schema, r.operation;
  END IF;
END $$;

-- G. retention --------------------------------------------------------------
-- The clock is moved by backdating rows rather than waiting 90 days.
DO $$
DECLARE
  win    int;
  old_id bigint;
  new_id bigint;
  purged int;
BEGIN
  SELECT audit.retention_days() INTO win;
  IF win IS NULL OR win <= 0 THEN
    RAISE EXCEPTION 'G: retention_days() is %', win;
  END IF;

  INSERT INTO audit.row_deletions (occurred_at, table_schema, table_name, operation, old_row)
  VALUES (clock_timestamp() - make_interval(days => win + 1), 'public', 'orders', 'DELETE',
          '{"id":"old"}'::jsonb)
  RETURNING id INTO old_id;

  INSERT INTO audit.row_deletions (occurred_at, table_schema, table_name, operation, old_row)
  VALUES (clock_timestamp() - make_interval(days => win - 1), 'public', 'orders', 'DELETE',
          '{"id":"fresh"}'::jsonb)
  RETURNING id INTO new_id;

  purged := audit.purge_row_deletions();
  IF purged < 1 THEN
    RAISE EXCEPTION 'G: purge removed % rows, expected at least the one outside the window', purged;
  END IF;
  IF EXISTS (SELECT 1 FROM audit.row_deletions WHERE id = old_id) THEN
    RAISE EXCEPTION 'G: a row % days old survived a %-day window', win + 1, win;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM audit.row_deletions WHERE id = new_id) THEN
    RAISE EXCEPTION 'G: a row % days old was purged by a %-day window', win - 1, win;
  END IF;

  purged := audit.purge_row_deletions();
  IF purged <> 0 THEN
    RAISE EXCEPTION 'G: a second purge removed % rows, expected 0', purged;
  END IF;
END $$;

-- G2. no application role may purge: an app role that can erase the trail defeats the table.
DO $$
BEGIN
  PERFORM set_config('role','authenticated',true);
  PERFORM pg_temp.must_fail('SELECT audit.purge_row_deletions()', 'G2: authenticated purge');
  PERFORM set_config('role','anon',true);
  PERFORM pg_temp.must_fail('SELECT audit.purge_row_deletions()', 'G2: anon purge');
  PERFORM set_config('role','none',true);
END $$;

ROLLBACK;
