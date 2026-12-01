-- Rollback for 581: restore the offered-ride read branch, drop the RPC.
DROP FUNCTION IF EXISTS public.get_delivery_offer_ride(uuid);
DROP POLICY "rides participant read" ON public.rides;
CREATE POLICY "rides participant read" ON public.rides AS PERMISSIVE FOR SELECT TO public
  USING ((rider_id = auth.uid()) OR (driver_id IN ( SELECT drivers.id
   FROM drivers
  WHERE (drivers.user_id = auth.uid()))) OR (id IN ( SELECT ride_requests.ride_id
   FROM ride_requests
  WHERE (ride_requests.driver_id IN ( SELECT drivers.id
           FROM drivers
          WHERE (drivers.user_id = auth.uid()))))));
