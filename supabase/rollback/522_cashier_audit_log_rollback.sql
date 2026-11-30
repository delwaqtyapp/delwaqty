-- Rollback for 522: nothing replaced, only new objects. Drops the audit log and its helpers.
DELETE FROM public.cashier_policy_pins WHERE table_name = 'cashier_audit_log';
DROP FUNCTION IF EXISTS public.cashier_audit_list(uuid, bigint, integer, uuid, text);
DROP FUNCTION IF EXISTS public._cashier_audit(public.cashier_actor_t, text, text, text, jsonb);
DROP TABLE IF EXISTS public.cashier_audit_log;
DROP FUNCTION IF EXISTS public._cashier_audit_append_only();
