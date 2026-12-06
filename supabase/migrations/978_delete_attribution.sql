-- 978_delete_attribution.sql
-- forward
--
-- WHAT THIS DOES
--   Answers "who deleted that money row". An append-only table, public.delete_attribution,
--   plus an AFTER DELETE row trigger on the money-path tables and on
--   supabase_migrations.schema_migrations. Each row records the table, the operation, the
--   deleted row as jsonb, clock_timestamp(), the transaction id, the session user, the
--   effective role, application_name and client_addr.
--
-- WHY A TRIGGER AND NOT pgaudit
--   pgaudit needs shared_preload_libraries, which is platform-managed on Supabase: not ours
--   to set, no plan guarantee, and it needs a support ticket to change. A trigger lives in
--   this repository, gets reviewed like everything else, and can be tested with pgTAP.
--   DELETE is rare on these tables, so a row trigger costs nothing on the hot paths.
--
-- FAIL-OPEN, AND THE LIMIT THAT FOLLOWS FROM IT (stated, because someone will ask)
--   The audit insert is wrapped so any failure inside it is swallowed: the delete, or the
--   migration apply, proceeds and a WARNING names the table and the error. Losing an
--   attribution row is bad; breaking every deploy after this migration, or blocking a
--   cancellation, is worse. THE LIMIT: attribution here is best-effort. A delete that
--   cannot be recorded still happens, and the record of it is a warning in the server log.
--
-- WHY THE REGISTRY IS IN SCOPE
--   A delete from supabase_migrations.schema_migrations is how a migration gets replayed or
--   silently skipped. It is not a money table, but it is the one table whose deletion
--   changes what the platform believes it has applied.
--
-- WHAT IS NOT IN SCOPE
--   * auth: owned by supabase_admin, and the apply role cannot create a trigger there. The
--     preflight proves the privilege rather than assuming it, and fails by name.
--   * views: a view holds no rows of its own.
--   * config and catalogue tables (commission_rates, cashier_plans, insurance_settings,
--     cashier_* settings) and event tables that already record their own history
--     (cashier_audit_log, direct_payment_events, order_edit_events).
--   * tables this repository deliberately removed. 435_pharmacy_purge.sql:641 drops
--     pharmacy_transfer_ledger, so it is EXPECTED to be absent and the preflight skips
--     it with a NOTICE. An absent table that is not on that list is a named error, so
--     "gone because we removed it" and "gone and nobody knows why" do not look alike.
--
-- THE RECORDED ACTOR, SAID PRECISELY
--   The writer is SECURITY DEFINER so a client delete is still recorded even though clients
--   have no INSERT on the audit table. Inside a definer function current_user is the function
--   owner, NOT the deleter, so current_user is recorded as db_user_owner and the two columns
--   that identify the actor are session_user (the login) and effective_role
--   (current_setting('role'), which is 'authenticated' or 'service_role' when PostgREST has
--   set the role). Reading only current_user here would name the wrong actor on every row.
--
-- STATUS: NEVER EXECUTED.
--   Written, not run. Treat every claim in this header as unverified text until CI is green.

-- ---------- Preflight: every table, and the registry privilege, proved by name ------
DO $$
DECLARE
  v_tables text[] := ARRAY[
    'orders','order_items','order_payments','order_direct_payments','order_deposit_terms',
    'order_delivery_quotes','payment_transactions','wallets','wallet_transactions',
    'wallet_funding_requests','platform_commissions','platform_settlements','settlement_requests',
    'merchant_ledger','merchant_cash_ledger','merchant_cash_balances',
    'merchant_commission_accounts','merchant_commission_ledger','merchant_commission_topups',
    'merchant_payout_requests','merchant_cash_payout_requests','driver_earnings',
    'driver_commission_accounts','driver_commission_ledger','driver_commission_topups',
    'driver_tips_ledger','refund_requests','topup_requests','pos_sale_payments','pos_debt_ledger',
    'merchant_insurance_ledger','driver_insurance_ledger','insurance_adjustments','pos_sales',
    'regional_collections','pharmacy_transfer_ledger','merchant_insurance_withdrawals',
    'driver_insurance_withdrawals'
  ];
  -- Tables this repository removed on purpose. Absent-and-expected is a NOTICE;
  -- absent-and-unexplained is an exception. 435_pharmacy_purge.sql:641 drops
  -- pharmacy_transfer_ledger, and a target rebuilt from the chain does not have it.
  v_purged text[] := ARRAY['pharmacy_transfer_ledger'];
  v_t text; v_missing text[] := '{}'; v_skipped text[] := '{}';
