-- 1166: a wallet credit must name what it is crediting
--
-- WHY
-- 601 made (wallet, reference_type, reference_id) the key that stops the same
-- money landing twice, but left both reference parameters with defaults
-- ('credit' and NULL). A NULL reference_id is invisible to both halves of that
-- guard: wallet_transactions_credit_ref_uniq is partial on
-- reference_id IS NOT NULL, and the function's own lookup was skipped for it.
-- So a credit that omitted the reference landed every time it was called, and
-- nothing in the database stopped it.
--
-- The audit behind this migration found no live path that omits it:
--   * 601 _finalize_order_cancel          -> 'refund' + p_order_id
--   * 601 admin_review_refund             -> 'refund_request' + p_request_id
--   * 849 captain_report_customer_refused -> 'refund' + p_order_id
--   * _driver_delay_redispatch's old call (baseline) is dead: 395 re-emits that
--     function and it now uses _platform_credit_grant with the order id;
--   * wallet_refund, the one wrapper that forwarded a caller-supplied
--     reference_id whose default was NULL, was dropped by 601:517.
-- The function is executable only by postgres/service_role and refuses unless
-- delwaqty.wallet_credit_internal='on' is set inside the same transaction, so a
-- client cannot reach it at all. This closes a shape rather than repairing a
-- defect: the shape survives until the next function forgets the reference.
--
-- WHAT CHANGES
--   * No parameter carries a default any more. PostgreSQL requires every
--     parameter after one with a default to have a default too, so removing the
--     two reference defaults means p_description loses its 'Credit' default as
--     well. All three callers already pass all five arguments.
--   * A missing or blank reference_type, or a missing reference_id, is refused
--     with ok:false code REFERENCE_REQUIRED naming the field, before anything is
--     written - not even a wallet row. A refusal rather than a raise, because
--     every caller already checks ok and the other refusals in this function
--     answer the same way.
--   * The idempotency block no longer needs its "p_reference_id IS NOT NULL"
--     wrapper, because that case cannot reach it now.
--
-- WHY DROP AND RECREATE
-- PostgreSQL refuses to remove parameter defaults with CREATE OR REPLACE
-- ("cannot remove parameter defaults from existing function. HINT: Use DROP
-- FUNCTION ... first"), so the shape change cannot be done any other way. The
-- signature (uuid, numeric, text, text, uuid) is unchanged; the owner and the
-- grants are captured before the drop and restored after it, and nothing holds
-- this function's oid: every caller is plpgsql and calls it by name, so no
-- prepared plan or dependency points at the old oid. The precondition refuses to
-- apply if anything does depend on it.
--
-- THE PATCH THIS FILE CARRIES FORWARD
-- The live body is not 601's: 610 Part 2 M4/M7 anchor-patched the ledger INSERT
-- to write user_id, so 558's (user_id, type, reference_id) index covers these
-- rows. Re-emitting 601's body here would silently revert that. The body below
-- carries 610's insert and its "-- 610 M4" marker, and the precondition refuses
-- to apply if the marker is missing - a database without 610's patch is not a
-- database this migration was written against.
--
-- THE HARDENING THIS FILE CARRIES FORWARD TOO
-- 550 hardened every SECURITY DEFINER function in public to
-- 'public', 'pg_temp'. 601's re-emission of this one set it back to 'public'
-- only, and 840 re-asserted the invariant and ALTERed this function (among four)
-- back to 'public', 'pg_temp'. Because 1166 drops and recreates the function, the
-- new definition is what decides the setting - carrying 601's line here would
-- have silently undone 840 and left the credit primitive weaker than the
-- migration that hardened it. The body below carries 'public', 'pg_temp', and
-- the postcheck asserts the setting survived. supabase/tests/
-- 550_definer_search_path_test.sql is the durable guard on the invariant.
--
-- Rollback: supabase/rollback/1166_wallet_credit_requires_reference_rollback.sql
-- restores the 610-patched body with its defaults, refuses to run when the body
-- is not 1166's, and 1166 re-applies on top of it.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

-- ── precondition: the live body is 601's, with 610's patch and its defaults ─
DO $pre$
DECLARE
  v_oid oid;
  v_def text;
  v_has_defaults boolean;
BEGIN
  v_oid := to_regprocedure('public._wallet_credit(uuid,numeric,text,text,uuid)');
  IF v_oid IS NULL THEN
    RAISE EXCEPTION '1166 aborted: public._wallet_credit(uuid,numeric,text,text,uuid) is missing';
  END IF;
  v_def := pg_get_functiondef(v_oid);
  IF position('REFERENCE_REQUIRED' in v_def) > 0 THEN
    RAISE EXCEPTION '1166 aborted: _wallet_credit already refuses a missing reference; nothing to do';
  END IF;
  IF position('FORBIDDEN_INTERNAL_ONLY' in v_def) = 0
     OR position('IDEMPOTENCY_CONFLICT' in v_def) = 0 THEN
    RAISE EXCEPTION '1166 aborted: _wallet_credit is not the 601 body this migration was written against - re-pin it from the database before applying';
  END IF;
  IF position('-- 610 M4' in v_def) = 0 OR position('user_id' in v_def) = 0 THEN
    RAISE EXCEPTION '1166 aborted: 610''s user_id patch is not in the body; re-emitting the body here would silently revert it';
  END IF;
  SELECT proargdefaults IS NOT NULL INTO v_has_defaults FROM pg_proc WHERE oid = v_oid;
  IF NOT v_has_defaults THEN
    RAISE EXCEPTION '1166 aborted: _wallet_credit no longer declares parameter defaults, so it is not the 601 shape';
  END IF;
  IF has_function_privilege('authenticated', v_oid, 'EXECUTE')
     OR has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1166 aborted: an API role can execute _wallet_credit today, which is not the state this migration was written against';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_depend d
              WHERE d.refclassid = 'pg_proc'::regclass AND d.refobjid = v_oid
                AND d.deptype IN ('n', 'a') AND d.objid <> v_oid) THEN
    RAISE EXCEPTION '1166 aborted: another object depends on _wallet_credit, so it cannot be dropped here';
  END IF;
