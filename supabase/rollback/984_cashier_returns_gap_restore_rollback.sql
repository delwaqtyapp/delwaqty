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
-- No top-level BEGIN/COMMIT. Atomicity is the runner's: scripts/run_rollback.sh applies this file
-- in one transaction with ON_ERROR_STOP, and a file this size cannot supply that guarantee to a
-- client that invokes the SQL directly. What the file can supply is ordering, so every refusal it
-- makes happens in the preflight below, before the first statement that changes anything.
--
-- 984 records the body it replaced, not the function's comment. A comment the six-argument close
-- carried before 984 is therefore not restored; it is set to NULL on the way back, because NULL is
-- the only value this file can name.

DO $guard$
DECLARE
  v_src text;
BEGIN
  SELECT prosrc INTO v_src FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
  IF NOT (v_src IS NOT NULL AND md5(v_src) = '103f581a16fb5ae132d9fa9e38b5abda' AND length(v_src) = 6462) THEN
    RAISE EXCEPTION '984 rollback: cashier_daily_close is not the 856 body';
  END IF;
  IF NOT (to_regclass('public.pos_returns') IS NOT NULL) THEN
    RAISE EXCEPTION '984 rollback: pos_returns is missing';
  END IF;
  IF NOT ((SELECT count(*) FROM public.pos_returns) = 0) THEN
    RAISE EXCEPTION '984 rollback: pos_returns holds rows; they are cash history and must be handled by hand first';
  END IF;
  IF NOT (NOT EXISTS (SELECT 1 FROM public.pos_stock_moves WHERE kind = 'return_undo')) THEN
    RAISE EXCEPTION '984 rollback: return_undo stock moves exist';
  END IF;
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
-- What 984 put here, and what it replaced. Read from the function's own comment, written by 984's
-- install, never from the migration ledger: the carrier path applies these files without writing a
-- schema_migrations row, so a ledger lookup answers "837 never ran" on a database that already had a
-- six-argument close. That answer was believed once and the function was dropped.
--
-- The marker is '984:replaced6=<md5>:<len>|absent|unknown;replaced5=<md5>:<len>|absent|unknown'.
-- Three values, not two: 'unknown' is written when the capture could not read a body it knew
-- existed, and it is neither a hash nor a verified absence. No marker means
-- this rollback cannot tell what it is looking at, and it refuses rather than guess.
-- No ON COMMIT DROP: psql -f commits each statement, and a rollback applied that way (the applier's
-- own semantics) would lose the table between statements. A session temp table is enough.
CREATE TEMP TABLE IF NOT EXISTS _rb984_pre (prev6 text, prev5 text);
TRUNCATE _rb984_pre;

DO $read_marker$
DECLARE
  v_marker text;
  v_prev6 text;
  v_prev5 text;
BEGIN
  SELECT obj_description(oid, 'pg_proc') INTO v_marker FROM pg_proc
   WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
  IF v_marker IS NULL OR v_marker NOT LIKE '984:replaced6=%' THEN
    RAISE EXCEPTION '984 rollback refused: the six-argument close carries no marker from 984 (comment: %), so this rollback cannot tell what 984 replaced here and will not drop or overwrite it. If this database predates 984, the rollback does not apply to it; if 984 was applied by a path that stripped comments, restore the close by hand from the body you have.', coalesce(v_marker, '<none>');
  END IF;
  INSERT INTO _rb984_pre(prev6, prev5)
  VALUES (split_part(split_part(v_marker, 'replaced6=', 2), ';', 1),
          split_part(split_part(v_marker, 'replaced5=', 2), ';', 1));

  -- Every refusal this file can make lives here, before the first statement that changes anything.
  -- It used to sit beside the restore it guarded, and that is a fail-open on an autocommit run that
  -- does not stop on error: the five-argument close was restored and granted to authenticated by an
  -- earlier block, then the six-argument refusal aborted the file, leaving a returns-blind close
  -- callable on a database where 984 and its returns objects were still installed. A guard that
  -- runs after a mutation is a report, not a guard.
  SELECT prev6, prev5 INTO v_prev6, v_prev5 FROM _rb984_pre;
  IF v_prev6 = 'unknown' THEN
    RAISE EXCEPTION '984 rollback refused: 984 recorded that it could NOT capture what it replaced here - this database was already running 984 from a version that kept no record, so the pre-984 shape of the six-argument close is unknown. This file will not drop it and will not restore a body it cannot name. Restore the pre-984 close by hand from the migration ledger or a backup, then run this file again.';
  END IF;
  IF v_prev6 IS DISTINCT FROM 'absent' AND v_prev6 IS DISTINCT FROM 'b5a02ce2d41829d4254e5bb5ffc9d3ac:5315' THEN
    RAISE EXCEPTION '984 rollback refused: the six-argument close 984 replaced here was not 837''s body (984 recorded %), and this file only carries 837''s. Dropping it would remove a function the till had before 984, and restoring 837''s body would install one it never had. Restore that body by hand.', coalesce(v_prev6, '<none>');
  END IF;
  IF v_prev5 IS DISTINCT FROM 'absent' AND v_prev5 IS DISTINCT FROM 'cdf650311f7667ab2ec97fbe99ee38cf:4504' THEN
    RAISE EXCEPTION '984 rollback refused: the five-argument close 984 replaced here was not 631''s body (984 recorded %), and this file only carries 631''s. Restore that body by hand; the rollback will not install a close that was never here.', coalesce(v_prev5, '<none>');
  END IF;
