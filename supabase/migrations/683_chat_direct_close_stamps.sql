-- 683: a direct-update close leaves the same consistent state as the admin close (R4-08).
--
-- R4-08 (medium, live 2026-12-04): a merchant closed his support room by
-- direct update (is_active=false) and the room then read is_active=false
-- but status='assigned', closed_at NULL, still assigned to an admin — while
-- the admin close (close_support_chat) stamps status='closed' + closed_at.
-- Any report or screen that reads the room status saw a closed room as
-- still assigned. Root cause: chat_rooms_fixup_update (521) freezes status,
-- closed_at and the assignment for non-admins, so a direct close could never
-- record its own evidence. The client path that does this is the app's
-- closeRoom (support rooms): a direct UPDATE setting is_active=false and
-- auto_delete_at — no status, no close time, no unassign.
--
-- Fix: the trigger now stamps the close itself. When a direct update closes
-- the room (true -> false), it sets status='closed',
-- closed_at=COALESCE(old, now()), and clears the assignment — for every
-- caller, admin included, matching close_support_chat. Outside a close
-- transition the old freezes stand (a non-admin still cannot fake a status,
-- a close time, or an assignment). Order rooms are unaffected in production:
-- _chat_rooms_guard_order_cols runs after this trigger and re-freezes the
-- close columns for non-admin order rooms, so their close stays RPC-only
-- (order_chat_close / close_support_chat).
--
-- Pre-image pinned: the live 521 body of chat_rooms_fixup_update, md5
-- ced7f493387fc49529a33a1d4ede33f5, length 596, computed from the 521 file
-- text. It was NOT read back from live prod by this author (no DB access on
-- this track); the gate below aborts on any drift and the security reviewer
-- must confirm the pin against prod before applying, as with 674/675.
-- NOTE: sibling PR #522 (681) rewrites this same function (reopen freeze).
-- Whichever of 681/683 merges second must re-anchor: the later migration's
-- pre-image pin and body have to be rebuilt on the merged function. This
-- file is written against the pre-681 body on purpose so it applies cleanly
-- if it lands first.
-- Re-runnable. No top-level BEGIN/COMMIT.

DO $a0$
BEGIN
  IF md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure))
       <> 'ced7f493387fc49529a33a1d4ede33f5'
     AND position('683:' in (SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure)) = 0 THEN
    RAISE EXCEPTION '683 A0: chat_rooms_fixup_update changed since review (md5 %)',
      md5((SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure));
  END IF;
END
$a0$;

CREATE OR REPLACE FUNCTION public.chat_rooms_fixup_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user IS DISTINCT FROM session_user THEN
    RETURN NEW;
  END IF;
  -- Server-origin (cron / service role, no JWT user) is trusted, like complaints_fixup_insert.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  -- 683: a direct-update close stamps the same consistent state as the
  -- admin close: closed + close time + unassigned.
  IF OLD.is_active AND NOT NEW.is_active THEN
    NEW.status := 'closed';
    NEW.closed_at := COALESCE(OLD.closed_at, now());
    NEW.assigned_admin_id := NULL;
    NEW.assigned_at := NULL;
  END IF;
  IF NOT public.is_admin() THEN
    NEW.priority := OLD.priority;
    NEW.escalated_at := OLD.escalated_at;
    NEW.escalated_from_admin_id := OLD.escalated_from_admin_id;
    -- Outside a close transition the close evidence stays frozen: a
    -- non-admin cannot fake a status, a close time, or an assignment.
    IF NOT (OLD.is_active AND NOT NEW.is_active) THEN
      NEW.status := OLD.status;
      NEW.closed_at := OLD.closed_at;
      NEW.assigned_admin_id := OLD.assigned_admin_id;
      NEW.assigned_at := OLD.assigned_at;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

DO $post683$
BEGIN
  ASSERT position('683:' in (
    SELECT prosrc FROM pg_proc WHERE oid = 'public.chat_rooms_fixup_update()'::regprocedure
  )) > 0, '683: chat_rooms_fixup_update is not the 683 body';
  ASSERT EXISTS (
    SELECT 1 FROM pg_trigger
     WHERE tgname = 'chat_rooms_fixup_update'
       AND tgrelid = 'public.chat_rooms'::regclass
       AND NOT tgisinternal
  ), '683: chat_rooms_fixup_update trigger is missing';
END
$post683$;
