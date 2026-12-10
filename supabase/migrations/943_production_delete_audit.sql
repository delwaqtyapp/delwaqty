-- 943: record every row deleted from the tables that matter, in a table we own.
--
-- Why this exists. On 2026-12-06 the migration registry on production went from 565
-- rows to 554 and production's statement log could not say who did it: `log_statement`
-- is `ddl`, so DDL is logged and DML is not logged at all. The delete was attributable
-- only because the person who ran it had written it in the run book beforehand. Any
-- delete by anyone else, on any table including orders, rides and payment_transactions,
-- is invisible today and stays invisible.
--
-- THE LIMITATION, stated at the definition rather than discovered later by someone
-- trusting it: this records a connection, not always a person. Every write reaches
-- Postgres through the pooler, so `session_user` is the pooler's user and `client_addr`
-- is the pooler's address, not the end user's. What it gives you is the row that was
-- deleted, the table, the transaction id, the wall clock and the role the connection
-- authenticated as - enough to say what happened and when, and enough to line up with
-- application logs to say who. It is not a substitute for pgaudit, which sits above the
-- pooler's session and sees changes made outside the application too.
--
-- Why a table and not the platform's logs: log retention is a platform setting we do
-- not control, and the question "who deleted this" is asked weeks after the fact. A
-- table we own answers it for as long as we keep the rows.
--
-- The schema is new rather than reusing delwaqty_private_backup: that schema holds
-- point-in-time snapshots and is named for them. Someone looking for who deleted a row
-- should not have to know that.
--
-- Partial schemas: a table in the list that does not exist in this database is skipped,
-- recorded in audit.trigger_coverage with its reason, and raised as a WARNING. CI and the
-- migration harness run against partial schemas and must not fail here. The postcheck
-- cannot tell a test database from production, so on production the expected skip list is
-- EMPTY and any `instrumented = false` row is a finding to report, not noise to ignore.
--
-- RETENTION. The window is 90 days, set once in audit.retention_days() below, and a
-- nightly pg_cron job deletes anything older. Three things about that, in plain words:
--   * the retention delete is itself UNAUDITED, deliberately. The audit table is not in its
--     own trigger list and must not be: a self-auditing table recurses, and the recursion
--     has no bottom.
--   * the window is the control on personal data. These rows are full copies of deleted
--     orders and payment rows - names, phones, addresses, amounts - so the table is readable
--     by service_role only and the 90 days is what bounds the exposure.
--   * "who deleted this" expires with the window. After 90 days the answer is gone, and
--     that is the trade: a bounded copy of the data in exchange for being able to answer at
--     all.
-- If a purge fails, the only record is pg_cron's own job log - `cron.job_run_details` -
-- because the purge cannot write its own failure into the table it is purging. Look there
-- first when the row count looks older than it should.
--
-- What this does not cover: UPDATE and INSERT. This is deliberately narrow - deletes
-- were the gap, and an update trail on orders would be a different design with a
-- different cost. Say so here so nobody assumes the audit is complete.

create schema if not exists audit;
alter schema audit owner to postgres;
revoke all on schema audit from public;

-- THE RETENTION WINDOW. One number, one place: change it here and the nightly purge
-- follows. Nothing else in the repository hard-codes it.
create or replace function audit.retention_days() returns integer
language sql immutable as $fn$ select 90 $fn$;

comment on function audit.retention_days() is
  'How many days a deleted-row image is kept. The answer to "who deleted this" expires with
   this window. The nightly pg_cron job reads it; nothing else hard-codes the number.';

create table if not exists audit.row_deletions (
  id                bigint generated always as identity primary key,
  occurred_at       timestamptz not null default clock_timestamp(),
  txid              bigint      not null default txid_current(),
  table_schema      text        not null,
  table_name        text        not null,
  operation         text        not null check (operation in ('DELETE','TRUNCATE')),
  session_user_name text        not null default session_user,
  client_addr       inet,
  old_row           jsonb
);

-- There is deliberately no current_user column. The trigger runs SECURITY DEFINER, so
-- current_user inside it is the function's owner (postgres), not the role that deleted the
-- row - a column that looks like attribution and is not. session_user is the role the
-- connection authenticated as, and it is the one that carries any attribution at all.
comment on table audit.row_deletions is
  'One row per deleted row (and one per truncate) on the audited tables. Written only by
   the audit triggers; no application role can insert, update or delete here. session_user
   and client_addr are the pooler''s, not the end user''s - see migration 943.';

