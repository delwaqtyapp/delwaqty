-- Rollback for 984: the returns feature is removed and each database gets back the shape it had
-- before 984, decided by its own registry rather than by assuming production's.
--
-- 984 installs 856's content on databases where 856 never ran. This rollback pins the body 984
-- installs (md5 103f581a16fb5ae132d9fa9e38b5abda, length 6462) and restores the body that
-- database had before it: 837's six-argument close (md5 b5a02ce2d41829d4254e5bb5ffc9d3ac, length
-- 5315) where 837 ran, 631's five-argument close (md5 cdf650311f7667ab2ec97fbe99ee38cf, length
-- 4504) where it did not. The first is the same pin 856's own rollback carries, because it is the
-- same body.
--
-- Returns are money history. This REFUSES, deliberately, while pos_returns holds any row:
-- dropping the ledger would make every shift's expected cash that included returns wrong, and
-- the cash already handed back would have no record. Reverse or export those rows by hand
-- first, then roll back.
--
-- On production this is a real reversal: 984 created those objects there, so this removes what
-- 984 added. On a database where 856 ran, it removes 856's objects, exactly as 856's own
-- rollback would.
--
-- No top-level BEGIN/COMMIT.
-- Rollback for 984: returns are removed and cashier_daily_close goes back to the 837 body.
--
-- A rollback pins the body the migration installs: the guard holds the 856 close body
-- (md5 103f581a16fb5ae132d9fa9e38b5abda, length 6462) and restores the 837 body (md5 b5a02ce2d41829d4254e5bb5ffc9d3ac, length 5315).
--
-- Returns are money history. This REFUSES, deliberately, while pos_returns holds any row: dropping
-- the ledger would make every shift's expected cash that included returns wrong, and
-- the cash already handed back would have no record. Reverse or export those rows by
-- hand first, then roll back. After it, the till has no return path and the shift
-- close ignores returns (the pre-856 behaviour, restored deliberately).
-- No top-level BEGIN/COMMIT.

DO $guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
  ASSERT v_src IS NOT NULL AND md5(v_src) = '103f581a16fb5ae132d9fa9e38b5abda' AND length(v_src) = 6462,
    '984 rollback: cashier_daily_close is not the 856 body';
  ASSERT to_regclass('public.pos_returns') IS NOT NULL, '984 rollback: pos_returns is missing';
  ASSERT (SELECT count(*) FROM public.pos_returns) = 0,
    '984 rollback: pos_returns holds rows; they are cash history and must be handled by hand first';
  ASSERT NOT EXISTS (SELECT 1 FROM public.pos_stock_moves WHERE kind = 'return_undo'),
    '984 rollback: return_undo stock moves exist';
END
$guard$;

-- Put back what production had - but only where production is the database this is running on.
-- 984's forward drop is a no-op on a database where 837 ran, so on staging the five-argument
-- close never existed before 984 and must not exist after a rollback either: re-creating it
-- there would put a returns-blind close back within reach of the five-key path, which is the
-- bug 984 exists to remove, reintroduced on the rehearsal database. So ask the database which
-- shape it had, and the registry is what says which.
--
-- Read from both environments on 2026-12-06: production's and staging's registries both stop at
-- 877 and neither carries an 837 row, so both take the 837-absent branch - the same shape, reached
-- by asking rather than by assuming. The other branch is not dead code: a database built fresh
-- from the chain records every migration it applies, 837 included, so a CI build or a new
-- environment takes it.
--
-- Where 837 is absent this restores 631's five-argument body byte for byte, with 631's own
-- grant pair: prosrc md5 cdf650311f7667ab2ec97fbe99ee38cf, length 4504 - the same pre-image 837
-- pins and the same value measured on production. The body below is 631_cashier_sync_per_op_flags
-- .sql's text, copied rather than retyped.
--
-- The CREATE sits inside EXECUTE so that the condition decides whether it runs at all. Its text
-- is unchanged by that, and the post-guard below proves it: the body it installs still hashes to
-- the pin.
DO $restore5$
BEGIN
  IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '837') THEN
    RAISE NOTICE '984 rollback: 837 ran in this database, so the five-argument close never existed here and is not re-created - this database ends the rollback with one close';
    RETURN;
  END IF;
  EXECUTE $ddl$
