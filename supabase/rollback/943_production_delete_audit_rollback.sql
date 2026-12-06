-- Rollback for 943: production delete audit.
--
-- Drops the triggers first so nothing writes into a table that is about to disappear,
-- then the functions, then the table, then the schema.
--
-- The audit rows are lost when the table is dropped. If the rows are wanted, copy
-- audit.row_deletions out before running this - a rollback is not a migration and this
-- file will not preserve them.

do $do$
declare
  t text;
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
    execute format('drop trigger if exists trg_audit_delete on %s', t);
    execute format('drop trigger if exists trg_audit_truncate on %s', t);
  end loop;
end
$do$;

drop policy if exists audit_read_service on audit.row_deletions;
drop table if exists audit.row_deletions;
drop table if exists audit.trigger_coverage;
drop function if exists audit.log_row_deletion();
drop function if exists audit.log_truncate();
drop schema if exists audit;
