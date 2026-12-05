-- 773 — a cancelled order closes its order chats at once.
--
-- The close policy itself was already right: _order_chat_close_reason
-- returns 'order_cancelled' for a cancelled order. But nothing applied it
-- except order_chat_open* (only when someone reopens the chat) and the
-- order-chats-close-due sweep, which pg_cron runs every 15 minutes. So a
-- cancelled order's room sat there with status = 'open' — in the admin
-- queue, in counts, and forever if that cron job was never scheduled (the
-- same class as the unscheduled driver-wallet sweep 749 had to fix).
--
-- The cancel path has one choke point, _finalize_order_cancel (every
-- cancel: customer, merchant, admin, redispatch give-up). Closing the
-- rooms there removes the cron dependency for the most common terminal
-- state and leaves the sweep for the time-based expiry it is really for.
--
-- No top-level BEGIN/COMMIT.

DO $p_chat$
DECLARE
  v_def text;
  v_new text;
  v_a constant text := $q$  -- 196: release the driver and close open offers on every ride of the order.$q$;
  v_r constant text := $q$  -- 773: a cancelled order has no order chat left to keep open. Close
  -- every room for it here, with the same reason the 15-minute sweep would
  -- use, so the room's status does not depend on pg_cron at all.
  DECLARE
    r record;
  BEGIN
    FOR r IN SELECT id FROM public.chat_rooms
              WHERE room_type = 'order' AND order_id = p_order_id
                AND (is_active OR status <> 'closed')
              ORDER BY created_at
    LOOP
      PERFORM public._order_chat_close_now(r.id, 'order_cancelled', NULL);
    END LOOP;
  END;

  -- 196: release the driver and close open offers on every ride of the order.$q$;
BEGIN
  v_def := pg_get_functiondef('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure);
  IF position('773: a cancelled order has no order chat' in v_def) > 0 THEN
    RAISE NOTICE '773: _finalize_order_cancel already closes the order chats';
    RETURN;
  END IF;
  IF to_regprocedure('public._order_chat_close_now(uuid,text,uuid)') IS NULL THEN
    RAISE EXCEPTION '773: _order_chat_close_now is missing (521 not applied)';
  END IF;
  IF (length(v_def) - length(replace(v_def, v_a, ''))) / length(v_a) <> 1 THEN
    RAISE EXCEPTION '773: _finalize_order_cancel anchor (196 comment) not found exactly once — review by hand';
  END IF;
  v_new := replace(v_def, v_a, v_r);
  EXECUTE v_new;
END
$p_chat$;

DO $post$
DECLARE v_def text;
BEGIN
  v_def := pg_get_functiondef('public._finalize_order_cancel(uuid,text,text,boolean,boolean,boolean,text)'::regprocedure);
  IF position('773: a cancelled order has no order chat' in v_def) = 0 THEN
    RAISE EXCEPTION '773 postcheck: the chat close did not land in _finalize_order_cancel';
  END IF;
END
$post$;

-- ─── the reason the trigger writes must be one the table accepts ──────────
-- chat_rooms_closed_reason_check (521) listed only the six reasons the order
-- paths wrote. The invariant below stamps a reason on every close, including
-- the paths that never record one: close_support_chat (baseline), 519's order
-- close, 520, and 706 with a NULL reason. Without this line the constraint
-- rejects those closes outright, so a support room would not close at all and
-- a working path would turn into a failure. 'room_closed' says exactly what
-- happened: closed, no reason recorded. Every existing value is kept.
ALTER TABLE public.chat_rooms DROP CONSTRAINT IF EXISTS chat_rooms_closed_reason_check;
ALTER TABLE public.chat_rooms ADD CONSTRAINT chat_rooms_closed_reason_check
  CHECK (closed_reason IS NULL OR closed_reason IN
         ('merchant', 'driver', 'admin', 'delivered_and_rated', 'auto_no_rating',
          'order_cancelled', 'room_closed'));

DO $post_reason$
BEGIN
  IF position('room_closed' in pg_get_constraintdef((
        SELECT oid FROM pg_constraint
         WHERE conname = 'chat_rooms_closed_reason_check'
           AND conrelid = 'public.chat_rooms'::regclass))) = 0 THEN
    RAISE EXCEPTION '773 postcheck: the close-reason constraint still rejects room_closed';
  END IF;
END
$post_reason$;

-- ─── the invariant behind the repro: an inactive room is a closed room ───
-- The close RPC (order_chat_close, 706) does call _order_chat_close_now and
-- does persist status = 'closed', so a close through it is already whole.
-- The room that stays 'open' is one closed by a path that only flips
-- is_active: sends are then refused (chat_ensure_room_active and
-- _order_chat_close_reason both read is_active) while status, closed_at and
-- closed_reason still say open, which is what the admin queue and every
-- count read. Rather than chase each caller, the database now refuses to
-- hold that half-state: is_active = false implies status = 'closed' with
-- the closer's reason stamped, whichever path did it.
--
-- Named with a zz_ prefix so it runs AFTER chat_rooms_guard_order_cols: the
-- guard still blocks a client's direct UPDATE from closing an order room at
-- all, and this only completes closes that a server path is allowed to make.
CREATE OR REPLACE FUNCTION public._chat_rooms_close_on_inactive()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
 SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  v_closed_at timestamptz;
  v_closed_by uuid;
  v_reason text;
BEGIN
  IF NEW.is_active IS NOT FALSE THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'UPDATE' THEN
    v_closed_at := COALESCE(NEW.closed_at, OLD.closed_at, now());
    v_closed_by := COALESCE(NEW.closed_by, OLD.closed_by);
    v_reason := COALESCE(NEW.closed_reason, OLD.closed_reason, 'room_closed');
  ELSE
    v_closed_at := COALESCE(NEW.closed_at, now());
    v_closed_by := NEW.closed_by;
    v_reason := COALESCE(NEW.closed_reason, 'room_closed');
  END IF;
  IF NEW.status IS DISTINCT FROM 'closed' THEN
    NEW.status := 'closed';
  END IF;
  NEW.closed_at := v_closed_at;
  NEW.closed_by := COALESCE(v_closed_by, auth.uid());
  NEW.closed_reason := v_reason;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._chat_rooms_close_on_inactive() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS chat_rooms_zz_close_on_inactive ON public.chat_rooms;
CREATE TRIGGER chat_rooms_zz_close_on_inactive
  BEFORE INSERT OR UPDATE ON public.chat_rooms
  FOR EACH ROW EXECUTE FUNCTION public._chat_rooms_close_on_inactive();

-- ─── rooms already in the half-state are repaired once, here ──────────────
-- The trigger only runs on writes, so every room that is already inactive with
-- a status that still says open would keep it: admin reads show it as open and
-- sends to it are refused. This closes them with the trigger's own values, so
-- the row and the queue agree from the moment the migration lands. A reason
-- already stored is kept (the trigger COALESCEs it).
DO $backfill$
DECLARE v_n int;
BEGIN
  UPDATE public.chat_rooms
     SET status = 'closed'
   WHERE is_active IS FALSE
     AND status IS DISTINCT FROM 'closed';
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RAISE NOTICE '773: closed % room(s) that were inactive but still open', v_n;
END
$backfill$;

DO $post2$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
     WHERE tgrelid = 'public.chat_rooms'::regclass
       AND tgname = 'chat_rooms_zz_close_on_inactive'
       AND NOT tgisinternal AND tgenabled = 'O') THEN
    RAISE EXCEPTION '773 postcheck: the inactive-implies-closed trigger is missing';
  END IF;
END
$post2$;