CREATE OR REPLACE FUNCTION public.cashier_daily_close(p_merchant_id uuid, p_shift_id uuid, p_closing_cash numeric,
  p_device_id uuid DEFAULT NULL, p_device_secret text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_shift record;
  v_cash numeric; v_sales numeric; v_count integer;
  v_q integer; v_q_list jsonb;   -- 631: quarantined ops in this shift
  a public.cashier_actor_t;   -- 631
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 631: the owner path is untouched (419's hard license raise included).
  -- A staff actor closes the shift with can_close_shift, a live staff row,
  -- an entitled shop and a verified device; cashier_license_check refuses
  -- non-owners by design, so the entitlement rides on the actor instead.
  -- Quarantined (perm_violation) sales are ordinary completed sales here,
  -- so they count in the reconciliation and never block the close.
  IF public._is_merchant_owner_only(p_merchant_id) THEN
    -- 419: daily close is fully gated (not a recovery op).
    PERFORM public.cashier_license_gate(p_merchant_id);
  ELSE
    a := public._cashier_actor(p_merchant_id, 'can_close_shift', p_device_id, p_device_secret,
                               p_device_id IS NOT NULL);
    IF a.device_id IS NULL THEN
      RAISE EXCEPTION 'DEVICE_REQUIRED';
    END IF;
  END IF;
  SELECT * INTO v_shift FROM public.pos_shifts
   WHERE id = p_shift_id AND merchant_id = p_merchant_id AND closed_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'reason', 'SHIFT_NOT_OPEN'); END IF;
  SELECT COALESCE(sum(s.total_amount), 0), count(*) INTO v_sales, v_count
    FROM public.pos_sales s WHERE s.shift_id = p_shift_id AND s.status = 'completed';
  SELECT COALESCE(sum(p.amount), 0) INTO v_cash
    FROM public.pos_sale_payments p JOIN public.pos_sales s ON s.id = p.sale_id
   WHERE s.shift_id = p_shift_id AND s.status = 'completed' AND p.method = 'cash';
  -- Sales synced from the web POS have no pos_sale_payments rows; count their
  -- cash through the single payment_method column.
  v_cash := v_cash + COALESCE((SELECT sum(s.total_amount) FROM public.pos_sales s
    WHERE s.shift_id = p_shift_id AND s.status = 'completed' AND s.payment_method = 'cash'
      AND NOT EXISTS (SELECT 1 FROM public.pos_sale_payments p WHERE p.sale_id = s.id)), 0);
  -- 631: the quarantined line. A shift that accepted work the actor was not
  -- permitted to do must say so on the close, not only in the audit log.
  -- #1339: every quarantined op type that belongs to this shift counts, and the
  -- count is the TRUE total - the 20-row detail list is only a sample.
  WITH q AS (
    SELECT 'shift_open'::text AS kind, p_shift_id::text AS id, s.opened_at AS at, s.perm_violation AS flags
      FROM public.pos_shifts s
     WHERE s.id = p_shift_id AND s.perm_violation IS NOT NULL
    UNION ALL
    SELECT 'sale', s.id::text, s.created_at, s.perm_violation
      FROM public.pos_sales s
     WHERE s.shift_id = p_shift_id AND s.perm_violation IS NOT NULL
    UNION ALL
    SELECT 'debt_payment', d.id::text, d.created_at, d.perm_violation
      FROM public.pos_debt_ledger d
     WHERE d.merchant_id = p_merchant_id AND d.perm_violation IS NOT NULL
       AND d.created_at >= v_shift.opened_at
    UNION ALL
    SELECT 'insurance_sale', i.id::text, i.created_at, i.perm_violation
      FROM public.pos_insurance_sales i
     WHERE i.merchant_id = p_merchant_id AND i.perm_violation IS NOT NULL
       AND i.created_at >= v_shift.opened_at
    UNION ALL
    SELECT 'customer', l.entity_id, l.created_at, l.details->'perm_violation'
      FROM public.cashier_audit_log l
     WHERE l.merchant_id = p_merchant_id AND l.action = 'sync.customer_quarantined'
       AND l.created_at >= v_shift.opened_at
  )
  SELECT (SELECT count(*) FROM q),
         COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.at DESC)
                     FROM (SELECT * FROM q ORDER BY at DESC LIMIT 20) x), '[]'::jsonb)
    INTO v_q, v_q_list;
  UPDATE public.pos_shifts
     SET closed_at = now(), closing_cash = p_closing_cash,
         expected_cash = v_shift.opening_float + v_cash,
         totals = jsonb_build_object('sales_total', v_sales, 'sale_count', v_count,
                                     'cash_in', v_cash, 'opening_float', v_shift.opening_float,
                                     'quarantined_count', v_q, 'quarantined', v_q_list)
   WHERE id = p_shift_id;
  RETURN jsonb_build_object('ok', true, 'expected_cash', v_shift.opening_float + v_cash,
                            'sales_total', v_sales, 'sale_count', v_count,
                            'quarantined_count', v_q, 'quarantined', v_q_list);
