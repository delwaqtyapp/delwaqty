-- 556: close anon and signed-in base-table reads of merchants, products and
-- service_providers (security finding HIGH). Port of the held 452 package
-- (branch db/450-select-revokes) onto current master, re-pinned to prod.
--
--   * anon: no direct SELECT at all. Guests browse merchants_public,
--     products_public and service_providers_with_effective_pricing.
--   * authenticated: SELECT (id) only on merchants and products (UPDATE or
--     DELETE ... WHERE id needs it; the merchant-staff-admin edge function
--     selects id). Owners read via get_my_*; admins via admin_get_*.
--   * Table-level REVOKE SELECT also removes every column-level SELECT grant
--     (PostgreSQL REVOKE docs; checked on PG16: after the revoke
--     has_column_privilege is false for anon and authenticated, also when
--     column grants existed). Prod has column grants on every column; the
--     postcheck asserts no non-keep column is readable.
--   * merchants_public still exposes phone and coordinates: unchanged
--     product decision, this file does not touch the views.
--
-- NEW since 452 (found by a source sweep of migrations 450-555; the apply
-- aborts if a caller-run reference is still present):
--   1. orders_guard_sensitive (503) is a plain trigger function that read
--      merchants.owner_user_id as the updating user. It now calls the new
--      definer helper _is_real_merchant_owner(uuid) with the same condition
--      (owner_user_id = auth.uid() OR id = auth.uid()). Everything else in
--      the function is byte-identical to 503.
--   2. policy product_lead_times_owner_write (519) had a WITH CHECK subquery
--      on products as the caller; it now uses _product_merchant_id(), the 449
--      definer helper.
--   3. deliveries view, as in 452: merchant name and address come from the
--      postgres-owned barrier view _delivery_merchant_labels.
--
-- Pins (prod md5(prosrc), security 2026-12-01; all equal the chain bodies):
--   fe66200c4aaf34bbb88dc6bd1a8ccbb1 get_my_merchant_profile()
--   e4eb08f95431d54e187251d171d34e82 get_my_merchant_profile(uuid)
--   959849127d964204ae577e18f6aeb4e8 get_my_products_count(uuid)
--   6bbe529964315951bb77d44e18647f30 get_my_products_by_ids(uuid,uuid[])
--   a1e6be17358025ff2608077deb702aca admin_get_merchants_count()
--   9f5f635aef5500ea3f2a68cf05ed26e3 orders_guard_sensitive() (503 body; NOT yet confirmed on prod)
-- deliveries view: md5(pg_get_viewdef) = 228af4e1fa465baf165751e3f84fb7a3.
--   I rebuilt the view from the prod viewdef text security sent and got this
--   value, equal to the old 452 pin. The 33847a7a... value security quoted
--   uses another convention. Security to confirm
--   md5(pg_get_viewdef('public.deliveries'::regclass)) on prod.
--
-- OPERATIONAL GATE: staging first. No caller-run object may still read the
-- three tables; the apply checks this in its postchecks and aborts whole.
-- Rollback: rollback/556_public_table_select_revokes_rollback.sql
--
-- No top-level BEGIN/COMMIT here: migration_txn_lint requires it, and the
-- applier (apply_one.py) already wraps this file in one transaction with
-- the registry insert, so the apply stays abort-whole.

