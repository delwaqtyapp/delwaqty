-- ROLLBACK for 1207_pharmacy_merchant_type. It is named <stem>_rollback.sql because
-- tool/check_rollback_coverage.py pairs the two by stem.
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
-- 'pharmacy'. A merchant row with type='pharmacy' therefore makes the restored
-- constraint refuse the table, and what happens to the DROP depends on the runner.
-- Measured on a scratch server with such a row present, running the same file three
-- ways:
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
-- before anything is added or dropped and raises with their ids, names and
-- statuses. If a row appears between that count and the scan below, the VALIDATE
-- raises instead, and this migration's constraint is still the one enforcing.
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
--
-- NOT VALID IS THE MOMENTARY FORM HERE, NOT THE END STATE. It is used because ADD
-- CONSTRAINT ... NOT VALID is the moment-only operation and VALIDATE CONSTRAINT is
-- the scan; what must never happen is a rollback that ENDS with an unvalidated
-- constraint, because that commits the enforcement and not the guarantee: every
-- write after it is checked against a list the existing rows were never tested
-- against, and anything reading pg_constraint.convalidated sees a constraint it
-- cannot trust. So the order below is add NOT VALID, validate, drop, rename, and
-- the file's last act is to read the restored constraint back and refuse unless it
-- is 483's text AND validated.
--
-- WHY THAT ORDER AND NOT DROP-THEN-ADD. If the live constraint is dropped first
-- there is an interval in which neither is enforced, and this file runs because
-- something is already wrong. Adding the old list first means two constraints
-- coexist for the length of the scan: a row the 483 list cannot hold fails at
-- VALIDATE while this migration's constraint is still enforcing, and the DROP is
-- never reached. That is the correct outcome, and it is the reason for the order.
-- It is a better failure, not a hole closed: the single DO block above already
-- means no runner can leave the table with neither constraint, so what this order
-- changes is where the failure lands and what it names.
-- The next person to read this will see two constraints and want to tidy one away
-- early; that is the one change that must not be made.
--
-- THE LOCK, STATED AS MEASURED. VALIDATE CONSTRAINT takes SHARE UPDATE EXCLUSIVE
-- where ADD CONSTRAINT takes ACCESS EXCLUSIVE, but under scripts/run_rollback.sh
-- the whole file is already one transaction, so the first ALTER's ACCESS EXCLUSIVE
-- is held to commit and the scan runs under it whichever order these statements
-- take. The weaker lock materialises only where the statements run as separate
-- transactions, which is the two non-wrapped runners above. This file cannot open
-- its own transaction to get that - tool/check_rollback_file.py refuses one, for
-- the reason it gives - so the order here is for the window with no constraint and
-- for the refusal that names the row, not for the lock.
--
-- Guards mirror the forward migration: abort unless the live object is this
-- migration's post-image or 483's pre-image, and converge when 483's is already
-- installed. Every guard runs before the first mutation.
--
-- The registry row is not touched by this file. After a clean run the operator
-- removes it, as its own statement, before the next deployment:
--     DELETE FROM supabase_migrations.schema_migrations WHERE version = '1207';
-- ACTION REQUIRED: a rollback that leaves the ledger saying "applied" looks like
-- success and behaves like a silent reversal.

