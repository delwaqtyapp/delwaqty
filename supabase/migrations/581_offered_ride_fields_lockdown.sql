-- 581: an offered driver can no longer read the rides base row before
-- accepting. 577 masked the deliveries view, but the "rides participant read"
-- policy also passes rows the driver was merely offered (ride_requests
-- branch), and the offer sheet did select() on rides, exposing
-- recipient_name, recipient_phone, dropoff_notes and every other column.
--
--   * The policy loses its ride_requests branch: a driver reads rides only
--     once assigned (driver_id), the rider reads their own. Nothing else
--     reads through that branch (checked lib/: only the offer sheet).
--   * New get_delivery_offer_ride(ride_id): a SECURITY DEFINER, gated on an
--     'offered' ride_requests row for the caller's driver, returning ONLY the
--     fields the offer sheet needs, with the dropoff cut to area (577's
--     _offer_area_only) and rounded coordinates. No recipient columns, no notes.
--
-- A0: the policy exists in its pre-581 shape (ride_requests branch present).

DO $a0$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
     WHERE schemaname = 'public' AND tablename = 'rides'
       AND policyname = 'rides participant read' AND cmd = 'SELECT'
       AND position('ride_requests' in coalesce(qual, '')) > 0) THEN
    RAISE EXCEPTION '581 aborted: rides participant read policy changed since review';
  END IF;
  IF to_regprocedure('public._offer_area_only(text)') IS NULL THEN
    RAISE EXCEPTION '581 aborted: 577 helper _offer_area_only missing (apply 577 first)';
  END IF;
  IF to_regprocedure('public.get_delivery_offer_ride(uuid)') IS NOT NULL THEN
    RAISE EXCEPTION '581 aborted: get_delivery_offer_ride already exists';
  END IF;
END
$a0$;

DROP POLICY "rides participant read" ON public.rides;
CREATE POLICY "rides participant read" ON public.rides AS PERMISSIVE FOR SELECT TO public
  USING ((rider_id = auth.uid()) OR (driver_id IN (SELECT drivers.id FROM drivers WHERE drivers.user_id = auth.uid())));

CREATE OR REPLACE FUNCTION public.get_delivery_offer_ride(p_ride_id uuid)
 RETURNS TABLE(ride_type text, service_type text, status text,
               pickup_latitude numeric, pickup_longitude numeric, pickup_address text,
               dropoff_latitude numeric, dropoff_longitude numeric, dropoff_address text,
               fare numeric, currency text, distance numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $f$
  -- dropoff: always area-only and rounded to 2 decimals (about 1.1 km).
  -- pickup: a shop's address is public, kept exact; a courier ride's pickup
  -- is a private place (merchant_id IS NULL), so it is masked like the dropoff.
  SELECT r.ride_type, r.service_type, r.status,
         CASE WHEN r.merchant_id IS NULL THEN round(r.pickup_latitude, 2)::numeric(10,8) ELSE r.pickup_latitude END,
         CASE WHEN r.merchant_id IS NULL THEN round(r.pickup_longitude, 2)::numeric(11,8) ELSE r.pickup_longitude END,
         CASE WHEN r.merchant_id IS NULL THEN public._offer_area_only(r.pickup_address) ELSE r.pickup_address END,
         round(r.dropoff_latitude, 2)::numeric(10,8),
         round(r.dropoff_longitude, 2)::numeric(11,8),
         public._offer_area_only(r.dropoff_address),
         r.fare, r.currency, r.distance
    FROM public.rides r
   WHERE r.id = p_ride_id
     AND r.status = 'searching'
     AND EXISTS (
       SELECT 1 FROM public.ride_requests rr
        JOIN public.drivers d ON d.id = rr.driver_id
       WHERE rr.ride_id = r.id
         AND rr.status = 'offered'
         AND d.user_id = auth.uid());
$f$;
REVOKE ALL ON FUNCTION public.get_delivery_offer_ride(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_delivery_offer_ride(uuid) TO authenticated, service_role;
COMMENT ON FUNCTION public.get_delivery_offer_ride(uuid) IS
  '581: offer-sheet ride fields for a driver the ride was offered to. No recipient columns or notes; the rides base row stays unreadable until acceptance.';