create index if not exists row_deletions_table_time_idx
  on audit.row_deletions (table_name, occurred_at desc);
create index if not exists row_deletions_time_idx
  on audit.row_deletions (occurred_at desc);
create index if not exists row_deletions_txid_idx
  on audit.row_deletions (txid);

-- Row deletes. SECURITY DEFINER so the deleting role never needs INSERT on the audit
-- table - the trigger writes as the owner.
create or replace function audit.log_row_deletion() returns trigger
language plpgsql
security definer
set search_path = pg_catalog, audit
as $fn$
begin
  insert into audit.row_deletions
    (table_schema, table_name, operation, client_addr, old_row)
  values
    (tg_table_schema, tg_table_name, 'DELETE', inet_client_addr(), to_jsonb(OLD));
  return null;
end
$fn$;

-- TRUNCATE. A row trigger does not fire on truncate at all, which is why this is a
-- separate statement-level function and not a branch inside the one above.
create or replace function audit.log_truncate() returns trigger
language plpgsql
security definer
set search_path = pg_catalog, audit
as $fn$
begin
  insert into audit.row_deletions
    (table_schema, table_name, operation, client_addr, old_row)
  values
    (tg_table_schema, tg_table_name, 'TRUNCATE', inet_client_addr(), null);
  return null;
end
$fn$;

revoke all on function audit.log_row_deletion() from public;
revoke all on function audit.log_truncate()     from public;

-- Retention purge. SECURITY DEFINER with a pinned search_path, and EXECUTE revoked below:
-- an application role that could call this could erase the audit trail, which is the one
-- thing this table exists to prevent. Safe to run twice - the second run deletes nothing and
-- returns 0 - and safe on an empty window.
create or replace function audit.purge_row_deletions() returns integer
language plpgsql
security definer
set search_path = pg_catalog, audit
as $fn$
declare
  n integer;
begin
  delete from audit.row_deletions
   where occurred_at < clock_timestamp() - make_interval(days => audit.retention_days());
  get diagnostics n = row_count;
  return n;
end
$fn$;

revoke all on function audit.purge_row_deletions() from public;
revoke all on function audit.purge_row_deletions() from anon, authenticated;

-- Locked down: no application role can write here, and only service_role can read.
alter table audit.row_deletions enable row level security;
revoke all on audit.row_deletions from public;
revoke all on audit.row_deletions from anon, authenticated;
grant usage on schema audit to service_role;
grant select on audit.row_deletions to service_role;

drop policy if exists audit_read_service on audit.row_deletions;
create policy audit_read_service on audit.row_deletions
  for select to service_role using (true);

-- The eight tables. supabase_migrations.schema_migrations is in the list because
-- today is the proof it is needed there: its delete was the one that could not be
-- attributed.
--
-- A table that does not exist is SKIPPED, not fatal. CI and the migration test harness
-- run against a partial schema - stubs, or a plain Postgres with only the tables a test
-- needs - and a migration that dies on "relation does not exist" there is a migration
-- that only works on the one server it was written against. Every skip is written into
-- audit.trigger_coverage with its reason and raised as a WARNING, so it is visible
-- rather than silent.
--
-- THE POSTCHECK CANNOT TELL A TEST DATABASE FROM PRODUCTION. On production the expected
-- skip list is EMPTY: all eight tables exist there, so all sixteen triggers must exist.
-- A non-empty skip list on production is a finding, not a tolerated difference - read
-- audit.trigger_coverage after any apply, and treat `instrumented = false` as a defect
-- report rather than as noise.
-- audit.trigger_coverage is a SNAPSHOT taken when this migration ran, not a live statement
-- of truth. If a table is later dropped and recreated it comes back without triggers, while
-- its coverage row still says instrumented = true. Nothing here updates it. To check the
-- live state, count the triggers:
--
--   select c.relname, count(*) filter (where tg.tgname like 'trg_audit_%') as triggers
--     from pg_class c join pg_namespace ns on ns.oid = c.relnamespace
--     left join pg_trigger tg on tg.tgrelid = c.oid and not tg.tgisinternal
--    where ns.nspname || '.' || c.relname in (select table_name from audit.trigger_coverage)
--    group by 1;
--
-- A table recreated after this migration is a table that is not audited, and it will not
-- announce itself.
create table if not exists audit.trigger_coverage (
  table_name   text primary key,
  instrumented boolean not null,
  reason       text,
  recorded_at  timestamptz not null default clock_timestamp()
);

