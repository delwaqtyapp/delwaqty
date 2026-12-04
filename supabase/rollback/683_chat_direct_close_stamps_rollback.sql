-- Rollback for 683: chat_rooms_fixup_update goes back to the pinned live
-- 521 pre-image, so a direct-update close again leaves the room 'assigned'
-- with no close time (the pre-683 behaviour, restored deliberately).
--
-- Both directions are pinned: the body being replaced must be the 683 body
-- (md5 2ac9dbac5241de893c6408c79cb8bb4f), and the restored body must hash back
-- to the live pre-image md5 ced7f493387fc49529a33a1d4ede33f5 (length 596).
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback$
DECLARE
  v_oid oid := 'public.chat_rooms_fixup_update()'::regprocedure;
  v_src text;
  c_683_md5 constant text := '2ac9dbac5241de893c6408c79cb8bb4f';
  c_pre_md5 constant text := 'ced7f493387fc49529a33a1d4ede33f5';
  v_old text := $fn$CREATE OR REPLACE FUNCTION public.chat_rooms_fixup_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $body$
BEGIN
  IF current_user IS DISTINCT FROM session_user THEN
    RETURN NEW;
  END IF;
  -- Server-origin (cron / service role, no JWT user) is trusted, like complaints_fixup_insert.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  IF NOT public.is_admin() THEN
    NEW.priority := OLD.priority;
    NEW.status := OLD.status;
    NEW.assigned_admin_id := OLD.assigned_admin_id;
    NEW.assigned_at := OLD.assigned_at;
    NEW.escalated_at := OLD.escalated_at;
    NEW.escalated_from_admin_id := OLD.escalated_from_admin_id;
    NEW.closed_at := OLD.closed_at;
  END IF;
  RETURN NEW;
END;
$body$;$fn$;
BEGIN
  IF to_regprocedure('public.chat_rooms_fixup_update()') IS NULL THEN
    RAISE NOTICE '683 rollback: chat_rooms_fixup_update is missing; nothing to do';
    RETURN;
  END IF;
  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);
  IF md5(v_src) = c_pre_md5 THEN
    RAISE NOTICE '683 rollback: already rolled back';
    RETURN;
  END IF;
  IF md5(v_src) <> c_683_md5 THEN
    RAISE EXCEPTION '683 rollback: the installed body (md5 %) is not the 683 body (%); review by hand',
      md5(v_src), c_683_md5;
  END IF;

  EXECUTE v_old;

  v_src := (SELECT prosrc FROM pg_proc WHERE oid = v_oid);
  IF md5(v_src) <> c_pre_md5 OR length(v_src) <> 596 THEN
    RAISE EXCEPTION '683 rollback: the restored body (md5 %, length %) is not the pinned pre-image (% / 596)',
      md5(v_src), length(v_src), c_pre_md5;
  END IF;
END
$rollback$;
