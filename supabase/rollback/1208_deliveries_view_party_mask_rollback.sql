-- Rollback for 1208: restore the deliveries view to the 653 shape.
--
-- 1208 masked recipient name, dropoff address, exact dropoff coordinates and
-- notes by identity. This restores 653's status-based mask on those five
-- columns, which is the pre-1208 body, verbatim. customer_phone is untouched
-- in both directions: 653 owns it and 1208 does not change it.
--
-- This is the weaker copy on purpose: it is what the database held before 1208,
-- and restoring it puts the five columns back under rides RLS alone. Say so in
-- the run book when it is used.
--
-- Method mirrors 653's: DROP VIEW + CREATE VIEW, trigger and ACL recreated. A0
-- refuses unless the view is the 1208 shape, so a rollback cannot silently run
-- twice or run on a database that never took 1208.
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $a0$
DECLARE
  v_def text := pg_get_viewdef('public.deliveries'::regclass);
BEGIN
  IF (to_regclass('public.deliveries') IS NOT NULL) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: deliveries view missing';
  END IF;
  IF (position('_offer_area_only' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: 577 is not applied (run 577 first)';
  END IF;
  IF (position('_admin_write_scope' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: 653 is not applied (run 653 first)';
  END IF;
  -- Counted on 'IS NOT TRUE', not on 'IS NOT TRUE OR'. pg_get_viewdef is a
  -- deparser: it parenthesises a BooleanTest inside an OR, so the contiguous
  -- phrase 'IS NOT TRUE OR' never appears in deparsed text. As written this
  -- refusal could never fire, so it would have blocked every rollback. 1208
  -- writes the five party conditions as IS NOT TRUE and the 653 pre-image writes
  -- no BooleanTest at all, so 5 is 1208 applied and 0 is 653. Do not restore the
  -- readable phrase: it does not survive deparsing.
  IF ((length(v_def) - length(replace(v_def, 'IS NOT TRUE', ''))) / length('IS NOT TRUE') = 5) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: 1208 is not applied - nothing to roll back';
  END IF;
  IF ((SELECT pg_get_userbyid(relowner) FROM pg_class WHERE oid = 'public.deliveries'::regclass) = 'postgres') IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: deliveries view owner is not postgres';
  END IF;
  IF (NOT EXISTS ( SELECT 1 FROM pg_attribute a WHERE a.attrelid = 'public.deliveries'::regclass AND a.attacl IS NOT NULL)) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: explicit column grants on deliveries - refusing';
  END IF;
  -- The pre-image ACL, replayed verbatim after the view is recreated.
  -- Captured with the grant option: a rebuild that replays only the privilege
  -- drops WITH GRANT OPTION silently, and the equality assertions at the end of
  -- this file compare these same columns. Measured on both targets: every grant
  -- on deliveries today has is_grantable = false.
  CREATE TEMP TABLE acl_1208_rb AS
  SELECT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END AS grantee,
         a.privilege_type,
         a.is_grantable
    FROM pg_class c, aclexplode(c.relacl) a
   WHERE c.oid = 'public.deliveries'::regclass
     AND a.grantee <> c.relowner;
  IF ((SELECT count(*) FROM acl_1208_rb) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'A0: deliveries has no grants to replay - refusing to rebuild it blind';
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
        END AS customer_name,
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN public._offer_area_only(r.dropoff_address)
         ELSE COALESCE(r.dropoff_address, ''::text)
        END AS delivery_address,
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN round(r.dropoff_latitude, 2)::numeric(10,8)
         ELSE r.dropoff_latitude
        END AS customer_latitude,
    CASE WHEN r.status = 'searching'::text
              AND r.rider_id IS DISTINCT FROM auth.uid()
              AND NOT public.is_merchant_owner(r.merchant_id)
              AND NOT public.is_active_staff(r.merchant_id)
         THEN round(r.dropoff_longitude, 2)::numeric(11,8)
         ELSE r.dropoff_longitude
        END AS customer_longitude,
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
        END AS notes,
    r.created_at,
    r.accepted_at,
    r.picked_up_at,
    r.delivered_at,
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
        END AS customer_phone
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

-- Replay the pre-image ACL exactly, so the rollback does not also change who
-- may read the view (966 and prod disagree on UPDATE; neither is this file's).
-- Conditions this replay does not carry, same as the forward file: grantor
-- becomes the executor (measured: every grant on deliveries already has
-- grantor = postgres = the view owner, so nothing changes today); and
-- default-ACL residue survives the REVOKE, which clears only PUBLIC, anon and
-- authenticated. Measured default for relations in public: prod
-- {postgres=arwdDxtm, authenticated=rxtm, service_role=arwdDxtm, backup=r,
-- backup_ro=r}, staging the same without the two backup roles. A default grant to
-- service_role therefore survives the rebuild without being replayed - to exactly
-- what the pre-image held - and a future divergence fails the set-equality
-- assertion at the end of this file. That assertion, not the REVOKE, is the guard.
REVOKE ALL ON public.deliveries FROM PUBLIC, anon, authenticated;
DO $acl$
DECLARE
  r record;
BEGIN
  FOR r IN SELECT grantee, privilege_type, is_grantable FROM acl_1208_rb ORDER BY grantee, privilege_type LOOP
    -- %s, not %I: grantee is the keyword PUBLIC or regrole::text, which is already
    -- a correctly quoted identifier; %I would quote it a second time.
    EXECUTE format('GRANT %s ON public.deliveries TO %s%s',
                   r.privilege_type, r.grantee,
                   CASE WHEN r.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
  END LOOP;
END $acl$;

CREATE TRIGGER deliveries_view_update INSTEAD OF UPDATE ON public.deliveries
  FOR EACH ROW EXECUTE FUNCTION deliveries_view_update();

DO $do$
DECLARE
  v_def text := pg_get_viewdef('public.deliveries'::regclass);
BEGIN
  -- Same measure as the preflight, and as the forward file: count IS NOT TRUE, not
  -- the contiguous phrase, which deparsing never produces (see the preflight).
  IF ((length(v_def) - length(replace(v_def, 'IS NOT TRUE', ''))) / length('IS NOT TRUE') = 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'rollback 1208: the party mask is still in the viewdef';
  END IF;
  IF (position('_admin_write_scope' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'rollback 1208: the 653 phone branch is missing';
  END IF;
  IF (position('_offer_area_only' in v_def) > 0) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'rollback 1208: the 577 address mask is missing';
  END IF;
  IF (has_table_privilege('authenticated', 'public.deliveries', 'SELECT')) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'rollback 1208: authenticated lost SELECT on deliveries';
  END IF;
  IF (NOT EXISTS ( (SELECT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, a.privilege_type, a.is_grantable FROM pg_class c, aclexplode(c.relacl) a WHERE c.oid = 'public.deliveries'::regclass AND a.grantee <> c.relowner) EXCEPT (SELECT grantee, privilege_type, is_grantable FROM acl_1208_rb))) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'rollback 1208: the rebuilt view granted something the pre-image did not';
  END IF;
  IF (NOT EXISTS ( (SELECT grantee, privilege_type, is_grantable FROM acl_1208_rb) EXCEPT (SELECT CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END, a.privilege_type, a.is_grantable FROM pg_class c, aclexplode(c.relacl) a WHERE c.oid = 'public.deliveries'::regclass AND a.grantee <> c.relowner))) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'rollback 1208: the rebuilt view lost a grant the pre-image had';
  END IF;
  IF (NOT has_table_privilege('anon', 'public.deliveries', 'SELECT')) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'rollback 1208: anon can read deliveries';
  END IF;
  IF (EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid = 'public.deliveries'::regclass AND tgname = 'deliveries_view_update')) IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'rollback 1208: deliveries_view_update trigger not recreated';
  END IF;
  IF ((SELECT pg_get_userbyid(relowner) FROM pg_class WHERE oid = 'public.deliveries'::regclass) = 'postgres') IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'rollback 1208: deliveries owner drifted';
  END IF;
  IF ((SELECT reloptions::text FROM pg_class WHERE oid = 'public.deliveries'::regclass) LIKE '%security_invoker%') IS NOT TRUE THEN
    RAISE EXCEPTION '%', 'rollback 1208: security_invoker lost';
  END IF;
END $do$;

DROP TABLE IF EXISTS acl_1208_rb;
