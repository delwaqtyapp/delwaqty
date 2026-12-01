-- 577: on the deliveries view, a ride merely OFFERED to drivers (still
-- 'searching', nobody has accepted) no longer exposes the recipient's name,
-- phone, notes or exact dropoff coordinates. Masked values: customer_name and
-- customer_phone come back '', notes come back NULL, the dropoff coordinates come back rounded to 2
-- decimals (about 1.1 km) so the driver keeps the area and can judge an
-- approximate distance. delivery_address is cut to the area (district, city) by
-- _offer_area_only, and the fare/merchant/pickup fields are untouched.
--
-- Unmasked for: the rider, an admin, and everyone once the ride leaves
-- 'searching' (acceptance moves it to 'matched'). The view is
-- security_invoker and rides has no SELECT policy for the merchant owner or
-- staff, so those roles currently get ZERO rows through the view at any ride
-- status: the is_merchant_owner / is_active_staff unmask branches are inert
-- until such a policy exists (deliberate; do not read this comment as owner
-- or staff seeing unmasked data today). The driver app's offer sheet reads
-- ride_requests + the rides base table, not this view, so it is unchanged by
-- design.
--
-- Method: the view is dropped and recreated (556 did the same; CREATE OR
-- REPLACE cannot change the CASE expressions in place without type drift).
-- A0: the pre-image viewdef must be the 556 shape (marker substrings), owner
-- postgres, no explicit column grants; the INSTEAD OF UPDATE trigger and the
-- exact ACL are recreated afterwards. Security should re-pin
-- md5(pg_get_viewdef('public.deliveries'::regclass)) after apply.

DO $do$
BEGIN
  ASSERT to_regclass('public.deliveries') IS NOT NULL, 'A0: deliveries view missing';
  ASSERT position('_delivery_merchant_labels' in pg_get_viewdef('public.deliveries'::regclass)) > 0,
    'A0: deliveries view pre-image is not the 556 shape';
  ASSERT position('577' in pg_get_viewdef('public.deliveries'::regclass)) = 0,
    '577: already applied';
  ASSERT (SELECT pg_get_userbyid(relowner) FROM pg_class
           WHERE oid = 'public.deliveries'::regclass) = 'postgres',
    'A0: deliveries view owner is not postgres';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_attribute a
     WHERE a.attrelid = 'public.deliveries'::regclass
       AND a.attacl IS NOT NULL),
    'A0: explicit column grants on deliveries - refusing';
END $do$;

-- Area-only mask for an offered ride's dropoff address: drops the first
-- comma-separated segment (street / building number) and keeps the rest
-- (district, city). An address with no comma has no separable area: ''.
CREATE OR REPLACE FUNCTION public._offer_area_only(p_address text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $f$
  SELECT CASE WHEN p_address ~ '[,،]'
              THEN btrim(regexp_replace(p_address, '^[^,،]*[,،]\s*', ''))
              ELSE '' END;
$f$;
REVOKE ALL ON FUNCTION public._offer_area_only(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._offer_area_only(text) TO authenticated, service_role;

DROP VIEW public.deliveries;

CREATE VIEW public.deliveries
WITH (security_invoker = true) AS
 SELECT r.id,
    r.order_id,
    r.driver_id,
    COALESCE(ml.name, ''::text) AS merchant_name,
    COALESCE(NULLIF(r.pickup_address, ''::text), COALESCE(ml.address, ''::text)) AS merchant_address,
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN ''::text
         ELSE COALESCE(r.recipient_name, u.full_name, ''::text)
        END AS customer_name, -- 577
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN public._offer_area_only(r.dropoff_address)
         ELSE COALESCE(r.dropoff_address, ''::text)
        END AS delivery_address, -- 577
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN round(r.dropoff_latitude, 2)::numeric(10,8)
         ELSE r.dropoff_latitude
        END AS customer_latitude, -- 577
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN round(r.dropoff_longitude, 2)::numeric(11,8)
         ELSE r.dropoff_longitude
        END AS customer_longitude, -- 577
        CASE r.status
            WHEN 'searching'::text THEN 'pending'::text
            WHEN 'matched'::text THEN 'accepted'::text
            WHEN 'arrived'::text THEN 'arrived'::text
            WHEN 'inTrip'::text THEN 'picked_up'::text
            WHEN 'completed'::text THEN 'delivered'::text
            WHEN 'cancelled'::text THEN 'cancelled'::text
            ELSE r.status
        END AS status,
    r.fare AS delivery_fee,
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN NULL::text
         ELSE COALESCE(r.delivery_notes, r.dropoff_notes)
        END AS notes, -- 577
    r.created_at,
    r.accepted_at,
    r.picked_up_at,
    r.delivered_at,
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN ''::text
         ELSE COALESCE(r.recipient_phone, u.phone, ''::text)
        END AS customer_phone -- 577
   FROM ((rides r
     LEFT JOIN _delivery_merchant_labels ml ON ((ml.id = r.merchant_id)))
     LEFT JOIN users u ON ((u.id = r.rider_id)))
  WHERE (r.ride_type = 'delivery'::text) OR (r.order_id IS NOT NULL);

COMMENT ON VIEW public.deliveries IS
  '577: recipient name, phone, notes and exact dropoff coordinates are masked
  ('''' / NULL / rounded to 2 decimals) while a delivery ride is still offered (searching)
  and the caller is not the rider, the merchant owner/admin or active staff.
  Acceptance moves the ride to matched and unmasks. 556 shape otherwise.';

REVOKE ALL ON public.deliveries FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.deliveries TO authenticated;
GRANT UPDATE ON public.deliveries TO authenticated;

CREATE TRIGGER deliveries_view_update INSTEAD OF UPDATE ON public.deliveries
  FOR EACH ROW EXECUTE FUNCTION deliveries_view_update();

DO $do$
BEGIN
  IF to_regprocedure('public.is_active_staff(uuid)') IS NULL
     OR to_regprocedure('public.is_merchant_owner(uuid)') IS NULL THEN
    RAISE EXCEPTION '577: is_active_staff / is_merchant_owner missing';
  END IF;
  IF NOT has_table_privilege('authenticated', 'public.deliveries', 'SELECT')
     OR has_table_privilege('anon', 'public.deliveries', 'SELECT') THEN
    RAISE EXCEPTION '577: deliveries ACL moved';
  END IF;
END $do$;
