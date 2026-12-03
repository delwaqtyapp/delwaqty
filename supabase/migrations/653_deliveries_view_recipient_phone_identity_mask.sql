-- 653: the deliveries view stops unmasking recipient_phone on ride STATUS alone.
--
-- 577 masked customer_name / customer_phone / notes / dropoff coordinates only
-- while the ride was still 'searching'. Once a ride left 'searching' the CASE
-- fell through to COALESCE(r.recipient_phone, u.phone, '') for every caller
-- whose rides SELECT policy admitted the row, so the mask rested entirely on
-- rides RLS. The view itself is granted SELECT to all of `authenticated`, and
-- rides already carries more than one SELECT policy (581's participant read,
-- 589's rides_select_scoped_admin, 367's country-admin policy), so the mask has
-- to hold on its own instead of inheriting whatever a policy happens to admit.
--
-- 653 keys the unmask on WHO is asking, not on the ride's status:
--   * the rider (their own delivery),
--   * the driver assigned to that ride (drivers.user_id = auth.uid()),
--   * the merchant owner / active staff of the delivery's merchant,
--   * an admin whose scope actually covers the delivery's merchant region,
--     through the row-scoped _admin_write_scope(_ops_scope_region(
--     _merchant_region_id(...))) gate that 356/361 already use for row
--     decisions. Deliberately NOT a bare has_permission('MEMBER_VIEW'): a
--     permission check without the row's region unmaskes every delivery in the
--     admin's country-wide scope. _admin_write_scope resolves the owner to
--     true, a country admin to true, and an admin with no region assignment or
--     a region outside their coverage to false, which is the row scope this
--     mask needs. admin_has_row_permission (655) would be the same idea but 655
--     runs AFTER 653 on a fresh chain, so 653 cannot call it.
-- Everyone else gets '' for customer_phone - the same value 577 already
-- returned for an offered ride - so a caller who can read the row but is not a
-- party to the delivery no longer receives the recipient's number.
--
-- 577's 'searching' branch is kept EXACTLY as 577 wrote it, including its
-- is_merchant_owner / is_active_staff exemptions: the code below carries both
-- AND NOT clauses, not a simplified copy. Explicit answer to the reviewer's
-- question - a merchant owner or an active staff member keeps the visibility
-- 577 gave them on an unaccepted ('searching') delivery, and 653 does not
-- tighten that case. That is deliberate (the merchant created the order and is
-- arranging the dispatch), so 653 is a pure tightening for callers who are NOT
-- a party to the delivery and a no-op for the parties. Masking owner/staff on
-- unaccepted deliveries would be a separate, explicit change.
-- Both exemptions are inert today: rides has no SELECT policy for a merchant
-- owner or staff member, so the view returns them zero rows at any status (577
-- said so, and 577's own test shows it). They are preserved so 653 changes
-- nothing about that case on the day such a policy exists.
--
-- The admin branch is asserted BEHAVIOURALLY, both directions, in
-- supabase/tests/653_*.sql: with the fixture's users.role / admin_management /
-- admin_region_assignments rows in place, the platform owner and a
-- country-level admin (root region, scope 'descendants') read the recipient
-- phone on a delivery they are not a party to, while an active admin whose only
-- assignment is a non-root area with scope 'self' reads ''. Those deliveries
-- carry no merchant, so the region under test is the root region that
-- _ops_scope_region(NULL) resolves to; a merchant-region case would need a
-- merchants row and _point_region_id coverage, which is 356's subject, not
-- this mask's. The same fixture also proves the branch is not a bare
-- permission check: a non-admin authenticated caller who can read the row
-- through a permissive rides policy still gets ''.
--
-- Scope: customer_phone ONLY. customer_name, notes, delivery_address and the
-- dropoff coordinates keep 577's status-based mask; tightening those is a
-- separate decision and is not bundled here.
--
-- Both apply orders are safe:
--   * fresh chain: 653 runs BEFORE 667 (numeric order). 667 sets default
--     privileges for NEW tables/functions/sequences and sweeps existing table
--     grants; it does not touch this view's definition, its ACL or its column
--     privileges, and 653 creates no table, function or sequence, so nothing
--     667 does can re-grant or re-define what 653 changes.
--   * prod: 667 applies first, then 653. 653 asserts its pre-image (the 577
--     viewdef, postgres owner, no explicit column grants) and depends on no
--     default ACL, so applying it on a 667-hardened database behaves the same.
--
-- Method: DROP VIEW + CREATE VIEW, the 556/577 pattern - CREATE OR REPLACE
-- cannot change a CASE expression in place without type drift. The INSTEAD OF
-- UPDATE trigger and the exact ACL are recreated below. A0 refuses to run
-- unless the view is the 577 shape.
-- Rollback: supabase/rollback/653_deliveries_view_recipient_phone_identity_mask_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
BEGIN
  ASSERT to_regclass('public.deliveries') IS NOT NULL, 'A0: deliveries view missing';
  ASSERT position('_delivery_merchant_labels' in pg_get_viewdef('public.deliveries'::regclass)) > 0,
    'A0: deliveries view pre-image is not the 556/577 shape';
  -- pg_get_viewdef drops comments, so the markers are deparse-visible
  -- expressions: 577's _offer_area_only call and 653's _admin_write_scope
  -- branch.
  ASSERT position('_offer_area_only' in pg_get_viewdef('public.deliveries'::regclass)) > 0,
    'A0: 577 is not applied (run 577 first)';
  ASSERT position('_admin_write_scope' in pg_get_viewdef('public.deliveries'::regclass)) = 0,
    '653: already applied';
  ASSERT (SELECT pg_get_userbyid(relowner) FROM pg_class
           WHERE oid = 'public.deliveries'::regclass) = 'postgres',
    'A0: deliveries view owner is not postgres';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_attribute a
     WHERE a.attrelid = 'public.deliveries'::regclass
       AND a.attacl IS NOT NULL),
    'A0: explicit column grants on deliveries - refusing';
  ASSERT to_regprocedure('public.is_merchant_owner(uuid)') IS NOT NULL
     AND to_regprocedure('public.is_active_staff(uuid)') IS NOT NULL
     AND to_regprocedure('public._admin_write_scope(uuid)') IS NOT NULL
     AND to_regprocedure('public._ops_scope_region(uuid)') IS NOT NULL
     AND to_regprocedure('public._merchant_region_id(uuid)') IS NOT NULL,
    'A0: a helper 653 depends on is missing (is_merchant_owner / is_active_staff / _admin_write_scope / _ops_scope_region / _merchant_region_id)';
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
  ASSERT position('_admin_write_scope' in v_def) > 0, '653: viewdef lost the row-scoped admin branch';
  ASSERT position('_ops_scope_region' in v_def) > 0, '653: viewdef lost the ops-scope hop';
  ASSERT position('_merchant_region_id' in v_def) > 0, '653: viewdef lost the region argument';
  ASSERT position('user_id = auth.uid()' in v_def) > 0, '653: viewdef lost the assigned-driver branch';
  ASSERT position('_offer_area_only' in v_def) > 0, '653: viewdef lost the 577 address mask';
  ASSERT has_table_privilege('authenticated', 'public.deliveries', 'SELECT'),
    '653: authenticated lost SELECT on deliveries';
  ASSERT has_table_privilege('authenticated', 'public.deliveries', 'UPDATE'),
    '653: authenticated lost UPDATE on deliveries';
  ASSERT NOT has_table_privilege('anon', 'public.deliveries', 'SELECT'),
    '653: anon can read deliveries';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_attribute a
     WHERE a.attrelid = 'public.deliveries'::regclass
       AND a.attacl IS NOT NULL),
    '653: explicit column grants appeared on deliveries';
  ASSERT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.deliveries'::regclass
                    AND tgname = 'deliveries_view_update'),
    '653: deliveries_view_update trigger not recreated';
  ASSERT (SELECT pg_get_userbyid(relowner) FROM pg_class
           WHERE oid = 'public.deliveries'::regclass) = 'postgres',
    '653: deliveries owner drifted';
END $do$;
