-- Rollback for 943: production delete audit.
--
-- Safe to run twice, and safe to run on a database where only some of the audited tables
-- exist. Every drop is guarded with to_regclass, so a missing table is skipped rather than
-- aborting the rollback halfway through.
--
-- ORDER MATTERS, and it is the opposite of the obvious one. Do not export the audit table
-- and then detach the triggers: a delete that lands between the export and the detach is
-- audited into a table that is about to disappear, so the export misses it and the row is
-- lost with the table. This file detaches, exports, then drops, all inside ONE transaction,
-- so:
--   - until COMMIT, other sessions still see the triggers and still write audit rows,
--     because the detach is not visible outside this transaction;
--   - at COMMIT the triggers and the table go together, so there is no instant in which a
--     delete is neither audited nor recorded anywhere.
--
-- Locks: the DROP TABLE at the end takes ACCESS EXCLUSIVE on audit.row_deletions for the
-- length of this transaction. A delete on an audited table during that window blocks on the
-- audit table lock (it is trying to insert) and resumes after COMMIT, by which time the
-- triggers are gone - so it proceeds unaudited, as any post-rollback delete does. Nothing
-- takes a lock on the audited tables themselves.
--
-- The audit rows are written to a CSV before the drop. Change the path below if
-- /tmp is not where you want them; the file is created by psql on the client side, so it
-- lands wherever the rollback is being run from, not on the database server.

BEGIN;

-- 1. detach. Guarded: a table that is not here is skipped.
DO $do$
DECLARE
  t text;
  skipped text[] := '{}';
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'public.orders',
    'public.rides',
    'public.payment_transactions',
    'public.wallet_funding_requests',
    'public.platform_commissions',
    'public.merchant_commission_ledger',
    'public.pos_sale_payments',
    'supabase_migrations.schema_migrations'
  ]
  LOOP
    IF to_regclass(t) IS NULL THEN
      skipped := skipped || t;
      CONTINUE;
    END IF;
    EXECUTE format('drop trigger if exists trg_audit_delete on %s', t);
    EXECUTE format('drop trigger if exists trg_audit_truncate on %s', t);
  END LOOP;

  IF array_length(skipped, 1) IS NOT NULL THEN
    RAISE NOTICE '943 rollback: % table(s) not present here, nothing to detach: %',
      array_length(skipped, 1), array_to_string(skipped, ', ');
  END IF;
END
$do$;

-- 2. export, while the rows still exist and no new ones can be added by this transaction.
-- Guarded so a second run - when the table is already gone - is a no-op rather than an
-- error, which is what makes this file safe to run twice.
SELECT to_regclass('audit.row_deletions') IS NOT NULL AS has_audit \gset
\if :has_audit
\copy (SELECT * FROM audit.row_deletions ORDER BY id) TO '/tmp/943_audit_row_deletions.csv' WITH CSV HEADER
\else
\echo '943 rollback: audit.row_deletions is not present, nothing to export'
\endif

-- 2b. unschedule the retention job before its function disappears, so pg_cron is not left
-- holding a job that errors every night.
DO $do$
DECLARE
  jid bigint;
BEGIN
  IF to_regclass('cron.job') IS NULL THEN
    RETURN;
  END IF;
  SELECT jobid INTO jid FROM cron.job WHERE jobname = 'audit-row-deletions-retention';
  IF jid IS NOT NULL THEN
    PERFORM cron.unschedule(jid);
    RAISE NOTICE '943 rollback: unscheduled the retention job';
  END IF;
END
$do$;

-- 3. drop. Idempotent: every object is dropped with IF EXISTS.
DROP POLICY IF EXISTS audit_read_service ON audit.row_deletions;
DROP TABLE IF EXISTS audit.row_deletions;
DROP TABLE IF EXISTS audit.trigger_coverage;
DROP FUNCTION IF EXISTS audit.purge_row_deletions();
DROP FUNCTION IF EXISTS audit.retention_days();
DROP FUNCTION IF EXISTS audit.log_row_deletion();
DROP FUNCTION IF EXISTS audit.log_truncate();
DROP SCHEMA IF EXISTS audit;

COMMIT;