-- ─── A0 preconditions ────────────────────────────────────────────────
DO $$
BEGIN
  ASSERT (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.get_my_merchant_profile()'::regprocedure)
         = 'fe66200c4aaf34bbb88dc6bd1a8ccbb1', 'A0: 449 zero-arg profile drifted';
  ASSERT (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.get_my_merchant_profile(uuid)'::regprocedure)
         = 'e4eb08f95431d54e187251d171d34e82', 'A0: 451 profile overload drifted';
  ASSERT (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.get_my_products_count(uuid)'::regprocedure)
         = '959849127d964204ae577e18f6aeb4e8', 'A0: 451 products count drifted';
  ASSERT (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.get_my_products_by_ids(uuid,uuid[])'::regprocedure)
         = '6bbe529964315951bb77d44e18647f30', 'A0: 451 products by_ids drifted';
  ASSERT (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.admin_get_merchants_count()'::regprocedure)
         = 'a1e6be17358025ff2608077deb702aca', 'A0: 451 admin count drifted';
  ASSERT (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.orders_guard_sensitive()'::regprocedure)
         = '9f5f635aef5500ea3f2a68cf05ed26e3', 'A0: orders_guard_sensitive (503) drifted';
  ASSERT to_regprocedure('public._is_real_merchant_owner(uuid)') IS NULL,
    'A0: _is_real_merchant_owner already exists';
  ASSERT md5(pg_get_viewdef('public.deliveries'::regclass))
         = '228af4e1fa465baf165751e3f84fb7a3', 'A0: deliveries view pre-image drifted';
  -- #286: the rollback restores to the snapshotted owner; pin it before
  -- any mutation so a surprise owner aborts the apply, not the rollback
  ASSERT (SELECT pg_get_userbyid(relowner) FROM pg_class
           WHERE oid = 'public.deliveries'::regclass) = 'postgres',
    'A0: deliveries view owner is not postgres';
  -- #286: DROP VIEW also destroys explicit column grants (pg_attribute
  -- .attacl), which the relacl snapshot cannot capture; refuse to run
  -- when any exist instead of silently losing them
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_attribute a
     WHERE a.attrelid = 'public.deliveries'::regclass
       AND a.attacl IS NOT NULL),
    'A0: explicit column grants on deliveries - refusing (snapshot/replay of column ACLs not implemented)';
  ASSERT to_regclass('public._delivery_merchant_labels') IS NULL,
    'A0: _delivery_merchant_labels already exists';
  -- no PUBLIC SELECT on the three tables
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) x
     WHERE n.nspname = 'public'
       AND c.relname IN ('merchants','products','service_providers')
       AND x.grantee = 0 AND x.privilege_type = 'SELECT'),
    'A0: PUBLIC holds SELECT on a 556 table';
  -- no SELECT via any role anon/authenticated inherit from (recursive)
  ASSERT NOT EXISTS (
    WITH RECURSIVE ancestors AS (
      SELECT m.roleid FROM pg_auth_members m
       WHERE m.member IN ('anon'::regrole, 'authenticated'::regrole)
      UNION
      SELECT m.roleid FROM pg_auth_members m
       JOIN ancestors a ON m.member = a.roleid
    )
    SELECT 1 FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) x
     WHERE n.nspname = 'public'
       AND c.relname IN ('merchants','products','service_providers')
       AND x.privilege_type = 'SELECT'
       AND x.grantee IN (SELECT roleid FROM ancestors)),
    'A0: an ancestor role of anon/authenticated holds SELECT on a 556 table';
END $$;

-- ─── 1. deliveries view: merchant label off the caller path ──────────
-- Caller-row-restricted, postgres-owned, security_barrier. The IN
-- predicate MIRRORS the rides SELECT policies (rider, assigned driver,
-- requested driver, country admin) - keep it in sync with them; the 556
-- battery pins identical per-persona deliveries output pre/post.
-- Owners and regional admins hold no rides read policy, so they see no
-- deliveries rows at all, exactly as before.
CREATE VIEW public._delivery_merchant_labels
WITH (security_barrier = true) AS
SELECT m.id, m.name, m.address
FROM public.merchants m
WHERE m.id IN (
  SELECT r.merchant_id
    FROM public.rides r
   WHERE r.merchant_id IS NOT NULL
     AND (r.ride_type = 'delivery' OR r.order_id IS NOT NULL)
     AND (r.rider_id = auth.uid()
          OR r.driver_id IN (SELECT d.id FROM public.drivers d
                              WHERE d.user_id = auth.uid())
          OR r.id IN (SELECT rr.ride_id FROM public.ride_requests rr
                       WHERE rr.driver_id IN (SELECT d2.id FROM public.drivers d2
                                               WHERE d2.user_id = auth.uid()))
          OR public._is_country_admin_uid(auth.uid()))
)
  -- #285: mirror the caller-side merchants read policy ("Merchants readable by
  -- signed-in users": status='active' OR is_merchant_owner(id)) so a suspended/
  -- pending merchant's label still comes back BLANK for a ride party, exactly
  -- as the old caller-side LEFT JOIN returned under merchants RLS.
  AND (m.status = 'active'::text OR public.is_merchant_owner(m.id));
COMMENT ON VIEW public._delivery_merchant_labels IS
  '556: merchant name/address for the deliveries view, restricted to '
  'merchants of delivery rides the CALLER may see (mirrors the rides '
  'SELECT policies) and to merchants the caller may read (mirrors the '
  'merchants SELECT policy: active or own). Runs as the owner so the '
  'deliveries view needs no merchants column grant.';
REVOKE ALL ON public._delivery_merchant_labels FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public._delivery_merchant_labels TO authenticated;

-- #284: snapshot the deliveries view's exact ACL pre-image (grantee,
-- privilege, grantor, grant-option) and owner so the rollback can restore
-- it exactly instead of re-granting from a hardcoded list.
CREATE TABLE public._556_view_snapshot(
  view_name text NOT NULL,
  owner text NOT NULL,
  grantee text NOT NULL,
  privilege text NOT NULL,
  grantor text NOT NULL,
  grantable boolean NOT NULL
);
REVOKE ALL ON public._556_view_snapshot FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE public._556_view_snapshot ENABLE ROW LEVEL SECURITY;
COMMENT ON TABLE public._556_view_snapshot IS
  '556: pre-apply capture of the deliveries view ACL + owner. Read only by '
  'the 556 rollback (replays these rows, then drops the table).';
