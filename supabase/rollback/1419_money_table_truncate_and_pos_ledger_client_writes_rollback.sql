-- Rollback for 1419. No BEGIN/COMMIT: the applier wraps this.
--
-- WHAT THIS UNDOES, in the order the forward migration did it:
--   1. the four BEFORE UPDATE OR DELETE guards on the POS money tables, and the function behind them;
--   2. every TRUNCATE grant the sweep took, restored from the log table rather than from a list, so a
--      table that never held the grant does not gain one on the way back;
--   3. the log table itself, last, because steps 1 and 2 read it.
--
-- The default-ACL call needs no undo: assert_table_default_clean raises or returns, it changes nothing.

DO $undo_guards$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['pos_debt_ledger', 'pos_price_history', 'pos_insurance_sales', 'pos_insurance_companies']
  LOOP
    IF EXISTS (SELECT 1 FROM pg_catalog.pg_class c
                 JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
                WHERE n.nspname = 'public' AND c.relname = t AND c.relkind IN ('r','p')) THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON public.%I', 'zz_1419_client_write_guard', t);
    END IF;
  END LOOP;
END
$undo_guards$;

DROP FUNCTION IF EXISTS public.pos_money_row_client_guard();

DO $undo_grants$
DECLARE
  r record;
BEGIN
  IF to_regclass('public.acl_truncate_revocations') IS NULL THEN
    RAISE NOTICE '1419 rollback: no acl_truncate_revocations table, so there is no record of what was taken; nothing to restore';
    RETURN;
  END IF;
  FOR r IN SELECT schema_name, table_name, grantee FROM public.acl_truncate_revocations ORDER BY schema_name, table_name, grantee
  LOOP
    IF EXISTS (SELECT 1 FROM pg_catalog.pg_class c
                 JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
                WHERE n.nspname = r.schema_name AND c.relname = r.table_name) THEN
      EXECUTE format('GRANT TRUNCATE ON TABLE %I.%I TO %I', r.schema_name, r.table_name, r.grantee);
    END IF;
  END LOOP;
END
$undo_grants$;

DROP TABLE IF EXISTS public.acl_truncate_revocations;
