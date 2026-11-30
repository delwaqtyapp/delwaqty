-- 546: complaint delete removes the notifications it created (owner direction 2026-12-01).
-- Verified live on prod (read-only): complaints policies already let an in-scope admin delete
-- (owner and country admins cover NULL-complainant rows by design of _admin_write_scope; regional
-- admins correctly do not). Notifications about a complaint carry only data.entity_type='complaint'
-- and data.entity_id (no foreign key), so deleting a complaint left them behind with a dead
-- deep link. Fix: AFTER DELETE trigger removes them in the same transaction, whatever path deleted
-- the complaint; plus a one-time sweep of orphans. No policy, scope or status-set change here.

CREATE OR REPLACE FUNCTION public.complaints_delete_notifications()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  DELETE FROM public.notifications n
   WHERE n.data->>'entity_type' = 'complaint'
     AND n.data->>'entity_id' = OLD.id::text;
  RETURN NULL;
END;
$fn$;

REVOKE ALL ON FUNCTION public.complaints_delete_notifications() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS complaints_delete_notifications ON public.complaints;
CREATE TRIGGER complaints_delete_notifications
  AFTER DELETE ON public.complaints
  FOR EACH ROW EXECUTE FUNCTION public.complaints_delete_notifications();

-- One-time sweep: notifications about complaints that no longer exist.
DELETE FROM public.notifications n
 WHERE n.data->>'entity_type' = 'complaint'
   AND NOT EXISTS (SELECT 1 FROM public.complaints c WHERE c.id::text = n.data->>'entity_id');
