-- 843_driver_locations_select_drop_dead_admin_arm.sql
--
-- driver_locations_select (last set by 449) lets four readers in: the driver,
-- the owner, the customer or merchant owner of an order that is still being
-- delivered, and `admin_has_permission('DELIVERY_LOCATION_VIEW', NULL)`.
-- DELIVERY_LOCATION_VIEW is not in _valid_permission(), so has_permission()
-- returns false for it before it reads a grant: the fourth arm has never been
-- true for any admin, and no grant can open it.
--
-- This removes that arm and changes nothing else. Admins are not shut out of
-- the table: a separate policy, "driver location read" (362), lets an active
-- admin read a driver's rows when the driver's member region is inside the
-- admin's region assignment (_admin_member_scope), with no permission code at
-- all. That policy is untouched. Who can read driver_locations, before and
-- after:
--   driver (own rows)                          yes -> yes
--   owner                                      yes -> yes
--   customer / merchant owner of a live order  yes -> yes
--   admin whose region covers the driver       yes -> yes  (via 362, grant or not)
--   admin outside the region, or unassigned    no  -> no   (a DELIVERY_LOCATION_VIEW
--                                                          grant never changed this)
--   anyone else                                no  -> no
-- Nobody gains or loses access.
--
-- The admin member drawer gets a captain's last known position from
-- get_member_ops_profile (361), region-scoped behind MEMBER_VIEW_LOCATION. The
-- Dart provider that read driver_locations directly (memberDriverLocationProvider)
-- had no caller and is removed in this PR.
--
-- Guard: refuses to run unless the policy is the 449 shape (dead arm present,
-- the live-order arm present), so a later edit to the policy is not overwritten.

SET lock_timeout = '5s';

DO $guard$
DECLARE
  v_qual text;
BEGIN
  SELECT qual INTO v_qual FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'driver_locations'
     AND policyname = 'driver_locations_select';
  IF v_qual IS NULL THEN
    RAISE EXCEPTION '843 aborted: policy driver_locations_select not found';
  END IF;
  IF position('DELIVERY_LOCATION_VIEW' in v_qual) = 0 THEN
    RAISE EXCEPTION '843 aborted: driver_locations_select no longer carries DELIVERY_LOCATION_VIEW (already changed?)';
  END IF;
  IF position('dispatch_status' in v_qual) = 0 OR position('_is_owner_uid' in v_qual) = 0 THEN
    RAISE EXCEPTION '843 aborted: driver_locations_select is not the 449 shape: %', v_qual;
  END IF;
END $guard$;

ALTER POLICY driver_locations_select ON public.driver_locations
  USING ((driver_id IN (SELECT drivers.id FROM drivers WHERE drivers.user_id = auth.uid()))
         OR public._is_owner_uid(auth.uid())
         OR (EXISTS (SELECT 1 FROM orders o
              WHERE o.driver_id = driver_locations.driver_id
                AND o.dispatch_status = ANY (ARRAY['ASSIGNED'::text, 'ACCEPTED'::text])
                AND o.status <> ALL (ARRAY['delivered'::text, 'cancelled'::text])
                AND (o.user_id = auth.uid()
                     OR public._owns_merchant_row(o.merchant_id)))));