revoke all on audit.trigger_coverage from public;
revoke all on audit.trigger_coverage from anon, authenticated;
grant select on audit.trigger_coverage to service_role;

do $do$
declare
  t        text;
  missing  text[] := '{}';
  skipped  text[] := '{}';
begin
  foreach t in array array[
    'public.orders',
    'public.rides',
    'public.payment_transactions',
    'public.wallet_funding_requests',
    'public.platform_commissions',
    'public.merchant_commission_ledger',
    'public.pos_sale_payments',
    'supabase_migrations.schema_migrations'
  ]
  loop
    if to_regclass(t) is null then
      skipped := skipped || t;
      insert into audit.trigger_coverage (table_name, instrumented, reason)
      values (t, false, 'relation does not exist in this database')
      on conflict (table_name) do update
        set instrumented = false, reason = excluded.reason, recorded_at = clock_timestamp();
      continue;
    end if;

    execute format('drop trigger if exists trg_audit_delete on %s', t);
    execute format(
      'create trigger trg_audit_delete after delete on %s
         for each row execute function audit.log_row_deletion()', t);
    execute format('drop trigger if exists trg_audit_truncate on %s', t);
    execute format(
      'create trigger trg_audit_truncate after truncate on %s
         for each statement execute function audit.log_truncate()', t);

    insert into audit.trigger_coverage (table_name, instrumented, reason)
    values (t, true, null)
    on conflict (table_name) do update
      set instrumented = true, reason = null, recorded_at = clock_timestamp();
  end loop;

  if array_length(skipped, 1) is not null then
    raise warning '943: SKIPPED % table(s) that do not exist here: %. On production this is a finding, not a tolerance.',
      array_length(skipped, 1), array_to_string(skipped, ', ');
  else
    raise notice '943: instrumented all 8 tables, no skips.';
  end if;
end
$do$;

-- Postcheck, counted against what exists rather than against the literal 8. Every table
-- present in this database must carry both triggers; anything else raises.
do $do$
declare
  t       text;
  bad     text[] := '{}';
  present int := 0;
  n       int;
begin
  foreach t in array array[
    'public.orders',
    'public.rides',
    'public.payment_transactions',
    'public.wallet_funding_requests',
    'public.platform_commissions',
    'public.merchant_commission_ledger',
    'public.pos_sale_payments',
    'supabase_migrations.schema_migrations'
  ]
  loop
    if to_regclass(t) is null then
      continue;
    end if;
    present := present + 1;
    select count(*) into n
      from pg_trigger tg
      join pg_class c on c.oid = tg.tgrelid
      join pg_namespace ns on ns.oid = c.relnamespace
     where not tg.tgisinternal
       and tg.tgname in ('trg_audit_delete','trg_audit_truncate')
       and (ns.nspname || '.' || c.relname) = t;
    if n <> 2 then
      bad := bad || format('%s has %s trigger(s)', t, n);
    end if;
  end loop;

  if array_length(bad, 1) is not null then
    raise exception '943: % of % existing table(s) are not fully instrumented: %',
      array_length(bad, 1), present, array_to_string(bad, ' | ');
  end if;

  raise notice '943: postcheck ok - % of 8 table(s) exist here and all carry both triggers.',
    present;
end
$do$;

-- Nightly purge, 03:17, guarded because pg_cron is not installed everywhere this migration
-- runs. Re-running the migration reschedules rather than stacking a second job.
do $do$
declare
  jid bigint;
begin
  if to_regclass('cron.job') is null then
    raise warning '943: pg_cron is not installed here. audit.purge_row_deletions() exists but is NOT scheduled, so the % -day window is not enforced on this database.',
      audit.retention_days();
    return;
  end if;

  select jobid into jid from cron.job where jobname = 'audit-row-deletions-retention';
  if jid is not null then
    perform cron.unschedule(jid);
  end if;

  perform cron.schedule(
    'audit-row-deletions-retention',
    '17 3 * * *',
    'select audit.purge_row_deletions()');

  raise notice '943: retention purge scheduled nightly at 03:17, window % days',
    audit.retention_days();
end
$do$;
