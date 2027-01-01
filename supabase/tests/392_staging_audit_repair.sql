-- STAGING ONLY — NOT A MIGRATION. Do not run on prod.
--
-- Earlier review revisions of migration 392 (applied to staging on
-- 2026-11-22/23 via the Management API, before the order-total audit rule)
-- wrote CASH_COLLECTED audit rows for order-linked rides with the ride
-- fare instead of the collected order total. This script corrects exactly
-- those rows: the 392 revision window only, never backfill rows, and only
-- where the recorded amount disagrees with the linked order's total.
-- Prod was verified to hold zero CASH_COLLECTED rows on 2026-11-23, so
-- there is nothing to repair there and this must never be run against it.
begin;

-- This script repairs STAGING and nothing else, and until now nothing in it said so except a
-- comment. A comment does not stop a glob, a careless `psql -f`, or a runner that sweeps the
-- directory; the only thing that ever stopped this file was that nobody had pointed it at the
-- wrong database yet.
--
-- A SQL script cannot read the connection URL, so it cannot prove its own target. What it can
-- do is refuse unless the caller names the target and refuse outright on production - the same
-- class of guard the harness scripts apply to their URL, weaker only in that the caller
-- supplies the value. Refusing is the default: with nothing set, this file does nothing.
--
--   PGOPTIONS="-c app.target_project_ref=adcgqoccrgauqdoplsgg" \
--     psql "$STAGING_URL" -f supabase/tests/392_staging_audit_repair.sql
--
-- The refusal raises inside the open transaction, so the repair cannot commit behind it: an
-- aborted transaction turns the commit below into a rollback.
do $$
declare
  v_ref text := nullif(current_setting('app.target_project_ref', true), '');
begin
  if v_ref is null then
    raise exception 'refusing: app.target_project_ref is not set. This repairs staging only; set it to the staging project ref (adcgqoccrgauqdoplsgg) to run.';
  end if;
  if v_ref = 'bttnlkmwhorjamzemwda' then
    raise exception 'refusing: % is the PRODUCTION project ref. This script repairs staging only.', v_ref;
  end if;
  if v_ref <> 'adcgqoccrgauqdoplsgg' then
    raise exception 'refusing: % is not the staging project ref (adcgqoccrgauqdoplsgg).', v_ref;
  end if;
end $$;

update public.audit_log a
   set after = jsonb_set(a.after, '{amount}', to_jsonb(o.total_amount))
  from public.rides r
  join public.orders o on o.id = r.order_id
 where a.action = 'CASH_COLLECTED'
   and a.resource = 'ride'
   and a.resource_id = r.id::text
   and a.reason is distinct from 'backfill_392'
   -- The window is the whole of the two days the header names. The first cut of this file
   -- started at 20:00 on the 22nd and nothing in the tree records where that hour came from -
   -- not the header, not a commit message, not the ledger - so it was a constant with no source
   -- standing in for the window the file claims to repair. A repair that leaves rows behind
   -- reports success exactly like one that does not: UPDATE n looks the same either way. Widened
   -- to the start of the 22nd; the rest of the WHERE still confines it to rows whose recorded
   -- amount disagrees with the linked order's total and which are not backfill rows, so the only
   -- rows this adds are ones the repair was written for.
   and a.created_at >= '2026-11-22 00:00+00'
   and a.created_at <  '2026-11-24 00:00+00'
   -- The target check again, on the statement itself: the guard above refuses, and the raise
   -- aborts the transaction, so today the two cannot come apart. But that relies on every
   -- statement staying in one transaction - a client that rolls back on error and then runs the
   -- rest in autocommit would execute this update with no guard above it at all. One predicate
   -- removes the assumption instead of documenting it.
   and current_setting('app.target_project_ref', true) = 'adcgqoccrgauqdoplsgg'
   -- A row with no after at all is not repairable by this script and is deliberately left alone.
   -- jsonb_set returns NULL when its target is NULL, so without this line such a row matches the
   -- predicate, is counted in UPDATE n, and its after stays NULL - the count inflates and nothing
   -- moves. Measured: jsonb_set(null, ...) is null, and an UPDATE over one NULL-after row and one
   -- stale row reports 2 while only one row changed. Coalescing to '{}' would be worse than the
   -- inflation: it invents a shape for a row nobody has evidence about.
   and a.after is not null
   and (a.after->>'amount')::numeric is distinct from o.total_amount;

commit;
