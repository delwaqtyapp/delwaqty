-- 1035: admin_set_merchant_status, the only way an admin can change a merchant's
-- status. Numbered 1035, not 1017: master's high-water is 1023
-- (1023_admin_payout_caps.sql, from #1104 at 081bacd3), and 1024 through 1034 are
-- already carried by open branches - two different branches claim 1024 - so the
-- first number above every branch's claim is the only one that cannot collide at
-- merge time.
--
-- WHY THE CLIENT CANNOT DO THIS ITSELF, which is the whole reason this function
-- exists and the reason it must not be deleted as redundant later:
--
-- The admin screen used to write public.merchants directly. Two row-security
-- facts make that a dead end, both from PostgreSQL's CREATE POLICY notes:
--
--   * The only SELECT policy on public.merchants is 367:76,
--     USING (status = 'active' OR public.is_merchant_owner(id)). There is no
--     admin SELECT policy on that table.
--   * "A SELECT policy ... will apply to SELECT queries and whenever SELECT
--     permissions are required on the relation", and an UPDATE that reads
--     columns (its WHERE clause does) needs the row to be visible through a
--     SELECT policy. So an admin can only update a merchant whose CURRENT
--     status is 'active'. A pending merchant is invisible, so the update
--     matches zero rows and PostgREST answers 204 with no error: the admin is
--     told nothing and nothing happens.
--   * A RETURNING clause would not fix it: the updated row must satisfy the
--     SELECT policy too, and an error is thrown otherwise, which aborts the
--     statement. So asking for the row back turns every transition to a
--     non-active status into a hard failure. Both halves were measured on
--     2026-12-07; the client patch that added .select('id') was withdrawn for
--     exactly this reason.
--
-- Net effect before this function: pending -> active was impossible from the
-- app, and active -> suspended or pending worked once and then made the row
-- invisible and unwritable for admins, so it could never be undone.

-- Suspension, separately, and this function is what makes it reversible again:
-- because it runs as the owner, its UPDATE and its RETURNING are not filtered by
-- the SELECT policy, so active -> suspended and suspended -> active both land.
-- What it does NOT do is widen the SELECT policy, and the difference matters: an
-- admin still cannot SELECT a suspended merchant row directly. Nothing in the
-- panel needs to. admin_list_merchants (371) is SECURITY DEFINER and returns every
-- status, admin_get_merchants_count (451) is definer too, and the Dart client has
-- no other read of the merchants table at all - this RPC is its only access. A
-- future direct read would hit the same invisible-row trap, so widening the
-- policy is its own decision, not part of this repair.
--
-- This function runs as the owner, so neither policy applies, and it does its
-- own gating explicitly. It RAISEs on every refusal instead of returning a
-- silent no-op.
--
-- GATE, and a note for review: MERCHANT_EDIT plus the row-level permission for
-- the store's region, which is exactly what the RLS UPDATE policy (356:243 as
-- rewritten by 652:118) required, so no admin loses access they had. The
-- permission catalogue also carries MERCHANT_APPROVE and MERCHANT_SUSPEND
-- (000_baseline:3397) and this function does not consult them: a permission that
-- gates nothing is a permission nobody can rely on, and turning these two into
-- real gates would narrow who can do this today. That change has to arrive
-- together with the role assignment that keeps the current admins working, and
-- it is a separate decision from this repair.
--
-- Scope: the status column only. is_open is left alone; 690 already refuses a
-- POS sale at a suspended or rejected merchant, so the store cannot keep
-- selling on status alone.
--
-- Rollback: supabase/rollback/1035_admin_set_merchant_status_rollback.sql

CREATE OR REPLACE FUNCTION public.admin_set_merchant_status(
  p_merchant_id uuid,
  p_status text,
  p_reason text DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old public.merchants%ROWTYPE;
  v_new public.merchants%ROWTYPE;
  v_reason text := NULLIF(btrim(p_reason), '');
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Not authenticated' USING ERRCODE = '28000';
  END IF;
  IF NOT public.admin_has_permission('MERCHANT_EDIT') THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;
  -- The whitelist is the check constraint's list (000_baseline:317). A value
  -- outside it would fail the constraint with a 23514 the caller cannot read,
  -- and 'verified' is the value the admin menu used to send.
  IF p_status IS NULL OR p_status NOT IN ('pending', 'active', 'suspended', 'rejected') THEN
    RAISE EXCEPTION 'Invalid merchant status: %', COALESCE(p_status, '(null)');
  END IF;

  SELECT * INTO v_old FROM public.merchants WHERE id = p_merchant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Merchant not found';
  END IF;
  IF NOT (public._admin_write_scope(public._merchant_region_id(p_merchant_id))
          AND public.admin_has_row_permission('MERCHANT_EDIT', public._merchant_region_id(p_merchant_id))) THEN
    RAISE EXCEPTION 'Outside authorized region';
  END IF;

  IF v_old.status IS NOT DISTINCT FROM p_status THEN
    RETURN jsonb_build_object('merchant_id', p_merchant_id, 'status', v_old.status, 'changed', false);
  END IF;

  -- Runs as the owner, so the RETURNING row comes back whatever the new status
  -- is. That is the difference from the client-side update this replaces.
  UPDATE public.merchants
     SET status = p_status,
         updated_at = now()
   WHERE id = p_merchant_id
   RETURNING * INTO v_new;

  PERFORM public.log_admin_action(
    'MERCHANT_STATUS_UPDATE', 'merchants', p_merchant_id::text,
    jsonb_build_object('status', v_old.status),
    jsonb_build_object('status', v_new.status),
    v_reason, NULL);

  RETURN jsonb_build_object('merchant_id', p_merchant_id, 'status', v_new.status, 'changed', true);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_set_merchant_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_merchant_status(uuid, text, text) TO authenticated, service_role;

DO $v_nnnn$
BEGIN
  IF to_regprocedure('public.admin_set_merchant_status(uuid,text,text)') IS NULL THEN
    RAISE EXCEPTION '1035 abort: the function was not created';
  END IF;
  IF has_function_privilege('anon', 'public.admin_set_merchant_status(uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1035 abort: anon can execute it';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.admin_set_merchant_status(uuid,text,text)', 'EXECUTE') THEN
    RAISE EXCEPTION '1035 abort: authenticated cannot execute it';
  END IF;
END
$v_nnnn$;
