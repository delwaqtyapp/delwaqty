-- Rollback for 1281: drop the setter and put 1190's registry row back exactly as it seeded it.
--
-- PROVEN IS NOT THE SAME AS SAFE, the same way 1278's and 1279's rollbacks say it. This rollback returns
-- CUSTOMER_INACTIVE to a refusal with no way back: a shop that deactivates a customer has no RPC to
-- reactivate them, which is the defect 1281 exists to close. A rollback of 1281 is a decision about the
-- till's ability to recover a customer, not a routine one.
--
-- No BEGIN;/COMMIT; in this file: the runner applies a rollback inside one transaction with
-- ON_ERROR_STOP set.

DROP FUNCTION IF EXISTS public.pos_customer_set_active(uuid, uuid, boolean);

UPDATE public.cashier_refusal_clearing
   SET clears_with = 'NOT CLEARABLE at the till: nothing in this schema reactivates a POS customer',
       clears_with_rpc = NULL,
       note = 'pos_customers.is_active is read by four functions and updated by none, so this state cannot be cleared through any RPC and cannot be set through one either.'
 WHERE code = 'CUSTOMER_INACTIVE' AND entry = 'pos_create_sale';

DO $rb$
DECLARE
  v_row record;
BEGIN
  IF to_regprocedure('public.pos_customer_set_active(uuid,uuid,boolean)') IS NOT NULL THEN
    RAISE EXCEPTION '1281 rollback: pos_customer_set_active still exists';
  END IF;
  SELECT * INTO v_row FROM public.cashier_refusal_clearing
   WHERE code = 'CUSTOMER_INACTIVE' AND entry = 'pos_create_sale';
  IF v_row.clears_with_rpc IS NOT NULL THEN
    RAISE EXCEPTION '1281 rollback: the registry row still names an RPC (%)', v_row.clears_with_rpc;
  END IF;
  IF v_row.clears_with NOT LIKE 'NOT CLEARABLE%' THEN
    RAISE EXCEPTION '1281 rollback: the registry row does not say NOT CLEARABLE again';
  END IF;
  RAISE NOTICE '1281 rollback: the setter is gone and the registry row says NOT CLEARABLE again';
END
$rb$;