DO $rollback$
DECLARE
  v_chk      text;
  v_src      text;
  v_n        bigint;
  v_rows     text;
  v_valid    boolean;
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
  -- The applier's own lock, taken first and on the applier's key. tool/apply_migration.py
  -- (line 907) runs pg_advisory_xact_lock(hashtext('delwaqty.apply_migration')) and holds
  -- it for the length of its transaction, so a rollback that takes the SAME key cannot be
  -- mid-flight while an apply of the next migration is. A rollback-specific key would be
  -- worse than no lock at all: it would exclude other rollbacks and still race the applier,
  -- which is the only writer this file has to be ordered against. The key is copied from
  -- the applier, not invented here - if that line ever changes, this one has to change with
  -- it, and a stale key fails open rather than closed.
  PERFORM pg_advisory_xact_lock(hashtext('delwaqty.apply_migration'));
  -- guard: the constraint must be this migration's post-image or 483's pre-image
  SELECT pg_get_constraintdef(oid), convalidated INTO v_chk, v_valid
    FROM pg_constraint
   WHERE conname = 'merchants_type_check'
     AND conrelid = 'public.merchants'::regclass;

  IF v_chk IS NULL THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: merchants_type_check is missing on public.merchants - schema drift, aborting before any mutation';
  END IF;

  -- pg_get_constraintdef appends ' NOT VALID' to an unvalidated constraint, so the
  -- comparison accepts either rendering: a 483 list left NOT VALID by whatever installed
  -- it is still 483's list, and this file converges on it below rather than calling it
  -- drift. convalidated is read separately, because the suffix is not the whole answer.
  IF v_chk = v_pre_chk OR v_chk = v_pre_chk || ' NOT VALID' THEN
    RAISE NOTICE 'rollback pharmacy_merchant_type: 483 constraint already installed (validated: %), re-installing the same list', v_valid;
  ELSIF v_chk <> v_post_chk AND v_chk <> v_post_chk || ' NOT VALID' THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: merchants_type_check is neither this migration''s post-image nor the 483 pre-image, aborting before any mutation. live: %', v_chk;
  END IF;

  -- guard: the scratch name this file uses must be free. The only statements that
  -- create it are inside this DO block, so this file cannot leave one behind: a
  -- constraint already carrying that name belongs to something else, and a rollback
  -- does not get to drop or adopt it.
  IF EXISTS (SELECT 1 FROM pg_constraint
              WHERE conname = 'merchants_type_check_pre483'
                AND conrelid = 'public.merchants'::regclass)
  THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: a constraint named merchants_type_check_pre483 is already on public.merchants (validated: %). This file only creates that name inside a single DO block, which is atomic, so it did not leave it there. Rename or drop it, then re-run.',
      (SELECT convalidated FROM pg_constraint
        WHERE conname = 'merchants_type_check_pre483'
          AND conrelid = 'public.merchants'::regclass);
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

  -- preflight: name the rows the restored CHECK cannot hold, before touching anything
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

  -- mutations: one statement, so one implicit transaction, in one order.
  IF v_chk = v_post_chk OR v_chk = v_post_chk || ' NOT VALID' THEN
    -- the 483 list goes on beside the live one: moment-only, no scan
    EXECUTE format('ALTER TABLE public.merchants ADD CONSTRAINT merchants_type_check_pre483 %s NOT VALID', v_pre_chk);

    -- the scan. If a row written under the new list cannot hold the old one this
    -- raises here, with this migration's constraint still on the table, and the
    -- DROP below is never reached.
    ALTER TABLE public.merchants VALIDATE CONSTRAINT merchants_type_check_pre483;

    -- only now does the new one go, and the old one takes its name back
    ALTER TABLE public.merchants DROP CONSTRAINT merchants_type_check;
    ALTER TABLE public.merchants RENAME CONSTRAINT merchants_type_check_pre483 TO merchants_type_check;
  ELSE
    -- 483's list is already the live one. Nothing to swap; the only thing that can
    -- still be wrong is that it was left unvalidated by whatever installed it.
    IF NOT v_valid THEN
      ALTER TABLE public.merchants VALIDATE CONSTRAINT merchants_type_check;
      RAISE NOTICE 'rollback pharmacy_merchant_type: merchants_type_check was installed but unvalidated; validated it';
    END IF;
  END IF;

  EXECUTE 'CREATE OR REPLACE FUNCTION public.is_cashier_type(p_type text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''public'', ''pg_temp''
AS $function$' || v_pre_body || '$function$';

  -- last act: read the restored constraint back, because "restored" is a claim about
  -- two things and only one of them is the text.
  SELECT pg_get_constraintdef(oid), convalidated INTO v_chk, v_valid
    FROM pg_constraint
   WHERE conname = 'merchants_type_check'
     AND conrelid = 'public.merchants'::regclass;

  IF v_chk IS DISTINCT FROM v_pre_chk THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: the constraint left on public.merchants is not 483''s text. live: %', coalesce(v_chk, '<missing>');
  END IF;

  IF v_valid IS NOT TRUE THEN
    RAISE EXCEPTION 'rollback pharmacy_merchant_type: merchants_type_check carries 483''s text but is NOT VALID - the rows have never been tested against it and pg_constraint.convalidated says so. Refusing to report success.';
  END IF;

  RAISE NOTICE 'rollback pharmacy_merchant_type: 483 restored, merchants_type_check validated (convalidated = %), is_cashier_type back to 483''s body', v_valid;
END
$rollback$;
