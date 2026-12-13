-- Rollback for 653: restores the deliveries view to the exact 577 body
-- (status-based mask on customer_phone, no identity branch), the 577 comment,
-- the ACL and the INSTEAD OF UPDATE trigger.
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

--
-- Every refusal in this file is RAISE EXCEPTION, never ASSERT: plpgsql.check_asserts is a
-- session setting, and a refusal that a session setting can disable is not a refusal. The
-- message is passed as a parameter to a bare '%' rather than written as the format string,
-- so a message that later gains a percent sign still raises the sentence it means to.

DO $a0$
BEGIN
  IF to_regclass('public.deliveries') IS NULL THEN
    RAISE EXCEPTION '%', 'rollback: deliveries view missing';
  END IF;
  IF NOT (position('_admin_write_scope' in pg_get_viewdef('public.deliveries'::regclass)) > 0) THEN
    RAISE EXCEPTION '%', 'rollback: 653 is not applied - nothing to roll back';
  END IF;
END $a0$;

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
DECLARE
  v_def text := pg_get_viewdef('public.deliveries'::regclass);
BEGIN
  IF NOT (position('_admin_write_scope' in v_def) = 0) THEN
    RAISE EXCEPTION '%', 'rollback: identity branch still present';
  END IF;
  IF NOT (position('_merchant_region_id' in v_def) = 0) THEN
    RAISE EXCEPTION '%', 'rollback: region branch still present';
  END IF;
  IF NOT (position('_offer_area_only' in v_def) > 0) THEN
    RAISE EXCEPTION '%', 'rollback: 577 address mask lost';
  END IF;
  IF NOT (has_table_privilege('authenticated', 'public.deliveries', 'SELECT')
     AND has_table_privilege('authenticated', 'public.deliveries', 'UPDATE')
     AND NOT has_table_privilege('anon', 'public.deliveries', 'SELECT')) THEN
    RAISE EXCEPTION '%', 'rollback: deliveries ACL not restored';
  END IF;
  IF NOT (EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update')) THEN
    RAISE EXCEPTION '%', 'rollback: deliveries_view_update trigger missing';
  END IF;
END $do$;
