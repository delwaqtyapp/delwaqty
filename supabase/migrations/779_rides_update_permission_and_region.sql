-- 779: the admin rides UPDATE policy gets a permission gate and follows the
-- ride's own region instead of the rider's saved preference.
--
-- Pre-image (358:64-68, the last writer):
--   CREATE POLICY "Admins can update any ride" ON public.rides
--     FOR UPDATE TO authenticated
--     USING (public._admin_write_scope(public._member_region_id(rider_id)))
--     WITH CHECK (public._admin_write_scope(public._member_region_id(rider_id)));
--
-- Two defects in that body:
--   1. No permission code. Every active admin whose region covered the RIDER
--      could UPDATE any column of the ride row. The orders twin in the same
--      migration (358:53-56) is admin_has_permission('ORDER_MANAGE') AND
--      _admin_write_scope(...); the rides policy lost that half.
--   2. Wrong region source. The read path for regional admins,
--      rides_select_scoped_admin (589:36-39), resolves the region with
--      _ride_region(id): the ride's own place. The write path resolved the
--      rider's saved region preference instead, so a ride taken by a rider
--      whose preference sits elsewhere was writable by the wrong admin and
--      unwritable by the right one. 665 hit the same mismatch from the RPC
--      side and switched delivery-status to _ride_region.
--
-- New body: admin_has_permission('ORDER_DISPATCH') AND
-- _admin_write_scope(_ride_region(id)). ORDER_DISPATCH is the code the
-- dispatch paths already use for ride assignment (613:126, 632:237), and it is
-- in _valid_permission. The owner and the country level keep passing through
-- the same helpers as before.
--
-- rides is not one of the 13 tables pinned by 471 (cashier_policy_pins), so no
-- re-pin is needed here.
--
-- Re-runnable: the guard accepts the pinned pre-image or this migration's own
-- body and refuses anything else.
-- Rollback: supabase/rollback/779_rides_update_permission_and_region_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $g779$
DECLARE
  v_qual text;
  v_check text;
BEGIN
  IF to_regprocedure('public.admin_has_permission(text,uuid,uuid)') IS NULL
     OR to_regprocedure('public._admin_write_scope(uuid)') IS NULL
     OR to_regprocedure('public._ride_region(uuid)') IS NULL THEN
    RAISE EXCEPTION '779 aborted: a permission helper is missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                  WHERE n.nspname = 'public' AND c.relname = 'rides' AND c.relrowsecurity) THEN
    RAISE EXCEPTION '779 aborted: RLS is off on public.rides';
  END IF;

  SELECT qual, with_check INTO v_qual, v_check FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'rides' AND policyname = 'Admins can update any ride';
  IF NOT FOUND THEN
    RAISE EXCEPTION '779 aborted: the "Admins can update any ride" policy is missing';
  END IF;
  IF coalesce(v_qual, '') NOT LIKE '%_admin_write_scope%' THEN
    RAISE EXCEPTION '779 aborted: the policy is not the 358 body (qual %)', v_qual;
  END IF;
  IF coalesce(v_qual, '') LIKE '%ORDER_DISPATCH%' THEN
    RETURN; -- already applied
  END IF;
  IF coalesce(v_qual, '') NOT LIKE '%_member_region_id%' THEN
    RAISE EXCEPTION '779 aborted: the policy body drifted from both the 358 pre-image and this one (qual %)', v_qual;
  END IF;
END
$g779$;

DROP POLICY IF EXISTS "Admins can update any ride" ON public.rides;
CREATE POLICY "Admins can update any ride" ON public.rides
  FOR UPDATE TO authenticated
  USING (public.admin_has_permission('ORDER_DISPATCH')
         AND public._admin_write_scope(public._ride_region(id)))
  WITH CHECK (public.admin_has_permission('ORDER_DISPATCH')
         AND public._admin_write_scope(public._ride_region(id)));

DO $p779$
DECLARE
  v_qual text;
  v_check text;
BEGIN
  SELECT qual, with_check INTO v_qual, v_check FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'rides' AND policyname = 'Admins can update any ride';
  IF NOT FOUND THEN
    RAISE EXCEPTION '779 postcheck: the policy is missing';
  END IF;
  IF coalesce(v_qual, '') NOT LIKE '%ORDER_DISPATCH%'
     OR coalesce(v_check, '') NOT LIKE '%ORDER_DISPATCH%' THEN
    RAISE EXCEPTION '779 postcheck: the permission gate did not land (using %, check %)', v_qual, v_check;
  END IF;
  IF coalesce(v_qual, '') NOT LIKE '%_ride_region%'
     OR coalesce(v_check, '') NOT LIKE '%_ride_region%' THEN
    RAISE EXCEPTION '779 postcheck: the region source did not switch to _ride_region (using %, check %)', v_qual, v_check;
  END IF;
  IF coalesce(v_qual, '') LIKE '%_member_region_id%' THEN
    RAISE EXCEPTION '779 postcheck: the rider-preference resolver survived (using %)', v_qual;
  END IF;
END
$p779$;
