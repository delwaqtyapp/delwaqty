-- ROLLBACK for pending_pharmacy_merchant_type. PENDING NUMBER: the migration's
-- number is assigned at apply time, and this file must be renamed to follow it,
-- <stem>_rollback.sql, because tool/check_rollback_coverage.py pairs the two by
-- stem.
--
-- It restores 483's two objects exactly: merchants_type_check without 'pharmacy'
-- and is_cashier_type without 'pharmacy' in its array. Both texts were diffed byte
-- for byte against what 483 installs, and the result was exercised against a
-- scratch server: apply the forward migration, read both objects back, apply this,
-- read them again, and both are 483's text byte for byte.
--
-- WHY EVERY MUTATION IS INSIDE ONE DO BLOCK.
-- A rollback is not the inverse of a migration once data has moved in between.
-- The forward migration is a schema edit against rows that satisfy it; this file
-- is a schema edit against rows written under the new one, and 483's list has no
-- 'pharmacy'. A merchant row with type='pharmacy' therefore makes the ADD
-- CONSTRAINT below raise, and what happens to the DROP in front of it depends on
-- the runner. Measured on a scratch server with such a row present, running the
-- same file three ways:
--   * psql in one transaction with ON_ERROR_STOP (scripts/run_rollback.sh): the
--     bare ADD raises CheckViolation, the transaction aborts, and the constraint
--     afterwards is present, validated and still carrying 'pharmacy'. A refusal,
--     but one that names no rows.
--   * psql in one session with autocommit and no ON_ERROR_STOP: the DROP commits,
--     the ADD fails, and the constraint is ABSENT - in no form, and nothing says
--     so. The worst of the three.
--   * one psql session per statement, continuing after errors: identical to the
--     previous one, constraint ABSENT.
-- A top-level BEGIN/COMMIT cannot fix that: tool/check_rollback_file.py refuses
-- it, because a file that commits its own transaction releases the work before a
-- later guard can fail. Collapsing every mutation into a single DO block fixes it
-- instead: one statement, so one implicit transaction, so a failing guard or ADD
-- leaves the previous constraint in place whatever the runner does.
--
-- WHAT THE OPERATOR SEES WHEN IT REFUSES: the preflight counts the blocking rows
-- before anything is dropped and raises with their ids, names and statuses.
--
-- DATA PLAN - what to do when it refuses. This file will not choose for you:
-- re-typing a pharmacy to 'general' is a business decision with money behind it.
-- For each row the error names:
--   1. Look at what hangs off it before touching it: products and offers,
--      merchant_cash_ledger and merchant_payout_requests rows, orders, and any
--      wallet balance. A merchant with financial history is not a row to delete.
--   2. Then choose per row: re-type it to the closest 483 value ('general' for a
--      general store) when the business still trades and its history must
--      survive; delete the merchant and its dependents when it was created only
--      to exercise the pharmacy feature and holds no financial history.
--   3. Re-run this rollback. The preflight re-reads the rows on every run, so it
--      is safe to run after each fix, and nothing is mutated until the count is
--      zero.
-- NOT VALID is not an alternative and must not be added to the ADD below. It would
-- commit a constraint that is present, unvalidated and silently permitting exactly
-- the rows it was written to reject - worse than the absent case, because it looks
-- like a guarantee.
--
-- Guards mirror the forward migration: abort unless the live object is this
-- migration's post-image or 483's pre-image, and converge when 483's is already
-- installed. Every guard runs before the first mutation.
--
-- The registry row is not touched by this file. After a clean run the operator
-- removes it, as its own statement, before the next deployment:
--     DELETE FROM supabase_migrations.schema_migrations WHERE version = '<assigned>';
-- ACTION REQUIRED: a rollback that leaves the ledger saying "applied" looks like
-- success and behaves like a silent reversal.

