-- Rollback for 927: the obligation dispute decision door and its queue.
--
-- What this removes: admin_resolve_obligation_dispute, admin_disputed_obligations
-- and the disputed_at and dispute_decided_at columns. What it restores:
-- dispute_obligation's baseline body (000_baseline:8167), which stamps neither.
--
-- What it loses, said plainly: disputed_at and dispute_decided_at on every row.
-- They are timestamps this file introduced and nothing else reads them once the
-- columns are gone, so the history of how long a dispute waited, and of which
-- debts have had their hearing, goes with it. The decisions themselves do
-- not: a debt that was refused is an 'open' row with its audit row in
-- audit_log, and a debt that was waived is 'waived'. Neither is undone here.
--
-- It deliberately does not undo a decision. Rolling back the door does not
-- re-dispute anything, and it does not put a refused debt back into the freeze
-- this file exists to end.
--
-- No top-level BEGIN/COMMIT (migration_txn_lint).

DROP FUNCTION IF EXISTS public.admin_disputed_obligations();
DROP FUNCTION IF EXISTS public.admin_resolve_obligation_dispute(uuid, boolean, text);

CREATE OR REPLACE FUNCTION public.dispute_obligation(p_obligation_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ob public.driver_obligations%ROWTYPE;
BEGIN
  SELECT * INTO v_ob FROM public.driver_obligations WHERE id = p_obligation_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'code', 'NOT_FOUND');
  END IF;
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.drivers d WHERE d.id = v_ob.driver_id AND d.user_id = auth.uid()
  ) THEN
    RETURN jsonb_build_object('ok', false, 'code', 'FORBIDDEN');
  END IF;
  IF v_ob.status <> 'open' THEN
    RETURN jsonb_build_object('ok', false, 'code', 'INVALID_STATE');
  END IF;
  UPDATE public.driver_obligations
     SET status = 'disputed', dispute_reason = p_reason, updated_at = now()
   WHERE id = p_obligation_id;
  RETURN jsonb_build_object('ok', true);
END;
$function$;

ALTER TABLE public.driver_obligations DROP COLUMN IF EXISTS dispute_decided_at;
ALTER TABLE public.driver_obligations DROP COLUMN IF EXISTS disputed_at;
