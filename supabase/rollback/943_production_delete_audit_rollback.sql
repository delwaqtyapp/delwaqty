-- Rollback for 943: production delete audit.
--
-- HOW THIS FILE IS RUN. scripts/run_rollback.sh applies it with psql in one
-- transaction and ON_ERROR_STOP set, so there is no BEGIN and no COMMIT in it and
-- no psql meta-command either: tool/check_rollback_file.py refuses both, because a
-- COMMIT here would end the runner's transaction early and a meta-command ends at
-- the end of its line rather than at a semicolon. Everything below is plain SQL,
-- and the detach, the unschedule and the drops commit together or not at all.
--
-- ACTION REQUIRED BEFORE YOU RUN THIS FILE. It drops the audit rows with the table
-- they live in. Export them first, in your own psql session, choosing where the
-- file goes:
--
--   \copy (SELECT * FROM audit.row_deletions ORDER BY id) TO '~/943_audit_row_deletions.csv' WITH CSV HEADER
--
-- Run it immediately before the rollback, not hours before. Until the detach below
-- commits, every delete on an audited table still writes an audit row, and any row
-- written after the export is dropped with the table. The export is the best copy
-- available; it is not a promise that nothing happened in between.
--
-- That CSV is personal data: user ids and full row images of deleted rows. Keep it
-- where that data belongs, which is not a home directory, not a shared /tmp, and
-- not a machine that leaves the building. It is the same data the table held.
--
-- Safe to run twice, and safe to run on a database where only some of the audited
-- tables exist. Every drop is guarded with to_regclass, so a missing table is
-- skipped rather than aborting the rollback halfway through.
--
-- ORDER MATTERS, and it is the opposite of the obvious one. Do not export the audit
-- table and then detach the triggers: a delete that lands between the export and the
-- detach is audited into a table that is about to disappear, so the export misses it
-- and the row is lost with the table. This file detaches, unschedules and drops,
-- all inside the runner's one transaction, so:
--   - until COMMIT, other sessions still see the triggers and still write audit rows,
--     because the detach is not visible outside this transaction;
--   - at COMMIT the triggers and the table go together, so there is no instant in
--     which a delete is neither audited nor recorded anywhere.
--
-- Locks: the DROP TABLE at the end takes ACCESS EXCLUSIVE on audit.row_deletions for
-- the length of this transaction. A delete on an audited table during that window
-- blocks on the audit table lock (it is trying to insert) and resumes after COMMIT,
-- by which time the triggers are gone - so it proceeds unaudited, as any post-rollback
-- delete does. Nothing takes a lock on the audited tables themselves.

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

-- 2. unschedule the retention job before its function disappears, so pg_cron is not
-- left holding a job that errors every night.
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