END
$read_marker$;

DO $restore5$
DECLARE
  v_prev5 text;
BEGIN
  SELECT prev5 INTO v_prev5 FROM _rb984_pre;
  IF v_prev5 = 'absent' THEN
    RAISE NOTICE '984 rollback: 984 did not replace a five-argument close here - none existed - so none is re-created; this database ends the rollback with one close';
    RETURN;
  END IF;
  -- Act, do not decide: the preflight refused already if this value was anything but 631's pin.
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
DECLARE
  v_prev6 text;
BEGIN
  SELECT prev6 INTO v_prev6 FROM _rb984_pre;
  IF v_prev6 = 'absent' THEN
    DROP FUNCTION IF EXISTS public.cashier_daily_close(uuid, uuid, numeric, uuid, text, numeric);
    RAISE NOTICE '984 rollback: 984 created the six-argument close here - none existed before - so it is dropped; this database returns to 631 single close';
    RETURN;
  END IF;
  -- Act, do not decide: the preflight refused already if this value was anything but 837's pin.
  IF true THEN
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
    -- 984's installation marker goes with the body it marked. CREATE OR REPLACE preserves a
    -- function's comment, so without this line the database keeps saying "984 installed here" while
    -- holding 837's body: the next install sees the marker, skips the install, and then fails its own
    -- post-check on that body. That is a database that looks rolled back and cannot be re-migrated,
    -- the worst of the three states, because it is the one that looks fine.
    --
    -- Cleared only after the restore has succeeded. If the EXECUTE above raised, this line is never
    -- reached and the marker stays, so a retry still knows what is installed here.
    --
    -- The one thing this cannot restore is a comment the function carried before 984: the install
    -- captures the body, not the comment, so NULL is the only value this file can honestly write.
    EXECUTE 'COMMENT ON FUNCTION public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric) IS NULL';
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

-- RAISE, never ASSERT, in everything below: plpgsql.check_asserts is a session setting an applier
-- can switch off, and a guard that depends on a default is documentation, not a check. 1000 and 1001
-- are written this way; the ASSERTs in the rest of this repo are not a style to copy.
DO $post$
DECLARE
  v_src text;
  v_prev6 text;
  v_prev5 text;
