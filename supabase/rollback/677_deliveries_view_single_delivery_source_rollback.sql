-- Rollback for 677: restores the deliveries view to the exact 653 body
-- (identity-based customer_phone mask, old ride_type/order_id predicate),
-- the 653 comment, the ACL and the INSTEAD OF UPDATE trigger.
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DO $a0$
BEGIN
  ASSERT to_regclass('public.deliveries') IS NOT NULL, 'rollback: deliveries view missing';
  ASSERT position('service_type IS DISTINCT FROM' in pg_get_viewdef('public.deliveries'::regclass)) > 0,
    'rollback: 677 is not applied - nothing to roll back';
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
    -- 653: customer_phone is unmasked by IDENTITY, never by ride status.
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN ''::text
         WHEN r.rider_id = auth.uid()
           OR (r.driver_id IS NOT NULL AND EXISTS (
                 SELECT 1 FROM public.drivers d
                  WHERE d.id = r.driver_id AND d.user_id = auth.uid()))
           OR public.is_merchant_owner(r.merchant_id)
           OR public.is_active_staff(r.merchant_id)
           OR public._admin_write_scope(public._ops_scope_region(public._merchant_region_id(r.merchant_id)))
         THEN COALESCE(r.recipient_phone, u.phone, ''::text)
         ELSE ''::text
        END AS customer_phone -- 653
   FROM ((rides r
     LEFT JOIN _delivery_merchant_labels ml ON ((ml.id = r.merchant_id)))
     LEFT JOIN users u ON ((u.id = r.rider_id)))
  WHERE (r.ride_type = 'delivery'::text) OR (r.order_id IS NOT NULL);

COMMENT ON VIEW public.deliveries IS
  '653: customer_phone is unmasked only for the rider, the assigned driver, the
  merchant owner / active staff and an admin whose scope covers the merchant
  region (row-scoped _admin_write_scope); every other caller gets '''' even
  after acceptance. 577
  keeps masking recipient name, notes and exact dropoff coordinates while the
  ride is still offered (searching).';

REVOKE ALL ON public.deliveries FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.deliveries TO authenticated;
GRANT UPDATE ON public.deliveries TO authenticated;

CREATE TRIGGER deliveries_view_update INSTEAD OF UPDATE ON public.deliveries
  FOR EACH ROW EXECUTE FUNCTION deliveries_view_update();

DO $do$
DECLARE
  v_def text := pg_get_viewdef('public.deliveries'::regclass);
BEGIN
  ASSERT position('service_type IS DISTINCT FROM' in v_def) = 0, 'rollback: single-source predicate still present';
  ASSERT position('order_id IS NOT NULL' in v_def) > 0, 'rollback: old order-linked predicate not restored';
  ASSERT position('_admin_write_scope' in v_def) > 0, 'rollback: 653 admin branch lost';
  ASSERT position('_offer_area_only' in v_def) > 0, 'rollback: 577 address mask lost';
  ASSERT has_table_privilege('authenticated', 'public.deliveries', 'SELECT')
     AND has_table_privilege('authenticated', 'public.deliveries', 'UPDATE')
     AND NOT has_table_privilege('anon', 'public.deliveries', 'SELECT'),
    'rollback: deliveries ACL not restored';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update'),
    'rollback: deliveries_view_update trigger missing';
END $do$;