END;
$function$;
REVOKE ALL ON FUNCTION public.cashier_daily_close(uuid, uuid, numeric, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_daily_close(uuid, uuid, numeric, uuid, text) TO authenticated;
$ddl$;
END
$restore5$;


-- The six-argument close is 837's, and only a database where 837 ran ever had it. Where 837 is
-- absent - production - 984 created it and there was nothing there before, so the rollback must
-- drop it rather than restore a body that never existed on that database. Otherwise the rollback
-- ends with two closes again: 631's restored five-argument one and 837's six-argument one that
-- database never had. Where 837 ran, the six-argument close was there before 984 and goes back to
-- 837's body.
DO $restore6$
BEGIN
  IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '837') THEN
    EXECUTE $ddl$
CREATE OR REPLACE FUNCTION public.cashier_daily_close(p_merchant_id uuid, p_shift_id uuid, p_closing_cash numeric, p_device_id uuid DEFAULT NULL::uuid, p_device_secret text DEFAULT NULL::text, p_opening_float numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_shift record;
  v_cash numeric; v_sales numeric; v_count integer;
  v_q integer; v_q_list jsonb;   -- 631: quarantined ops in this shift
  a public.cashier_actor_t;   -- 631
  v_float_was numeric;   -- 837: the opening float the server held before this close corrected it
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- 631: the owner path is untouched (419's hard license raise included).
  -- A staff actor closes the shift with can_close_shift, a live staff row,
  -- an entitled shop and a verified device; cashier_license_check refuses
  -- non-owners by design, so the entitlement rides on the actor instead.
  -- Quarantined (perm_violation) sales are ordinary completed sales here,
  -- so they count in the reconciliation and never block the close.
  IF public._is_merchant_owner_only(p_merchant_id) THEN
    -- 419: daily close is fully gated (not a recovery op).
    PERFORM public.cashier_license_gate(p_merchant_id);
  ELSE
    a := public._cashier_actor(p_merchant_id, 'can_close_shift', p_device_id, p_device_secret,
                               p_device_id IS NOT NULL);
    IF a.device_id IS NULL THEN
      RAISE EXCEPTION 'DEVICE_REQUIRED';
    END IF;
  END IF;
  SELECT * INTO v_shift FROM public.pos_shifts
   WHERE id = p_shift_id AND merchant_id = p_merchant_id AND closed_at IS NULL FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'reason', 'SHIFT_NOT_OPEN'); END IF;
  -- 837: the till sends the drawer's starting cash as it holds it. A correction
  -- made after the opening had already synced reaches the server only here, so
  -- expected cash is computed on the figure the cashier actually worked with.
  -- Negative or absent figures change nothing.
  IF p_opening_float IS NOT NULL AND p_opening_float >= 0
     AND round(p_opening_float, 2) IS DISTINCT FROM v_shift.opening_float THEN
    v_float_was := v_shift.opening_float;
    UPDATE public.pos_shifts SET opening_float = round(p_opening_float, 2) WHERE id = p_shift_id;
    v_shift.opening_float := round(p_opening_float, 2);
  END IF;
  SELECT COALESCE(sum(s.total_amount), 0), count(*) INTO v_sales, v_count
    FROM public.pos_sales s WHERE s.shift_id = p_shift_id AND s.status = 'completed';
  SELECT COALESCE(sum(p.amount), 0) INTO v_cash
    FROM public.pos_sale_payments p JOIN public.pos_sales s ON s.id = p.sale_id
   WHERE s.shift_id = p_shift_id AND s.status = 'completed' AND p.method = 'cash';
  -- Sales synced from the web POS have no pos_sale_payments rows; count their
  -- cash through the single payment_method column.
  v_cash := v_cash + COALESCE((SELECT sum(s.total_amount) FROM public.pos_sales s
    WHERE s.shift_id = p_shift_id AND s.status = 'completed' AND s.payment_method = 'cash'
      AND NOT EXISTS (SELECT 1 FROM public.pos_sale_payments p WHERE p.sale_id = s.id)), 0);
  -- 631: the quarantined line. A shift that accepted work the actor was not
  -- permitted to do must say so on the close, not only in the audit log.
  -- #1339: every quarantined op type that belongs to this shift counts, and the
  -- count is the TRUE total - the 20-row detail list is only a sample.
  WITH q AS (
    SELECT 'shift_open'::text AS kind, p_shift_id::text AS id, s.opened_at AS at, s.perm_violation AS flags
      FROM public.pos_shifts s
     WHERE s.id = p_shift_id AND s.perm_violation IS NOT NULL
    UNION ALL
    SELECT 'sale', s.id::text, s.created_at, s.perm_violation
      FROM public.pos_sales s
     WHERE s.shift_id = p_shift_id AND s.perm_violation IS NOT NULL
    UNION ALL
    SELECT 'debt_payment', d.id::text, d.created_at, d.perm_violation
      FROM public.pos_debt_ledger d
     WHERE d.merchant_id = p_merchant_id AND d.perm_violation IS NOT NULL
       AND d.created_at >= v_shift.opened_at
    UNION ALL
    SELECT 'insurance_sale', i.id::text, i.created_at, i.perm_violation
      FROM public.pos_insurance_sales i
     WHERE i.merchant_id = p_merchant_id AND i.perm_violation IS NOT NULL
       AND i.created_at >= v_shift.opened_at
    UNION ALL
    SELECT 'customer', l.entity_id, l.created_at, l.details->'perm_violation'
      FROM public.cashier_audit_log l
     WHERE l.merchant_id = p_merchant_id AND l.action = 'sync.customer_quarantined'
       AND l.created_at >= v_shift.opened_at
  )
  SELECT (SELECT count(*) FROM q),
         COALESCE((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.at DESC)
                     FROM (SELECT * FROM q ORDER BY at DESC LIMIT 20) x), '[]'::jsonb)
    INTO v_q, v_q_list;
  UPDATE public.pos_shifts
     SET closed_at = now(), closing_cash = p_closing_cash,
         expected_cash = v_shift.opening_float + v_cash,
         totals = jsonb_build_object('sales_total', v_sales, 'sale_count', v_count,
                                     'cash_in', v_cash, 'opening_float', v_shift.opening_float,
                                     'opening_float_corrected_from', v_float_was,
                                     'quarantined_count', v_q, 'quarantined', v_q_list)
   WHERE id = p_shift_id;
  RETURN jsonb_build_object('ok', true, 'expected_cash', v_shift.opening_float + v_cash,
                            'sales_total', v_sales, 'sale_count', v_count,
                            'quarantined_count', v_q, 'quarantined', v_q_list);
