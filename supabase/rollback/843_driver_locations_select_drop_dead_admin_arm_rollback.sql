-- 843_driver_locations_select_drop_dead_admin_arm_rollback.sql
--
-- Puts the 449 policy back, dead DELIVERY_LOCATION_VIEW arm included. The arm
-- is false for every admin in both directions while that code is outside
-- _valid_permission().

SET lock_timeout = '5s';

DO $guard$
DECLARE
  v_qual text;
BEGIN
  SELECT qual INTO v_qual FROM pg_policies
   WHERE schemaname = 'public' AND tablename = 'driver_locations'
     AND policyname = 'driver_locations_select';
  IF v_qual IS NULL OR position('DELIVERY_LOCATION_VIEW' in v_qual) > 0 THEN
    RAISE EXCEPTION '843 rollback aborted: driver_locations_select is not in the 843 state';
  END IF;
END $guard$;

ALTER POLICY driver_locations_select ON public.driver_locations
  USING ((driver_id IN (SELECT drivers.id FROM drivers WHERE drivers.user_id = auth.uid()))
         OR public._is_owner_uid(auth.uid())
         OR public.admin_has_permission('DELIVERY_LOCATION_VIEW'::text, NULL::uuid)
         OR (EXISTS (SELECT 1 FROM orders o
              WHERE o.driver_id = driver_locations.driver_id
                AND o.dispatch_status = ANY (ARRAY['ASSIGNED'::text, 'ACCEPTED'::text])
                AND o.status <> ALL (ARRAY['delivered'::text, 'cancelled'::text])
                AND (o.user_id = auth.uid()
                     OR public._owns_merchant_row(o.merchant_id)))));