BEGIN
  -- Keyed on what 984 recorded it replaced, not on the ledger: the ledger is silent on the carrier
  -- path, and this branch used to read that silence as "nothing was here".
  SELECT prev6, prev5 INTO v_prev6, v_prev5 FROM _rb984_pre;

  IF v_prev6 = 'absent' THEN
    -- 984 created the six-argument close here; it must be gone, and the five-argument one comes back
    -- only if it was here before 984.
    IF NOT (to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)') IS NULL) THEN
      RAISE EXCEPTION '984 rollback post: 984 created the six-argument close here, so it must be gone';
    END IF;
    IF v_prev5 = 'absent' THEN
      IF to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)') IS NOT NULL THEN
        RAISE EXCEPTION '984 rollback post: no five-argument close existed before 984, so none may exist after it';
      END IF;
    ELSE
      v_src := NULL;
      SELECT prosrc INTO v_src FROM pg_proc
       WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)');
      IF v_src IS NULL THEN
        RAISE EXCEPTION '984: public.cashier_daily_close is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected cdf650311f7667ab2ec97fbe99ee38cf / 4504)';
      END IF;
      IF NOT (md5(v_src) = 'cdf650311f7667ab2ec97fbe99ee38cf' AND length(v_src) = 4504) THEN
        RAISE EXCEPTION '984 rollback post: the five-argument close is not 631 body - the pre-984 shape is not restored';
      END IF;
    END IF;
  ELSE
    -- 984 replaced a six-argument body it recorded as 837's; that body is back, and the
    -- five-argument one exists only if it was here before 984.
    v_src := NULL;
    SELECT prosrc INTO v_src FROM pg_proc
     WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)');
    IF v_src IS NULL THEN
      RAISE EXCEPTION '984: public.cashier_daily_close is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected b5a02ce2d41829d4254e5bb5ffc9d3ac / 5315)';
    END IF;
    IF NOT (md5(v_src) = 'b5a02ce2d41829d4254e5bb5ffc9d3ac' AND length(v_src) = 5315) THEN
      RAISE EXCEPTION '984 rollback post: the six-argument close is not 837 body - the body 984 replaced is not restored';
    END IF;
    IF obj_description(to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text,numeric)'), 'pg_proc') LIKE '984:%' THEN
      RAISE EXCEPTION '984 rollback post: the 984 installation marker survived the restore - the next install would skip the install and then fail its own post-check';
    END IF;
    IF v_prev5 = 'absent' THEN
      IF to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)') IS NOT NULL THEN
        RAISE EXCEPTION '984 rollback post: no five-argument close existed before 984, so none may exist after it';
      END IF;
    ELSE
      v_src := NULL;
      SELECT prosrc INTO v_src FROM pg_proc
       WHERE oid = to_regprocedure('public.cashier_daily_close(uuid,uuid,numeric,uuid,text)');
      IF v_src IS NULL THEN
        RAISE EXCEPTION '984: public.cashier_daily_close is ABSENT after this step - nothing is installed there, so the body check has nothing to compare and must not pass by default (expected cdf650311f7667ab2ec97fbe99ee38cf / 4504)';
      END IF;
      IF NOT (md5(v_src) = 'cdf650311f7667ab2ec97fbe99ee38cf' AND length(v_src) = 4504) THEN
        RAISE EXCEPTION '984 rollback post: the five-argument close is not 631 body - the pre-984 shape is not restored';
      END IF;
    END IF;
  END IF;
  IF NOT (to_regclass('public.pos_returns') IS NULL) THEN
    RAISE EXCEPTION '856 rollback post: pos_returns survived';
  END IF;
  -- The ledger is the apply tool's, not this file's: no rollback in this repo writes
  -- supabase_migrations (892's says so, and docs/migration-deployment.md, "Rolling back a
  -- migration", says why). But the next pending-only deployment will not re-apply 984 while its
  -- row is there, so the returns feature would never come back and nothing would say so. That step
  -- is the operator's, printed loudly rather than taken - and printed only here, after every
  -- assertion above has passed, because removing the row after a rollback that did not commit
  -- leaves a half-applied state the applier cannot see.
  RAISE NOTICE 'ACTION REQUIRED, once this rollback has COMMITTED: it restored the pre-984 shape and did NOT touch supabase_migrations.schema_migrations. The 984 row is still there, so the next pending-only deployment WILL NOT re-apply 984. Remove it before the next deployment if the returns feature should come back: DELETE FROM supabase_migrations.schema_migrations WHERE version = ''984''; and expect DELETE 1 - DELETE 0 means it was already gone, and someone should ask why. Confirm this rollback committed first: if the connection died at COMMIT, removing the row now leaves the returns objects behind and the next deployment will select 984 again.';
END
$post$;

-- 984 created public.migration_preimages to record what it replaced. It goes with the rest of 984:
-- once this rollback has acted on the pre-image, the row would only be read by a second rollback,
-- which must refuse, and dropping it means a later re-apply captures the live shape fresh instead of
-- inheriting a stale one.
--
-- THE DROP IS CORRECT ONLY BECAUSE 984 OWNS THIS TABLE SOLELY, and both conditions that make it so
-- are written here, because whoever breaks either one will not read this file first.
--
-- First: the table is created IF NOT EXISTS. An environment that already had a table of this name -
-- nothing in this repository creates one, so it would have been made by hand - has it adopted by
-- 984's install and dropped here, and whatever was in it goes with it. That is the note for the
-- person who put it there, not a defect in this file.
--
-- Second: the table is keyed (migration, object_name), so it is built to hold pre-images for any
-- migration, not just this one. The day a second migration writes into it, whichever of the two
-- rollbacks runs first drops the other's rows, and this statement must become
--   DELETE FROM public.migration_preimages WHERE migration = '984';
-- at this same point, after the restore has succeeded. Sole ownership is the condition the DROP
-- rests on; the DELETE keeps the spent-row semantics and leaves the table and its other rows alone.
DROP TABLE IF EXISTS public.migration_preimages;