END $pre$;

-- ── capture what the drop would otherwise lose ────────────────────────────
CREATE TEMP TABLE _1166_wallet_credit_before ON COMMIT DROP AS
SELECT oid, pg_get_userbyid(proowner) AS owner
  FROM pg_proc WHERE oid = 'public._wallet_credit(uuid,numeric,text,text,uuid)'::regprocedure;

DROP FUNCTION public._wallet_credit(uuid, numeric, text, text, uuid);

-- ── the function: no defaults, and a credit with no reference is refused ───
CREATE FUNCTION public._wallet_credit(
  p_user_id uuid, p_amount numeric, p_description text,
  p_reference_type text, p_reference_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_wallet_id uuid;
  v_balance numeric;
  v_after numeric;
  v_tx_id uuid;
  v_existing_id uuid;
  v_existing_amount numeric;
begin
  PERFORM set_config('delwaqty.ledger_write', 'on', true);
  -- 601 (H4): _wallet_credit is internal-only. It runs only inside a trusted
  -- caller (cancel / refund review) that sets the
  -- delwaqty.wallet_credit_internal flag for its own transaction. A direct
  -- RPC call cannot set that flag (PostgREST runs one statement per
  -- transaction), so a future grant regression can no longer mint money.
  -- NOTE: current_user cannot be used as the gate: this function is
  -- SECURITY DEFINER, so current_user is always the function owner.
  IF current_setting('delwaqty.wallet_credit_internal', true) IS DISTINCT FROM 'on' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN_INTERNAL_ONLY');
  END IF;
  if p_user_id is null then return jsonb_build_object('ok', false, 'code', 'INVALID_USER'); end if;
  if p_amount is null or p_amount <= 0 then return jsonb_build_object('ok', false, 'code', 'INVALID_AMOUNT'); end if;
  -- 1166: a credit that cannot name what it is crediting cannot be deduplicated
  -- later. The ledger key is (wallet, reference_type, reference_id); with a
  -- NULL in it the unique index does not see the row and the lookup below does
  -- not either, so every call would credit again. Refuse before anything is
  -- written, and say which field was missing.
  if p_reference_type is null or char_length(btrim(p_reference_type)) = 0 then
    return jsonb_build_object('ok', false, 'code', 'REFERENCE_REQUIRED', 'field', 'reference_type');
  end if;
  if p_reference_id is null then
    return jsonb_build_object('ok', false, 'code', 'REFERENCE_REQUIRED', 'field', 'reference_id');
  end if;
  v_wallet_id := public._ensure_wallet(p_user_id);
  select balance into v_balance from public.wallets where id = v_wallet_id for update;
  v_balance := coalesce(v_balance, 0);
  -- 601 (H4/M4): the same (wallet, reference) must never credit twice. The
  -- reference_type is part of the key: a cancel refund ('refund') and a
  -- delay apology ('delay_apology') for the same order are different money
  -- and must both be able to credit. Checked under the wallet row lock,
  -- like 558/559 do; the partial unique index below is the DB backstop.
  -- 1166: the "reference_id IS NOT NULL" wrapper this block used to carry is
  -- gone - a NULL reference is refused above, so it cannot reach here.
  SELECT id, amount INTO v_existing_id, v_existing_amount
    FROM public.wallet_transactions
   WHERE wallet_id = v_wallet_id AND type = 'credit'
     AND reference_type IS NOT DISTINCT FROM p_reference_type
     AND reference_id = p_reference_id
   LIMIT 1;
  IF v_existing_id IS NOT NULL THEN
    IF v_existing_amount IS DISTINCT FROM p_amount THEN
      RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
    END IF;
    RETURN jsonb_build_object('ok', true, 'code', 'OK', 'duplicate', true,
      'wallet_id', v_wallet_id, 'new_balance', v_balance, 'transaction_id', v_existing_id);
  END IF;
  v_after := v_balance + p_amount;
  -- 1166: a unique violation here is a conflict, not a crash. The lookup above
  -- answers the ordinary case, but the DB backstops are wider than that lookup:
  -- 601's index keys (wallet_id, type, reference_type, reference_id) and 558's
  -- keys (user_id, type, reference_id) with no reference_type at all, so a
  -- second credit for the same reference_id collides there whatever its type.
  -- Either way a caller gets ok:false with a code instead of a Postgres error
  -- escaping a money function. The update and the insert share one sub-block so
  -- a refused insert cannot leave the balance moved.
  BEGIN
    update public.wallets set balance = v_after, updated_at = now() where id = v_wallet_id;
    -- 610 M4: the ledger row carries user_id, so 558's (user_id, type,
    -- reference_id) index covers it. This line is 610's and is carried forward
    -- unchanged; the precondition refuses to apply without it.
    insert into public.wallet_transactions (wallet_id, user_id, type, amount, reference_type, reference_id, description, balance_after) -- 610 M4
    values (v_wallet_id, p_user_id, 'credit', p_amount, p_reference_type, p_reference_id, p_description, v_after)
    returning id into v_tx_id;
  EXCEPTION WHEN unique_violation THEN
    RETURN jsonb_build_object('ok', false, 'code', 'IDEMPOTENCY_CONFLICT');
  END;
  return jsonb_build_object('ok', true, 'code', 'OK', 'wallet_id', v_wallet_id, 'new_balance', v_after, 'transaction_id', v_tx_id);
