-- 522: cashier audit log (backlog step 3). Append-only record of who did what in a
-- shop's cashier: staff/device actions, permission changes, voids, price changes.
-- Additive. Nothing calls the writer yet except where later steps wire it in.
--   * cashier_audit_log          append-only (no UPDATE/DELETE/TRUNCATE for anyone via triggers)
--   * _cashier_audit(...)        the only writer; takes the actor from _cashier_actor, never from the client
--   * cashier_audit_list(...)    owner-only paged read (branch managers see their branch)
-- NO top-level BEGIN/COMMIT: the applier owns the transaction.

DO $a0$
BEGIN
  IF to_regclass('public.merchants') IS NULL
     OR to_regtype('public.cashier_actor_t') IS NULL
     OR to_regprocedure('public._cashier_block_client_writes()') IS NULL
     OR to_regprocedure('public._is_merchant_owner_only(uuid)') IS NULL THEN
    RAISE EXCEPTION '522 precondition failed: 471 objects missing';
  END IF;
END
$a0$;

CREATE TABLE IF NOT EXISTS public.cashier_audit_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  merchant_id uuid NOT NULL REFERENCES public.merchants(id) ON DELETE CASCADE,
  branch_id uuid,
  actor_kind text NOT NULL CHECK (actor_kind IN ('owner', 'staff', 'system')),
  actor_user_id uuid,
  staff_id uuid,
  device_id uuid,
  action text NOT NULL CHECK (action ~ '^[a-z][a-z0-9_.]{2,60}$'),
  entity text NOT NULL CHECK (entity ~ '^[a-z][a-z0-9_]{2,40}$'),
  entity_id text CHECK (entity_id IS NULL OR char_length(entity_id) <= 80),
  details jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(details) = 'object' AND length(details::text) <= 4096),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS cashier_audit_log_merchant_idx ON public.cashier_audit_log (merchant_id, id DESC);
CREATE INDEX IF NOT EXISTS cashier_audit_log_entity_idx ON public.cashier_audit_log (merchant_id, entity, entity_id);

ALTER TABLE public.cashier_audit_log ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cashier_audit_log FROM PUBLIC, anon, authenticated;
-- No client grants at all: reads go through cashier_audit_list (definer, scoped).

-- Append-only: refuse UPDATE/DELETE for every role. A merchant delete cascades
-- through the FK, so DELETE is allowed only inside that cascade (pg_trigger_depth > 1).
CREATE OR REPLACE FUNCTION public._cashier_audit_append_only()
 RETURNS trigger LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $f$
BEGIN
  IF TG_OP = 'DELETE' AND pg_trigger_depth() > 1 THEN RETURN OLD; END IF;
  RAISE EXCEPTION 'cashier_audit_log is append-only' USING ERRCODE = '42501';
END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_audit_append_only() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS cashier_audit_log_append_only_trg ON public.cashier_audit_log;
CREATE TRIGGER cashier_audit_log_append_only_trg
  BEFORE UPDATE OR DELETE ON public.cashier_audit_log
  FOR EACH ROW EXECUTE FUNCTION public._cashier_audit_append_only();
DROP TRIGGER IF EXISTS cashier_audit_log_no_truncate_trg ON public.cashier_audit_log;
CREATE TRIGGER cashier_audit_log_no_truncate_trg
  BEFORE TRUNCATE ON public.cashier_audit_log
  FOR EACH STATEMENT EXECUTE FUNCTION public._cashier_audit_append_only();
DROP TRIGGER IF EXISTS cashier_audit_log_a_block_clients_trg ON public.cashier_audit_log;
CREATE TRIGGER cashier_audit_log_a_block_clients_trg
  BEFORE INSERT ON public.cashier_audit_log
  FOR EACH ROW EXECUTE FUNCTION public._cashier_block_client_writes();

-- The only writer. Callers pass the actor row produced by _cashier_actor (so the
-- identity is server-derived). Not callable by clients.
CREATE OR REPLACE FUNCTION public._cashier_audit(
  p_actor public.cashier_actor_t, p_action text, p_entity text,
  p_entity_id text DEFAULT NULL, p_details jsonb DEFAULT '{}'::jsonb)
 RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE v_id bigint;
BEGIN
  IF p_actor.merchant_id IS NULL OR p_actor.actor_kind NOT IN ('owner', 'staff') THEN
    RAISE EXCEPTION 'NOT_ALLOWED' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.cashier_audit_log(merchant_id, branch_id, actor_kind, actor_user_id, staff_id,
                                       device_id, action, entity, entity_id, details)
  VALUES (p_actor.merchant_id, p_actor.branch_id, p_actor.actor_kind, p_actor.user_id, p_actor.staff_id,
          p_actor.device_id, p_action, p_entity, p_entity_id, COALESCE(p_details, '{}'::jsonb))
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$f$;
REVOKE ALL ON FUNCTION public._cashier_audit(public.cashier_actor_t, text, text, text, jsonb) FROM PUBLIC, anon, authenticated;

-- Paged read. Owner sees the whole shop; staff need can_see_reports and see only
-- their branch (all branches when their branch is NULL). Keyset paging by id.
CREATE OR REPLACE FUNCTION public.cashier_audit_list(
  p_merchant_id uuid, p_before_id bigint DEFAULT NULL, p_limit integer DEFAULT 50,
  p_device_id uuid DEFAULT NULL, p_device_secret text DEFAULT NULL)
 RETURNS TABLE(id bigint, created_at timestamptz, actor_kind text, staff_id uuid, device_id uuid,
               branch_id uuid, action text, entity text, entity_id text, details jsonb)
 LANGUAGE plpgsql STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
DECLARE a public.cashier_actor_t;
BEGIN
  a := public._cashier_actor(p_merchant_id, 'can_see_reports', p_device_id, p_device_secret, p_device_id IS NOT NULL);
  RETURN QUERY
    SELECT l.id, l.created_at, l.actor_kind, l.staff_id, l.device_id, l.branch_id,
           l.action, l.entity, l.entity_id, l.details
      FROM public.cashier_audit_log l
     WHERE l.merchant_id = p_merchant_id
       AND (a.branch_id IS NULL OR l.branch_id IS NULL OR l.branch_id = a.branch_id)
       AND (p_before_id IS NULL OR l.id < p_before_id)
     ORDER BY l.id DESC
     LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200);
END;
$f$;
REVOKE ALL ON FUNCTION public.cashier_audit_list(uuid, bigint, integer, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cashier_audit_list(uuid, bigint, integer, uuid, text) TO authenticated;

-- Pin the new table's access surface like the other cashier tables (E3).
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('cashier_audit_log', public._cashier_policy_set_md5('cashier_audit_log'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
