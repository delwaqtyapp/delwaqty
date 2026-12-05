-- Rollback for 779: the admin rides UPDATE policy goes back to the 358 body.
--
-- That re-opens both defects on purpose: any active admin whose region covers
-- the RIDER can write the ride row with no permission code, and the region
-- source is the rider's saved preference rather than the ride's own place.
-- Use it only to get out of a broken forward apply.
--
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).
-- To go forward again, re-apply supabase/migrations/779_rides_update_permission_and_region.sql.

DROP POLICY IF EXISTS "Admins can update any ride" ON public.rides;
CREATE POLICY "Admins can update any ride" ON public.rides
  FOR UPDATE TO authenticated
  USING (public._admin_write_scope(public._member_region_id(rider_id)))
  WITH CHECK (public._admin_write_scope(public._member_region_id(rider_id)));