BEGIN
  FOREACH v_t IN ARRAY v_tables LOOP
    IF to_regclass('public.' || v_t) IS NULL THEN
      IF v_t = ANY (v_purged) THEN
        v_skipped := v_skipped || v_t;
      ELSE
        v_missing := v_missing || v_t;
      END IF;
    END IF;
  END LOOP;
  IF array_length(v_skipped, 1) > 0 THEN
    RAISE NOTICE '978: skipping % - removed from this repository on purpose (435_pharmacy_purge.sql), so there is nothing left to audit', array_to_string(v_skipped, ', ');
  END IF;
  IF array_length(v_missing, 1) > 0 THEN
    RAISE EXCEPTION '978_preflight_absent: % (absent and not on the deliberately-removed list)', array_to_string(v_missing, ', ');
  END IF;

  IF to_regclass('supabase_migrations.schema_migrations') IS NULL THEN
    RAISE EXCEPTION '978_preflight_absent: supabase_migrations.schema_migrations';
  END IF;
  IF NOT has_table_privilege('supabase_migrations.schema_migrations', 'TRIGGER') THEN
    RAISE EXCEPTION '978_preflight_privilege: the apply role cannot create a trigger on supabase_migrations.schema_migrations; the registry would be silently unaudited, so this aborts instead';
  END IF;
  IF to_regprocedure('public.is_admin()') IS NULL THEN
    RAISE EXCEPTION '978_preflight_absent: public.is_admin()';
  END IF;
END $$;

-- ---------- Part 1: the table ---------------------------------------------
CREATE TABLE IF NOT EXISTS public.delete_attribution (
  id                bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  table_name        text        NOT NULL,
  op                text        NOT NULL CHECK (op IN ('DELETE')),
  row_old           jsonb       NOT NULL,
  occurred_at       timestamptz NOT NULL DEFAULT clock_timestamp(),
  txid              bigint      NOT NULL,
  session_user_name name        NOT NULL,
  effective_role    text,
  db_user_owner     name        NOT NULL,
  application_name  text,
  client_addr       inet
);
COMMENT ON TABLE public.delete_attribution IS
  'Append-only record of every DELETE on the money-path tables and on supabase_migrations.schema_migrations. Written by trigger only; best-effort by design (see 978 header).';
COMMENT ON COLUMN public.delete_attribution.db_user_owner IS
  'current_user inside the SECURITY DEFINER writer, i.e. the function owner, not the deleter. The actor is session_user_name plus effective_role.';

CREATE INDEX IF NOT EXISTS delete_attribution_table_idx ON public.delete_attribution (table_name, id DESC);
CREATE INDEX IF NOT EXISTS delete_attribution_time_idx  ON public.delete_attribution (occurred_at DESC);

-- ---------- Part 2: append-only -------------------------------------------
CREATE OR REPLACE FUNCTION public._delete_attribution_append_only()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  RAISE EXCEPTION 'delete_attribution is append-only: % is refused', TG_OP
    USING ERRCODE = 'insufficient_privilege';
END;
$function$;
REVOKE ALL ON FUNCTION public._delete_attribution_append_only() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_delete_attribution_append_only ON public.delete_attribution;
CREATE TRIGGER trg_delete_attribution_append_only
  BEFORE UPDATE OR DELETE ON public.delete_attribution
  FOR EACH ROW EXECUTE FUNCTION public._delete_attribution_append_only();

DROP TRIGGER IF EXISTS trg_delete_attribution_no_truncate ON public.delete_attribution;
CREATE TRIGGER trg_delete_attribution_no_truncate
  BEFORE TRUNCATE ON public.delete_attribution
  FOR EACH STATEMENT EXECUTE FUNCTION public._delete_attribution_append_only();

-- ---------- Part 3: the writer --------------------------------------------
CREATE OR REPLACE FUNCTION public._delete_attribution_writer()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  BEGIN
    INSERT INTO public.delete_attribution (
      table_name, op, row_old, txid, session_user_name, effective_role,
      db_user_owner, application_name, client_addr
    ) VALUES (
      TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME,
      TG_OP,
      to_jsonb(OLD),
      txid_current(),
      session_user,
      current_setting('role', true),
      current_user,
      current_setting('application_name', true),
      inet_client_addr()
    );
  EXCEPTION WHEN OTHERS THEN
    -- 978: fail open. The statement being audited proceeds; the log says what was lost.
    RAISE WARNING 'delete_attribution: could not record % on %.% (%): the statement proceeded unaudited',
      TG_OP, TG_TABLE_SCHEMA, TG_TABLE_NAME, SQLERRM;
  END;
  RETURN NULL;
