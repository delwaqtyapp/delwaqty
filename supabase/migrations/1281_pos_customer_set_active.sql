-- 1281: a POS customer can be deactivated and reactivated, and CUSTOMER_INACTIVE stops being a dead end.
--
-- 1190 says it plainly in its own registry row for CUSTOMER_INACTIVE: "pos_customers.is_active is read by
-- four functions and updated by none, so this state cannot be cleared through any RPC and cannot be set
-- through one either", and the row's clears_with says "NOT CLEARABLE at the till". That is a refusal
-- with no way back: 985 and 1000 both refuse a deferred sale when the customer is inactive (985:356 and
-- 1000:216, the same FOR SHARE guard), and nothing in the schema can make that customer active again.
-- A shop that deactivates a customer by any means has, in practice, deleted them.
--
-- What this file adds, and nothing else:
--   1. `pos_customer_set_active(p_merchant_id, p_customer_id, p_active)`, SECURITY DEFINER, search_path
--      pinned, callable by `authenticated` and by nobody else. The door is
--      `_merchant_owner_or_scoped_admin(p_merchant_id)` - the helper 1278 and 1279 route the rest of this
--      lane through - so a merchant owner or a scoped admin can set and clear the flag, a region admin
--      only inside their region, and a customer cannot touch it at all. The row is matched on
--      (id, merchant_id) together, so a customer id from another shop is NOT_FOUND rather than writable.
--   2. The registry row 1190 seeded is updated to name this function, so the till's own table of
--      refusals and the RPC that clears them agree. The constraint
--      `cashier_refusal_clearing_names_a_path` allows either a named RPC or a clears_with beginning
--      "NOT CLEARABLE"; this row now has the first and stops saying the second, because a row that says
--      both is a row a reader has to disbelieve one half of.
--
-- Why the setter does not also un-deactivate in the four readers: the readers are right. An inactive
-- customer is a customer this shop has chosen not to sell to on credit, and the guard is what enforces
-- that. The defect was that the choice could be made in one direction only.
--
-- NOT PROVED IN THIS CUT, and named here so nobody reads a green test as more than it is: the test that
-- ships with this file proves the setter's door, its refusal codes and the registry row, and it proves
-- that the flag it writes is the flag the guard reads. It does NOT drive pos_create_sale to its
-- CUSTOMER_INACTIVE line, because that needs a full sale fixture (an active merchant, a cashier licence,
-- a shift, a priced product and a credit item) and building it is its own job. Until that test exists,
-- the sentence "a deactivated customer can now be reactivated and the sale then goes through" is a claim
-- about two functions agreeing, not a proved end-to-end run. main's rule for this file is the refusal
-- fires first and the setter second; the ordering is the next thing built, not something this file
-- asserts.

BEGIN;

DO $pre$
BEGIN
  IF to_regclass('public.pos_customers') IS NULL THEN
    RAISE EXCEPTION '1281: public.pos_customers is missing';
  END IF;
  IF to_regprocedure('public._merchant_owner_or_scoped_admin(uuid)') IS NULL THEN
    RAISE EXCEPTION '1281: public._merchant_owner_or_scoped_admin(uuid) is missing; refusing to route a write through a helper that is not there';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.cashier_refusal_clearing
                  WHERE code = 'CUSTOMER_INACTIVE' AND entry = 'pos_create_sale') THEN
    RAISE EXCEPTION '1281: 1190''s CUSTOMER_INACTIVE registry row is missing; refusing to update a row that is not there';
  END IF;
END
$pre$;

CREATE OR REPLACE FUNCTION public.pos_customer_set_active(
  p_merchant_id uuid,
  p_customer_id uuid,
  p_active boolean
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_uid uuid := auth.uid();
  v_now boolean;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'UNAUTHENTICATED');
  END IF;
  IF p_active IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'code', 'BAD_ARGUMENT');
  END IF;
  -- The door 1278 and 1279 put on the rest of this lane: owner, or an admin whose scope covers the
  -- merchant's region. A customer is not an owner and is not an admin, so this is also what stops a
  -- customer from reactivating themselves.
  IF NOT public._merchant_owner_or_scoped_admin(p_merchant_id) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;

  UPDATE public.pos_customers c
     SET is_active = p_active,
         updated_at = now()
   WHERE c.id = p_customer_id
     AND c.merchant_id = p_merchant_id
  RETURNING c.is_active INTO v_now;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;

  RETURN jsonb_build_object('ok', true, 'is_active', v_now);
END
$fn$;

REVOKE ALL ON FUNCTION public.pos_customer_set_active(uuid, uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pos_customer_set_active(uuid, uuid, boolean) TO authenticated;

COMMENT ON FUNCTION public.pos_customer_set_active(uuid, uuid, boolean) IS
  'Sets or clears pos_customers.is_active for one customer of one merchant. Owner or a region-scoped admin only. This is the RPC that clears CUSTOMER_INACTIVE; see cashier_refusal_clearing.';

UPDATE public.cashier_refusal_clearing
   SET clears_with = 'Reactivate the customer, then retry',
       clears_with_rpc = 'pos_customer_set_active',
       note = 'pos_customers.is_active is read by four functions; before 1281 it was updated by none, so this refusal had no way back. 1281 adds pos_customer_set_active, callable by the merchant owner or a region-scoped admin.'
 WHERE code = 'CUSTOMER_INACTIVE' AND entry = 'pos_create_sale';

DO $post$
DECLARE
  v_row record;
BEGIN
  IF to_regprocedure('public.pos_customer_set_active(uuid,uuid,boolean)') IS NULL THEN
    RAISE EXCEPTION '1281 postcheck: pos_customer_set_active was not created';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.pos_customer_set_active(uuid,uuid,boolean)'::regprocedure) THEN
    RAISE EXCEPTION '1281 postcheck: pos_customer_set_active is not SECURITY DEFINER';
  END IF;
  IF coalesce((SELECT array_to_string(proconfig, ',') FROM pg_proc WHERE oid = 'public.pos_customer_set_active(uuid,uuid,boolean)'::regprocedure), '') NOT LIKE '%search_path=%' THEN
    RAISE EXCEPTION '1281 postcheck: pos_customer_set_active has no pinned search_path';
  END IF;
  IF has_function_privilege('anon', 'public.pos_customer_set_active(uuid,uuid,boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION '1281 postcheck: anon can execute pos_customer_set_active';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.pos_customer_set_active(uuid,uuid,boolean)', 'EXECUTE') THEN
    RAISE EXCEPTION '1281 postcheck: authenticated cannot execute pos_customer_set_active';
  END IF;

  SELECT * INTO v_row FROM public.cashier_refusal_clearing
   WHERE code = 'CUSTOMER_INACTIVE' AND entry = 'pos_create_sale';
  IF v_row.clears_with_rpc IS DISTINCT FROM 'pos_customer_set_active' THEN
    RAISE EXCEPTION '1281 postcheck: the registry row does not name the setter (clears_with_rpc = %)', coalesce(v_row.clears_with_rpc, 'null');
  END IF;
  IF v_row.clears_with LIKE 'NOT CLEARABLE%' THEN
    RAISE EXCEPTION '1281 postcheck: the registry row still says NOT CLEARABLE while naming an RPC';
  END IF;

  RAISE NOTICE '1281: CUSTOMER_INACTIVE now has a way back, and the registry row names it';
END
$post$;

COMMIT;
