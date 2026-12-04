-- 677: one source for the delivery count (R4-01).
--
-- The Round 4 admin test found three different delivery counts at the same
-- moment: the dashboard said 9, the deliveries list said 2, the trips table
-- said 8. The dashboard and the admin app's deliveries page already agree in
-- code: admin_dashboard_metrics (372) counts rides whose service_type is not
-- 'ride', and AdminRepository.getRecentDeliveries reads rides with
-- .neq('service_type', 'ride'). The odd one out is the public.deliveries
-- VIEW, whose WHERE clause is a legacy heuristic from before service_type
-- existed: (ride_type = 'delivery') OR (order_id IS NOT NULL).
--
-- That predicate is wrong twice over:
--   * ride_type stores the VEHICLE type (216: motorcycle/tuk_tuk/tricycle/car),
--     so ride_type = 'delivery' can never be true - the first disjunct is dead.
--   * order_id IS NOT NULL drops every courier delivery that has no order
--     behind it. The view therefore showed 2 rows (the order-linked rides)
--     while the dashboard counted every non-passenger ride.
--
-- This migration redefines the view's WHERE to the exact predicate the
-- dashboard and the app already use: service_type IS DISTINCT FROM 'ride'.
-- Nothing else in the view changes: same columns, same 577 status masks,
-- same 653 identity-based customer_phone rule, same ACL, same INSTEAD OF
-- UPDATE trigger. After this, the deliveries view, admin_dashboard_metrics
-- (totalDeliveries / completedDeliveries / totalRevenue) and the admin app's
-- deliveries page all count the same set.
--
-- The rides table itself (the "trips" count in the finding) holds only
-- delivery rides too: the baseline CHECK rides_delivery_services_only
-- forbids service_type = 'ride' (and NULL) outright, so the dashboard's 9
-- against the trips table's 8 was timing drift between two live reads while
-- other teams were creating rides, not a second definitional gap. At any
-- instant the view and the rides table now agree exactly.
--
-- Method: DROP VIEW + CREATE VIEW, the 556/577/653 pattern. A0 refuses to run
-- unless the view is the 653 shape. Rollback:
-- supabase/rollback/677_deliveries_view_single_delivery_source_rollback.sql
-- restores the 653 view verbatim.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  ASSERT to_regclass('public.deliveries') IS NOT NULL, 'A0: deliveries view missing';
  ASSERT position('_admin_write_scope' in pg_get_viewdef('public.deliveries'::regclass)) > 0,
    'A0: deliveries view pre-image is not the 653 shape';
  ASSERT position('_offer_area_only' in pg_get_viewdef('public.deliveries'::regclass)) > 0,
    'A0: 577 mask missing - pre-image changed';
  ASSERT position('order_id IS NOT NULL' in pg_get_viewdef('public.deliveries'::regclass)) > 0,
    'A0: deliveries view does not carry the old order-linked predicate';
  ASSERT position('ride_type' in pg_get_viewdef('public.deliveries'::regclass)) > 0,
    'A0: deliveries view does not carry the old ride_type predicate';
  ASSERT position('service_type IS DISTINCT FROM' in pg_get_viewdef('public.deliveries'::regclass)) = 0,
    '677: already applied';
  ASSERT (SELECT pg_get_userbyid(relowner) FROM pg_class
           WHERE oid = 'public.deliveries'::regclass) = 'postgres',
    'A0: deliveries view owner is not postgres';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_attribute a
     WHERE a.attrelid = 'public.deliveries'::regclass
       AND a.attacl IS NOT NULL),
    'A0: explicit column grants on deliveries - refusing';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update'),
    'A0: deliveries_view_update trigger missing';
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
  WHERE (r.service_type IS DISTINCT FROM 'ride');

COMMENT ON VIEW public.deliveries IS
  '677: the view now counts the same deliveries as admin_dashboard_metrics
  and the admin app - rides whose service_type is not ''ride''. The old
  ride_type/order_id predicate is gone (ride_type holds the vehicle type, so
  the first disjunct could never match, and order-linked-only dropped every
  courier delivery without an order). 653: customer_phone is unmasked only
  for the rider, the assigned driver, the merchant owner / active staff and
  an admin whose scope covers the merchant region (row-scoped
  _admin_write_scope); every other caller gets '''' even after acceptance.
  577 keeps masking recipient name, notes and exact dropoff coordinates while
  the ride is still offered (searching).';

REVOKE ALL ON public.deliveries FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.deliveries TO authenticated;
GRANT UPDATE ON public.deliveries TO authenticated;

CREATE TRIGGER deliveries_view_update INSTEAD OF UPDATE ON public.deliveries
  FOR EACH ROW EXECUTE FUNCTION deliveries_view_update();

DO $do$
DECLARE
  v_def text := pg_get_viewdef('public.deliveries'::regclass);
BEGIN
  ASSERT position('service_type IS DISTINCT FROM' in v_def) > 0, '677: viewdef lost the single-source predicate';
  ASSERT position('order_id IS NOT NULL' in v_def) = 0, '677: old order-linked predicate still present';
  ASSERT position('ride_type' in v_def) = 0, '677: old ride_type predicate still present';
  ASSERT position('_admin_write_scope' in v_def) > 0, '677: viewdef lost the row-scoped admin branch';
  ASSERT position('_ops_scope_region' in v_def) > 0, '677: viewdef lost the ops-scope hop';
  ASSERT position('_merchant_region_id' in v_def) > 0, '677: viewdef lost the region argument';
  ASSERT position('user_id = auth.uid()' in v_def) > 0, '677: viewdef lost the assigned-driver branch';
  ASSERT position('_offer_area_only' in v_def) > 0, '677: viewdef lost the 577 address mask';
  ASSERT has_table_privilege('authenticated', 'public.deliveries', 'SELECT'),
    '677: authenticated lost SELECT on deliveries';
  ASSERT has_table_privilege('authenticated', 'public.deliveries', 'UPDATE'),
    '677: authenticated lost UPDATE on deliveries';
  ASSERT NOT has_table_privilege('anon', 'public.deliveries', 'SELECT'),
    '677: anon can read deliveries';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_attribute a
     WHERE a.attrelid = 'public.deliveries'::regclass
       AND a.attacl IS NOT NULL),
    '677: explicit column grants appeared on deliveries';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update'),
    '677: deliveries_view_update trigger not recreated';
  ASSERT (SELECT pg_get_userbyid(relowner) FROM pg_class
           WHERE oid = 'public.deliveries'::regclass) = 'postgres',
    '677: deliveries owner drifted';
END $do$;