END;
$function$;
REVOKE ALL ON FUNCTION public._delete_attribution_writer() FROM PUBLIC, anon, authenticated;

-- ---------- Part 4: the money tables --------------------------------------
DO $$
DECLARE
  v_tables text[] := ARRAY[
    'orders','order_items','order_payments','order_direct_payments','order_deposit_terms',
    'order_delivery_quotes','payment_transactions','wallets','wallet_transactions',
    'wallet_funding_requests','platform_commissions','platform_settlements','settlement_requests',
    'merchant_ledger','merchant_cash_ledger','merchant_cash_balances',
    'merchant_commission_accounts','merchant_commission_ledger','merchant_commission_topups',
    'merchant_payout_requests','merchant_cash_payout_requests','driver_earnings',
    'driver_commission_accounts','driver_commission_ledger','driver_commission_topups',
    'driver_tips_ledger','refund_requests','topup_requests','pos_sale_payments','pos_debt_ledger',
    'merchant_insurance_ledger','driver_insurance_ledger','insurance_adjustments','pos_sales',
    'regional_collections','pharmacy_transfer_ledger','merchant_insurance_withdrawals',
    'driver_insurance_withdrawals'
  ];
  v_t text;
BEGIN
  FOREACH v_t IN ARRAY v_tables LOOP
    -- The preflight already refused any absence that was not deliberate, so a
    -- missing table here is the purged one and skipping it is the whole point.
    CONTINUE WHEN to_regclass('public.' || v_t) IS NULL;
    EXECUTE format('DROP TRIGGER IF EXISTS trg_delete_attribution ON public.%I', v_t);
    EXECUTE format('CREATE TRIGGER trg_delete_attribution AFTER DELETE ON public.%I FOR EACH ROW EXECUTE FUNCTION public._delete_attribution_writer()', v_t);
  END LOOP;
  RAISE NOTICE '978: delete attribution armed on % money table(s)', (
    SELECT count(*) FROM unnest(v_tables) t WHERE to_regclass('public.' || t) IS NOT NULL);
END $$;

-- ---------- Part 5: the registry ------------------------------------------
DROP TRIGGER IF EXISTS trg_delete_attribution ON supabase_migrations.schema_migrations;
CREATE TRIGGER trg_delete_attribution
  AFTER DELETE ON supabase_migrations.schema_migrations
  FOR EACH ROW EXECUTE FUNCTION public._delete_attribution_writer();

-- ---------- Part 6: nobody writes it by hand ------------------------------
ALTER TABLE public.delete_attribution ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.delete_attribution FROM PUBLIC, anon, authenticated;
REVOKE ALL ON SEQUENCE public.delete_attribution_id_seq FROM PUBLIC, anon, authenticated;

-- ---------- Part 7: the admin read surface --------------------------------
-- Reads only. There is no update or delete path, and the append-only triggers refuse both.
CREATE OR REPLACE FUNCTION public.admin_delete_attribution(
  p_table text DEFAULT NULL,
  p_limit integer DEFAULT 100
)
RETURNS TABLE (
  id bigint, table_name text, op text, row_old jsonb, occurred_at timestamptz,
  txid bigint, session_user_name name, effective_role text, application_name text, client_addr inet
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'not_admin: only an admin may read delete attribution'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  RETURN QUERY
    SELECT d.id, d.table_name, d.op, d.row_old, d.occurred_at, d.txid,
           d.session_user_name, d.effective_role, d.application_name, d.client_addr
      FROM public.delete_attribution d
     WHERE p_table IS NULL OR d.table_name = p_table
     ORDER BY d.id DESC
     LIMIT greatest(1, least(coalesce(p_limit, 100), 1000));
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_delete_attribution(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_attribution(text, integer) TO authenticated;

-- ---------- Postcheck (read-only, run by hand) ----------------------------
--   SELECT count(*) FROM public.delete_attribution;                                      -- 0 on a fresh apply
--   SELECT c.relname FROM pg_trigger t JOIN pg_class c ON c.oid = t.tgrelid
--    WHERE t.tgname = 'trg_delete_attribution' AND NOT t.tgisinternal
--    ORDER BY 1;                                                                         -- 39 rows: 38 money tables + the registry