end;
$function$
;

-- ── restore the grants the drop removed (601 left: postgres + service_role) ─
REVOKE ALL ON FUNCTION public._wallet_credit(uuid, numeric, text, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._wallet_credit(uuid, numeric, text, text, uuid) TO postgres;
GRANT EXECUTE ON FUNCTION public._wallet_credit(uuid, numeric, text, text, uuid) TO service_role;

DO $owner$
DECLARE v_owner text;
BEGIN
  SELECT owner INTO v_owner FROM _1166_wallet_credit_before;
  IF v_owner IS NOT NULL AND v_owner <> current_user THEN
    EXECUTE format('ALTER FUNCTION public._wallet_credit(uuid,numeric,text,text,uuid) OWNER TO %I', v_owner);
  END IF;
END $owner$;

-- ── postcheck: the shape this migration exists to create ───────────────────
DO $post$
DECLARE
  v_oid oid;
  v_def text;
  v_has_defaults boolean;
BEGIN
  v_oid := to_regprocedure('public._wallet_credit(uuid,numeric,text,text,uuid)');
  v_def := pg_get_functiondef(v_oid);
  IF position('REFERENCE_REQUIRED' in v_def) = 0 THEN
    RAISE EXCEPTION '1166 postcheck: the REFERENCE_REQUIRED refusal is not in the body';
  END IF;
  IF position('p_reference_id IS NOT NULL' in v_def) > 0 THEN
    RAISE EXCEPTION '1166 postcheck: the old "reference_id IS NOT NULL" wrapper survived';
  END IF;
  IF position('-- 610 M4' in v_def) = 0 OR position('user_id' in v_def) = 0 THEN
    RAISE EXCEPTION '1166 postcheck: 610''s user_id patch did not survive the rewrite';
  END IF;
  -- A money function must answer, not raise: a unique violation from either
  -- credit index is a conflict the caller can read.
  IF position('EXCEPTION WHEN unique_violation' in v_def) = 0 THEN
    RAISE EXCEPTION '1166 postcheck: the unique-violation catch is gone, so a refused credit raises instead of answering';
  END IF;
  SELECT proargdefaults IS NOT NULL INTO v_has_defaults FROM pg_proc WHERE oid = v_oid;
  IF v_has_defaults THEN
    RAISE EXCEPTION '1166 postcheck: _wallet_credit still declares parameter defaults';
  END IF;
  IF NOT has_function_privilege('postgres', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1166 postcheck: postgres lost EXECUTE on _wallet_credit';
  END IF;
  IF has_function_privilege('authenticated', v_oid, 'EXECUTE')
     OR has_function_privilege('anon', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION '1166 postcheck: an API role can execute _wallet_credit';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM unnest((SELECT proconfig FROM pg_proc WHERE oid = v_oid)) c
                  WHERE c LIKE 'search_path=%pg_temp%') THEN
    RAISE EXCEPTION '1166 postcheck: _wallet_credit lost its pg_temp search_path (840''s hardening)';
  END IF;
  IF (SELECT owner FROM _1166_wallet_credit_before) IS NOT NULL
     AND (SELECT pg_get_userbyid(proowner) FROM pg_proc WHERE oid = v_oid)
         <> (SELECT owner FROM _1166_wallet_credit_before) THEN
    RAISE EXCEPTION '1166 postcheck: the owner changed across the drop';
  END IF;
END $post$;

DROP TABLE _1166_wallet_credit_before;