INSERT INTO public._556_view_snapshot (view_name, owner, grantee, privilege, grantor, grantable)
SELECT 'deliveries',
       pg_get_userbyid(c.relowner),
       COALESCE(NULLIF(a.grantee, 0)::regrole::text, 'PUBLIC'),
       a.privilege_type,
       a.grantor::regrole::text,
       a.is_grantable
FROM pg_class c
CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl, acldefault('r', c.relowner))) a
WHERE c.oid = 'public.deliveries'::regclass;

DROP VIEW public.deliveries;
CREATE VIEW public.deliveries
WITH (security_invoker = true) AS
 SELECT r.id,
    r.order_id,
    r.driver_id,
    COALESCE(ml.name, ''::text) AS merchant_name,
    COALESCE(NULLIF(r.pickup_address, ''::text), COALESCE(ml.address, ''::text)) AS merchant_address,
    COALESCE(r.recipient_name, u.full_name, ''::text) AS customer_name,
    COALESCE(r.dropoff_address, ''::text) AS delivery_address,
    r.dropoff_latitude AS customer_latitude,
    r.dropoff_longitude AS customer_longitude,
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
    COALESCE(r.delivery_notes, r.dropoff_notes) AS notes,
    r.created_at,
    r.accepted_at,
    r.picked_up_at,
    r.delivered_at,
    COALESCE(r.recipient_phone, u.phone, ''::text) AS customer_phone
   FROM ((rides r
     LEFT JOIN _delivery_merchant_labels ml ON ((ml.id = r.merchant_id)))
     LEFT JOIN users u ON ((u.id = r.rider_id)))
  WHERE (r.ride_type = 'delivery'::text) OR (r.order_id IS NOT NULL);

-- a recreated view picks up default-privilege residue (REFERENCES/
-- TRIGGER for authenticated): strip everything, then re-grant exactly
REVOKE ALL ON public.deliveries FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.deliveries TO authenticated;
GRANT UPDATE ON public.deliveries TO authenticated;

CREATE TRIGGER deliveries_view_update INSTEAD OF UPDATE ON public.deliveries
  FOR EACH ROW EXECUTE FUNCTION deliveries_view_update();