END;
$function$;
$ddl$;
  ELSE
    DROP FUNCTION IF EXISTS public.cashier_daily_close(uuid, uuid, numeric, uuid, text, numeric);
    RAISE NOTICE '984 rollback: 837 never ran here, so the six-argument close 984 created is dropped - this database returns to 631 single close';
  END IF;
END
$restore6$;

DROP TRIGGER pos_sales_block_void_returned ON public.pos_sales;
DROP FUNCTION public._pos_block_void_returned();
DROP FUNCTION public.cashier_returns_list(uuid, int);
DROP FUNCTION public.cashier_return_undo(uuid, uuid, uuid);
DROP FUNCTION public.cashier_return_sale(uuid, text, jsonb, text, uuid);
DROP FUNCTION public.cashier_sale_returnable(uuid, text);
DROP FUNCTION public._pos_return_commission(uuid, numeric, numeric, numeric);
DROP FUNCTION public._pos_line_net(jsonb, numeric, int);
DROP FUNCTION public._pos_line_value(jsonb);
DROP TABLE public.pos_return_flags;
DROP TABLE public.pos_return_lines;
DROP TABLE public.pos_returns;
ALTER TABLE public.pos_stock_moves DROP CONSTRAINT pos_stock_moves_kind_check;
ALTER TABLE public.pos_stock_moves ADD CONSTRAINT pos_stock_moves_kind_check
  CHECK (kind IN ('sale','restock','count_adjustment','return','dispense','void_restore'));