DO $rollback$
DECLARE
  v_chk      text;
  v_src      text;
  v_n        bigint;
  v_rows     text;
  v_pre_chk  constant text := 'CHECK ((type = ANY (ARRAY[''food''::text, ''restaurant''::text, ''grocery''::text, ''supermarket''::text, ''electronics''::text, ''fashion''::text, ''flowers''::text, ''bakery''::text, ''general''::text, ''fruits''::text, ''meat''::text, ''seafood''::text, ''sweets''::text, ''clothing''::text, ''shoes''::text, ''mobile''::text, ''furniture''::text, ''home''::text, ''cafe''::text, ''petShop''::text, ''fitness''::text, ''gas''::text, ''carwash''::text, ''perfumes''::text, ''spices''::text, ''dairy''::text, ''accessories''::text, ''butcher''::text, ''vegetables''::text, ''service''::text, ''home_services''::text, ''plumbing''::text, ''electrical''::text, ''cleaning''::text, ''handyman''::text, ''carpentry''::text, ''ac_maintenance''::text, ''painting''::text, ''pest_control''::text, ''appliance_repair''::text, ''doctor''::text, ''clinic''::text, ''other''::text, ''juice_shop''::text, ''advertising''::text])))';
  v_post_chk constant text := 'CHECK ((type = ANY (ARRAY[''food''::text, ''restaurant''::text, ''grocery''::text, ''supermarket''::text, ''pharmacy''::text, ''electronics''::text, ''fashion''::text, ''flowers''::text, ''bakery''::text, ''general''::text, ''fruits''::text, ''meat''::text, ''seafood''::text, ''sweets''::text, ''clothing''::text, ''shoes''::text, ''mobile''::text, ''furniture''::text, ''home''::text, ''cafe''::text, ''petShop''::text, ''fitness''::text, ''gas''::text, ''carwash''::text, ''perfumes''::text, ''spices''::text, ''dairy''::text, ''accessories''::text, ''butcher''::text, ''vegetables''::text, ''service''::text, ''home_services''::text, ''plumbing''::text, ''electrical''::text, ''cleaning''::text, ''handyman''::text, ''carpentry''::text, ''ac_maintenance''::text, ''painting''::text, ''pest_control''::text, ''appliance_repair''::text, ''doctor''::text, ''clinic''::text, ''other''::text, ''juice_shop''::text, ''advertising''::text])))';
  v_pre_body  constant text := '
  SELECT coalesce(p_type = ANY (ARRAY[
    ''food'',''restaurant'',''cafe'',''juice_shop'',''bakery'',''sweets'',''grocery'',
    ''supermarket'',''fruits'',''vegetables'',''butcher'',''meat'',''seafood'',''dairy'',
    ''spices'',''general'',''electronics'',''mobile'',''fashion'',''clothing'',''shoes'',
    ''accessories'',''perfumes'',''flowers'',''petShop'',''furniture'',''home'',
    ''advertising''
  ]), false);
';
  v_post_body constant text := '
  SELECT coalesce(p_type = ANY (ARRAY[
    ''food'',''restaurant'',''cafe'',''juice_shop'',''bakery'',''sweets'',''grocery'',
    ''supermarket'',''pharmacy'',''fruits'',''vegetables'',''butcher'',''meat'',''seafood'',''dairy'',
    ''spices'',''general'',''electronics'',''mobile'',''fashion'',''clothing'',''shoes'',
    ''accessories'',''perfumes'',''flowers'',''petShop'',''furniture'',''home'',
    ''advertising''
  ]), false);
';
BEGIN
  -- guard: the constraint must be this migration's post-image or 483's pre-image
  SELECT pg_get_constraintdef(oid) INTO v_chk
    FROM pg_constraint
   WHERE conname = 'merchants_type_check'
     AND conrelid = 'public.merchants'::regclass;

  IF v_chk IS NULL THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: merchants_type_check is missing on public.merchants - schema drift, aborting before any mutation';
  END IF;

  IF v_chk = v_pre_chk THEN
    RAISE NOTICE 'rollback pharmacy_merchant_type: 483 constraint already installed, re-installing the same list';
  ELSIF v_chk <> v_post_chk THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: merchants_type_check is neither this migration''s post-image nor the 483 pre-image, aborting before any mutation. live: %', v_chk;
  END IF;

  -- guard: the function must be this migration's post-image or 483's pre-image
  SELECT prosrc INTO v_src
    FROM pg_proc
   WHERE proname = 'is_cashier_type'
     AND pronamespace = 'public'::regnamespace
     AND pronargs = 1;

  IF v_src IS NULL THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: public.is_cashier_type(text) is missing - schema drift, aborting before any mutation';
  END IF;

  IF v_src = v_pre_body THEN
    RAISE NOTICE 'rollback pharmacy_merchant_type: 483 is_cashier_type already installed';
  ELSIF v_src <> v_post_body THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: is_cashier_type is neither this migration''s post-image nor the 483 pre-image, aborting before any mutation. live: %', v_src;
  END IF;

  -- preflight: name the rows the restored CHECK cannot hold, before dropping anything
  SELECT count(*),
         string_agg(format('%s (%s, %s)', m.id, coalesce(nullif(m.name, ''), '<no name>'), m.status), ', ' ORDER BY m.id)
    INTO v_n, v_rows
    FROM public.merchants m
   WHERE m.type = 'pharmacy';

  IF v_n > 0 THEN
    RAISE EXCEPTION USING
      ERRCODE = 'raise_exception',
      MESSAGE = format('rollback pharmacy_merchant_type REFUSED: %s merchant row(s) still have type ''pharmacy'', and the 483 constraint this rollback restores does not permit that value.', v_n),
      DETAIL  = format('Blocking rows (id (name, status)): %s', v_rows),
      HINT    = 'Re-type or delete these rows and their dependents, then re-run. See the DATA PLAN in this file header.';
  END IF;

  -- mutations: one statement, so one implicit transaction
  ALTER TABLE public.merchants DROP CONSTRAINT merchants_type_check;
  EXECUTE format('ALTER TABLE public.merchants ADD CONSTRAINT merchants_type_check %s', v_pre_chk);
  EXECUTE 'CREATE OR REPLACE FUNCTION public.is_cashier_type(p_type text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''public'', ''pg_temp''
AS $function$' || v_pre_body || '$function$';
END
$rollback$;