-- ─── 1b. caller-run readers of the revoked tables, re-pointed ────────
-- (a) orders_guard_sensitive ran `select 1 from public.merchants` as the
-- updating user. Same condition, now through a SECURITY DEFINER helper.
CREATE FUNCTION public._is_real_merchant_owner(p_merchant_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.merchants m
     WHERE m.id = p_merchant_id
       AND (m.owner_user_id = auth.uid() OR m.id = auth.uid())
  );
$function$;
REVOKE ALL ON FUNCTION public._is_real_merchant_owner(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._is_real_merchant_owner(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.orders_guard_sensitive()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  v_merchant_owner boolean;
  v_real_owner boolean;
begin
  -- DEFINER RPCs and backend run as the table owner.
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  v_merchant_owner := public.is_merchant_owner(old.merchant_id);
  -- is_merchant_owner() is also true for any admin in write scope of the merchant's
  -- region, so the admin rule below uses the actual owner row instead.
  v_real_owner := public._is_real_merchant_owner(old.merchant_id);

  -- 503: an admin acting as admin may bare-UPDATE only free-text notes. Status,
  -- payment, money, driver and address columns change through the order RPCs
  -- only. An admin who is also the merchant owner of this order keeps the
  -- merchant rules below.
  if public._is_active_admin_uid(auth.uid()) and not v_real_owner then
    if (to_jsonb(new) - 'notes' - 'special_instructions' - 'updated_at') is distinct from
       (to_jsonb(old) - 'notes' - 'special_instructions' - 'updated_at') then
      raise exception 'order fields are managed by the order RPCs';
    end if;
    return new;
  end if;

  -- Freeze everything except status + updated_at for ALL other direct client writes.
  if (to_jsonb(new) - 'status' - 'updated_at') is distinct from
     (to_jsonb(old) - 'status' - 'updated_at') then
    raise exception 'order fields are managed by the order RPCs';
  end if;

  if new.status is distinct from old.status then
    if not v_merchant_owner then
      raise exception 'order status is managed by the order RPCs';
    end if;
    if new.status='delivering' then
      if old.driver_id is null then raise exception 'DRIVER_REQUIRED'; end if;
      if public.order_has_linked_delivery(old.id) then
        raise exception 'USE_ASSIGNED_DELIVERY_FLOW';
      end if;
    end if;
    -- Forward-only kitchen pairs; delivered/cancelled are terminal here;
    -- completion via merchant_complete_order, cancellation via RPCs.
    if not (
      (old.status = 'pending'   and new.status = 'confirmed') or
      (old.status = 'confirmed' and new.status = 'preparing') or
      (old.status = 'preparing' and new.status = 'ready') or
      (old.status = 'ready'     and new.status = 'delivering')
    ) then
      raise exception 'unsupported order status transition: % -> %', old.status, new.status;
    end if;
  end if;

  return new;
end;
$function$;

-- (b) product_lead_times_owner_write: the products subquery in WITH CHECK
-- ran as the caller. _product_merchant_id() (449, definer) gives the same answer.
ALTER POLICY product_lead_times_owner_write ON public.product_lead_times
  WITH CHECK (public._owns_merchant_row(merchant_id)
              AND public._product_merchant_id(product_id) = merchant_id);

-- ─── 2. grant snapshot (exact rollback source) ───────────────────────
-- Same contract as 449: capture first, replay only these rows.
CREATE TABLE public._556_revoked_grants(
  tbl text NOT NULL,
  grantee text NOT NULL,
  privilege text NOT NULL,
  grantor text NOT NULL,
  grantable boolean NOT NULL,
  col text            -- NULL = table-level grant, else a column-level grant
);
REVOKE ALL ON public._556_revoked_grants FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE public._556_revoked_grants ENABLE ROW LEVEL SECURITY;
COMMENT ON TABLE public._556_revoked_grants IS
  '556: pre-apply capture of every SELECT grant this migration revokes. '
  'Read only by the 556 rollback (replays these rows, then drops the table).';
-- pg_class.relacl + aclexplode, NOT information_schema (which hides rows
-- from a non-superuser applier)
INSERT INTO public._556_revoked_grants (tbl, grantee, privilege, grantor, grantable, col)
SELECT c.relname, g.rolname, x.privilege_type, go.rolname, x.is_grantable, NULL
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  CROSS JOIN LATERAL aclexplode(c.relacl) x
  JOIN pg_roles g ON g.oid = x.grantee
  JOIN pg_roles go ON go.oid = x.grantor
 WHERE n.nspname = 'public'
   AND c.relname IN ('merchants','products','service_providers')
   AND g.rolname IN ('anon','authenticated')
   AND x.privilege_type = 'SELECT';
-- column-level SELECT grants (prod has them on every column). The table-level
-- REVOKE below removes these too, so they are captured for the rollback.
INSERT INTO public._556_revoked_grants (tbl, grantee, privilege, grantor, grantable, col)
SELECT c.relname, g.rolname, x.privilege_type, go.rolname, x.is_grantable, a.attname
  FROM pg_attribute a
  JOIN pg_class c ON c.oid = a.attrelid
  JOIN pg_namespace n ON n.oid = c.relnamespace
  CROSS JOIN LATERAL aclexplode(a.attacl) x
  JOIN pg_roles g ON g.oid = x.grantee
  JOIN pg_roles go ON go.oid = x.grantor
 WHERE n.nspname = 'public'
   AND c.relname IN ('merchants','products','service_providers')
   AND a.attnum > 0 AND NOT a.attisdropped
   AND g.rolname IN ('anon','authenticated')
   AND x.privilege_type = 'SELECT';

-- ─── 3. revokes + keep-lists ─────────────────────────────────────────
REVOKE SELECT ON public.merchants FROM anon, authenticated;
REVOKE SELECT ON public.products FROM anon, authenticated;
REVOKE SELECT ON public.service_providers FROM anon, authenticated;
-- keep-list: the only direct base-table reads left (see header). Anon
-- gets NOTHING: guests browse via the public views only.
GRANT SELECT (id) ON public.merchants TO authenticated;
GRANT SELECT (id) ON public.products TO authenticated;

-- Re-pin the one 471-pinned table whose access surface changed here
-- (products: SELECT revoked, id-only keep-list). A pin update is a
-- deliberate, reviewed act; without it cashier_policy_pin_drift()
-- reports products forever (471 test).
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();

-- ─── postchecks ──────────────────────────────────────────────────────
DO $$
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.cashier_policy_pin_drift()),
    '556: a 471 policy pin drifted (re-pin missing or incomplete)';
  -- table-level SELECT gone (relacl scan; has_table_privilege would stay
  -- true because of the keep-list column grants)
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(c.relacl) x
      JOIN pg_roles g ON g.oid = x.grantee
     WHERE n.nspname = 'public'
       AND c.relname IN ('merchants','products','service_providers')
       AND g.rolname IN ('anon','authenticated')
       AND x.privilege_type = 'SELECT'),
    '556: table-level SELECT left';
  -- EFFECTIVE access, PUBLIC and inherited roles included: every
  -- non-keep column is unreadable by anon and by authenticated
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_attribute a
      JOIN pg_class c ON c.oid = a.attrelid
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public'
       AND c.relname IN ('merchants','products','service_providers')
       AND a.attnum > 0 AND NOT a.attisdropped
       AND (has_column_privilege('anon', c.oid, a.attnum, 'SELECT')
            OR (has_column_privilege('authenticated', c.oid, a.attnum, 'SELECT')
                AND NOT (c.relname IN ('merchants','products')
                         AND a.attname = 'id')))),
    '556: a non-keep column is still readable (direct, PUBLIC or inherited)';
  -- exact keep access: merchants.id + products.id for authenticated only
  ASSERT (SELECT count(*) FROM pg_attribute a
           JOIN pg_class c ON c.oid = a.attrelid
           JOIN pg_namespace n ON n.oid = c.relnamespace
           CROSS JOIN LATERAL aclexplode(a.attacl) x
          WHERE n.nspname = 'public'
            AND c.relname IN ('merchants','products')
            AND a.attname = 'id'
            AND x.grantee = 'authenticated'::regrole
            AND x.privilege_type = 'SELECT') = 2,
    '556: a keep-list grant is missing';
  ASSERT NOT has_column_privilege('anon', 'public.merchants', 'id', 'SELECT')
         AND NOT has_column_privilege('anon', 'public.products', 'id', 'SELECT'),
    '556: anon holds a keep-list column';
  -- the deliveries view no longer references the merchants base table
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_depend d
      JOIN pg_rewrite rw ON rw.oid = d.objid
      JOIN pg_class v ON v.oid = rw.ev_class
      JOIN pg_namespace vn ON vn.oid = v.relnamespace
     WHERE vn.nspname = 'public' AND v.relname = 'deliveries'
       AND d.refclassid = 'pg_class'::regclass
       AND d.refobjid = 'public.merchants'::regclass),
    '556: deliveries still reads the merchants base table';
  -- the deliveries view kept its exact grant posture (no residue)
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(c.relacl) x
      JOIN pg_roles g ON g.oid = x.grantee
     WHERE n.nspname = 'public' AND c.relname = 'deliveries'
       AND g.rolname IN ('anon','authenticated')
       AND x.privilege_type NOT IN ('SELECT','UPDATE')),
    '556: deliveries view grant residue';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(c.relacl) x
     WHERE n.nspname = 'public' AND c.relname = 'deliveries'
       AND x.grantee = 0),
    '556: deliveries view PUBLIC grant';
  -- no policy expression references a revoked table by name
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_policy p
      JOIN pg_class c ON c.oid = p.polrelid
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'public'
       AND (pg_get_expr(p.polqual, p.polrelid)
              ~* '(^|[^_a-z])(merchants|products|service_providers)([^_a-z]|$)'
            OR coalesce(pg_get_expr(p.polwithcheck, p.polrelid), '')
              ~* '(^|[^_a-z])(merchants|products|service_providers)([^_a-z]|$)')),
    '556: a policy expression still references a base table by name';
  -- no caller-run (non SECURITY DEFINER) function in public reads, updates
  -- or inserts into a revoked table
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND NOT p.prosecdef AND p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'plpgsql')
       AND p.prosrc ~* '(from|join|update|into)\s+(public\.)?(merchants|products|service_providers)([^_a-z]|$)'),
    '556: a caller-run plpgsql function still touches a revoked table';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_proc p
      JOIN pg_namespace n ON n.oid = p.pronamespace
     WHERE n.nspname = 'public' AND NOT p.prosecdef AND p.prolang = (SELECT oid FROM pg_language WHERE lanname = 'sql')
       AND p.prosrc ~* '(from|join)\s+(public\.)?(merchants|products|service_providers)([^_a-z]|$)'),
    '556: a caller-run sql function still reads a revoked table';
  -- no security_invoker view reads a revoked table
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_depend d
      JOIN pg_rewrite rw ON rw.oid = d.objid
      JOIN pg_class v ON v.oid = rw.ev_class
     WHERE v.relkind = 'v' AND v.relnamespace = 'public'::regnamespace
       AND d.refclassid = 'pg_class'::regclass
       AND d.refobjid IN ('public.merchants'::regclass, 'public.products'::regclass, 'public.service_providers'::regclass)
       AND coalesce(v.reloptions::text, '') LIKE '%security_invoker%'),
    '556: a security_invoker view still reads a revoked table';
  -- the snapshot captured this apply's revokes
  ASSERT (SELECT count(*) FROM public._556_revoked_grants) >= 1,
    '556: grant snapshot is empty';
  -- #284: the deliveries view ACL pre-image snapshot exists and is nonempty
  ASSERT (SELECT count(*) FROM public._556_view_snapshot
           WHERE view_name = 'deliveries') >= 1,
    '556: deliveries view ACL pre-image snapshot is empty';
END $$;