-- No grant pair for the six-argument close stands here. It exists only in the 837-present branch,
-- where CREATE OR REPLACE preserves the privileges it already had, and in the other branch it has
-- just been dropped. The pair that used to sit here named a function that may not exist, which is
-- how this file failed on the only database it was written for: 42883 on the REVOKE, after the
-- correct DROP, in a file whose end state was right. A rollback that makes an object's existence
-- conditional puts every later statement naming that object back in scope, whether or not the diff
-- shows it.

DO $post$
DECLARE
  v_src          text;
  v_ledger_state text;
  v_ledger       text;
  v_high         int;
BEGIN
  IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '837') THEN
    -- 837 ran here: this database had the six-argument close before 984, gets 837's body back, and
    -- never had the five-argument one, so it must not gain it.
    SELECT prosrc INTO v_src FROM pg_proc
     WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
    ASSERT md5(v_src) = 'b5a02ce2d41829d4254e5bb5ffc9d3ac' AND length(v_src) = 5315,
      '984 rollback post: the six-argument close is not 837 body';
    ASSERT to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)') IS NULL,
      '984 rollback post: 837 ran here, so the five-argument close must not exist - this database ends with one close';
  ELSE
    -- production: 631's five-argument close, and no six-argument one.
    SELECT prosrc INTO v_src FROM pg_proc
     WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)');
    ASSERT md5(v_src) = 'cdf650311f7667ab2ec97fbe99ee38cf' AND length(v_src) = 4504,
      '984 rollback post: the five-argument close is not 631 body - production is not restored';
    ASSERT to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)') IS NULL,
      '984 rollback post: 837 never ran here, so the six-argument close 984 created must be gone';
  END IF;
  ASSERT to_regclass('public.pos_returns') IS NULL, '856 rollback post: pos_returns survived';
  -- The ledger is the apply tool's, not this file's: no rollback in this repo writes
  -- supabase_migrations (892's says so, and docs/migration-deployment.md, "Rolling back a
  -- migration", says why). But the next pending-only deployment will not re-apply 984 while its
  -- row is there, so the returns feature would never come back and nothing would say so. That step
  -- is the operator's, printed loudly rather than taken - and printed only here, after every
  -- assertion above has passed, because removing the row after a rollback that did not commit
  -- leaves a half-applied state the applier cannot see.
  --
  -- This block already reads the ledger, but it read version 837, and the notice below then
  -- asserted a fact about version 984 that nothing had read - two sentences before telling the
  -- operator a DELETE 0 would mean the row had already gone. So the 984 row is read here, after
  -- every assertion above has passed, and the notice is emitted from the branch the read chose.
  -- A read that fails is caught rather than raised: an unreadable ledger must not abort a
  -- restore that has already happened, and it must not be reported as a row this file saw.
  BEGIN
    IF to_regclass('supabase_migrations.schema_migrations') IS NULL THEN
      v_ledger_state := 'no_table';
      v_ledger := 'this database has no supabase_migrations.schema_migrations table, so this file did not check for a 984 row';
    ELSE
      -- The high-water is what decides whether a missing row makes 984 applicable again, and the
      -- answer is not the obvious one: the applier refuses a version at or below it even when the
      -- row is absent (tool/apply_migration.py, plan), and rolling back never lowers it. Read here
      -- so the notice reports it instead of promising a reapplication the tool would refuse.
      SELECT coalesce(max((regexp_match(version, '^([0-9]+)'))[1]::bigint), 0)
        INTO v_high
        FROM supabase_migrations.schema_migrations
       WHERE version ~ '^[0-9]';
      IF EXISTS (SELECT 1 FROM supabase_migrations.schema_migrations WHERE version = '984') THEN
        v_ledger_state := 'recorded';
        v_ledger := 'the 984 row is still in supabase_migrations.schema_migrations';
      ELSE
        v_ledger_state := 'absent';
        v_ledger := format('there is no 984 row in supabase_migrations.schema_migrations, and the registry high-water here is %s', v_high);
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    v_ledger_state := 'unknown';
    v_ledger := format('this file could not read supabase_migrations.schema_migrations (SQLSTATE %s: %s), so it does not know whether a 984 row exists', SQLSTATE, SQLERRM);
  END;

  IF v_ledger_state = 'recorded' THEN
    RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: it restored the pre-984 shape and did NOT touch supabase_migrations.schema_migrations. The 984 row is still there, read after the restore, so the next pending-only deployment WILL NOT re-apply 984. Remove it before the next deployment if the returns feature should come back: DELETE FROM supabase_migrations.schema_migrations WHERE version = ''984''; and expect DELETE 1 - a DELETE 0 now means the row went between this read and your delete, which someone should ask about. Confirm this rollback committed first: if the connection died at COMMIT, removing the row now leaves the returns objects behind and the next deployment will select 984 again.';
  ELSIF v_ledger_state = 'absent' THEN
    RAISE NOTICE '984 rollback: the pre-984 shape is restored, and there is no 984 row in '
      'supabase_migrations.schema_migrations, so there is nothing in the ledger to keep or delete. If you '
      'expected a 984 row here, find out why it is gone before doing anything else: a row deleted by hand '
      'looks exactly like this. %s',
      CASE WHEN 984 <= v_high
           THEN format('This registry''s high-water is %s, at or above 984, so a pending-only deployment will not select 984 even though its row is missing: the applier refuses a version at or below the high-water, and rolling back never lowers it. Nothing this rollback does lowers the high-water - it restores the pre-984 shape - so that reading stands unless a migration above 984 lands first. The returns feature therefore has to come back as a new migration number, reviewed with its own pre-image guard, and until it does it stays absent.', v_high)
           ELSE format('This registry''s high-water is %s, below 984, so as things stand a pending-only deployment will select 984 again if its file is still in the tree, and the returns feature comes back with it; nothing in the ledger has to change for that to happen. That holds only while the high-water stays below 984: it was read at this moment, and a migration that lands above it before that deployment makes the applier refuse 984 instead. If that is not what you want, the alternative is a new migration number, reviewed with its own pre-image guard.', v_high)
      END;
  ELSE
    RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: it restored the pre-984 shape and did NOT touch supabase_migrations.schema_migrations. On the ledger this file can only report what it saw, and %. If a 984 row is there, the next pending-only deployment WILL NOT re-apply 984, so remove it before the next deployment if the returns feature should come back - after confirming this rollback committed, because removing the row after a rollback that did not commit leaves a half-applied state the applier cannot see. Confirm the row first: select version from supabase_migrations.schema_migrations where version = ''984'';', v_ledger;
  END IF;
END
$post$;

-- THE RECORD. 1038's table is the only place that can say this fix is gone: the
-- registry row stays on purpose, so it cannot. Guarded by to_regclass() because a
-- database that predates 1038 has no table and this rollback must still run there,
-- and an upsert because this file is written to survive a second run - a bare
-- INSERT would be the one statement in it that cannot.
DO $record$
BEGIN
  IF to_regclass('supabase_migrations.rollback_records') IS NOT NULL THEN
    INSERT INTO supabase_migrations.rollback_records (version, reason)
    VALUES ('984', 'rolled back 984: the pre-984 cashier_daily_close shape is restored and public.pos_returns is gone')
    ON CONFLICT (version) DO UPDATE
      SET rolled_back_at = now(), reason = excluded.reason, operator = current_user;
  END IF;
END
$record$;
