-- Rollback for 556_public_table_select_revokes.sql (phase 2b, breaking).
-- Restores the pre-556 posture (also: orders_guard_sensitive, the
-- product_lead_times_owner_write policy, and the column-level SELECT grants):
--   * restores the deliveries view to its pre-556 definition (md5
--     228af4e1fa465baf165751e3f84fb7a3, verified after restore) and
--     drops _delivery_merchant_labels;
--   * replays ONLY the SELECT grants 452 snapshotted before revoking
--     (_556_revoked_grants; exact inverse incl. grantor/grant-option);
--   * removes the keep-list column grants (merchants.id, products.id
--     for authenticated);
--   * drops the snapshot table.
-- DOES NOT touch data or policies. Apply manually with psql; NOT part
-- of the chain.
--
-- STRICT: the A0 block runs BEFORE any mutation and ABORTS unless the
-- snapshot table exists, is non-empty and has exactly the expected
-- shape (SELECT grants on merchants/products/service_providers for
-- anon/authenticated only). A missing or malformed snapshot is a hard
-- failure, never a partial rollback. Any restore failure, any snapshot
-- row missing afterwards, or a surviving keep-list/view-drift aborts
-- the whole transaction and KEEPS the snapshot for diagnosis/retry.

BEGIN;

-- A0 FIRST, before any mutation: this rollback only runs on the exact
-- 556 post-state with an intact snapshot
DO $$
DECLARE
  v_bad int;
BEGIN
  IF to_regclass('public._556_revoked_grants') IS NULL THEN
    RAISE EXCEPTION '556 rollback A0: snapshot table _556_revoked_grants absent - refusing to run (would be a destructive partial rollback)';
  END IF;
  IF (SELECT count(*) FROM public._556_revoked_grants) = 0 THEN
    RAISE EXCEPTION '556 rollback A0: snapshot table is empty - refusing to run';
  END IF;
  SELECT count(*) INTO v_bad
    FROM public._556_revoked_grants
   WHERE privilege <> 'SELECT'
      OR tbl NOT IN ('merchants','products','service_providers')
      OR grantee NOT IN ('anon','authenticated');
  IF v_bad > 0 THEN
    RAISE EXCEPTION '556 rollback A0: % snapshot rows outside the expected shape - refusing to run', v_bad;
  END IF;
  IF EXISTS (SELECT 1 FROM public._556_revoked_grants
             WHERE tbl = 'merchants' AND grantee = 'anon')
     AND NOT EXISTS (SELECT 1 FROM public._556_revoked_grants
                     WHERE tbl = 'merchants' AND grantee = 'authenticated') THEN
    RAISE EXCEPTION '556 rollback A0: snapshot has anon but not authenticated merchants SELECT - implausible shape, refusing';
  END IF;
  -- #284: the deliveries view ACL pre-image snapshot must be intact too
  IF to_regclass('public._556_view_snapshot') IS NULL THEN
    RAISE EXCEPTION '556 rollback A0: snapshot table _556_view_snapshot absent - refusing to run (would be a destructive partial rollback)';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public._556_view_snapshot WHERE view_name = 'deliveries') THEN
    RAISE EXCEPTION '556 rollback A0: _556_view_snapshot has no deliveries rows - refusing to run';
  END IF;
  SELECT count(*) INTO v_bad
    FROM public._556_view_snapshot
   WHERE view_name <> 'deliveries'
      -- MAINTAIN included: PG17 grants it (prod deliveries pre-image
      -- carries it for postgres/service_role)
      OR privilege NOT IN ('SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER','MAINTAIN');
  IF v_bad > 0 THEN
    RAISE EXCEPTION '556 rollback A0: % view snapshot rows outside the expected shape - refusing to run', v_bad;
  END IF;
  -- #286: the 556 post-state carries no column grants on deliveries
  IF EXISTS (SELECT 1 FROM pg_attribute a
              WHERE a.attrelid = 'public.deliveries'::regclass
                AND a.attacl IS NOT NULL) THEN
    RAISE EXCEPTION '556 rollback A0: unexpected column grants on deliveries (not the 556 post-state?)';
  END IF;
  -- the 556 post-state: keep-lists present, no table-level SELECT, the
  -- rebuilt deliveries view + labels subview in place
  ASSERT (SELECT count(*) FROM pg_attribute a
           JOIN pg_class c ON c.oid = a.attrelid
           JOIN pg_namespace n ON n.oid = c.relnamespace
           CROSS JOIN LATERAL aclexplode(a.attacl) x
          WHERE n.nspname = 'public'
            AND c.relname IN ('merchants','products')
            AND a.attname = 'id'
            AND x.grantee = 'authenticated'::regrole
            AND x.privilege_type = 'SELECT') = 2,
    '556 rollback A0: keep-list grants not present (not the 556 post-state?)';
  ASSERT NOT EXISTS (
    SELECT 1 FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      CROSS JOIN LATERAL aclexplode(c.relacl) x
      JOIN pg_roles g ON g.oid = x.grantee
     WHERE n.nspname = 'public'
       AND c.relname IN ('merchants','products','service_providers')
       AND g.rolname IN ('anon','authenticated')
       AND x.privilege_type = 'SELECT'),
    '556 rollback A0: table-level SELECT already present (not the 556 post-state?)';
  ASSERT to_regclass('public._delivery_merchant_labels') IS NOT NULL,
    '556 rollback A0: _delivery_merchant_labels missing (not the 556 post-state?)';
END $$;

-- 0. restore orders_guard_sensitive (503 body) and the 519 policy, drop the helper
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
  v_real_owner := exists (
    select 1 from public.merchants m
     where m.id = old.merchant_id
       and (m.owner_user_id = auth.uid() or m.id = auth.uid()));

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

ALTER POLICY product_lead_times_owner_write ON public.product_lead_times
  WITH CHECK (public._owns_merchant_row(merchant_id)
              AND EXISTS (SELECT 1 FROM public.products p WHERE p.id = product_id AND p.merchant_id = product_lead_times.merchant_id));
DROP FUNCTION public._is_real_merchant_owner(uuid);

-- 1. deliveries view back to its exact pre-556 definition (216),
--    joining the merchants base table as the caller again
DROP VIEW public.deliveries;
CREATE VIEW public.deliveries
WITH (security_invoker = true) AS
 SELECT r.id,
    r.order_id,
    r.driver_id,
    COALESCE(m.name, ''::text) AS merchant_name,
    COALESCE(NULLIF(r.pickup_address, ''::text), COALESCE(m.address, ''::text)) AS merchant_address,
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
     LEFT JOIN merchants m ON ((m.id = r.merchant_id)))
     LEFT JOIN users u ON ((u.id = r.rider_id)))
  WHERE (r.ride_type = 'delivery'::text) OR (r.order_id IS NOT NULL);

REVOKE ALL ON public.deliveries FROM PUBLIC, anon, authenticated;

CREATE TRIGGER deliveries_view_update INSTEAD OF UPDATE ON public.deliveries
  FOR EACH ROW EXECUTE FUNCTION deliveries_view_update();

DROP VIEW public._delivery_merchant_labels;

-- #284: restore the deliveries view's EXACT ACL pre-image from the snapshot
-- (grantee/privilege/grantor/grant-option), never a hardcoded grant list.
DO $$
DECLARE
  r record;
  v_me text := current_user;
  v_missing int;
BEGIN
  FOR r IN SELECT * FROM public._556_view_snapshot WHERE view_name = 'deliveries' LOOP
    IF EXISTS (SELECT 1 FROM pg_class c
                CROSS JOIN LATERAL aclexplode(c.relacl) x
                WHERE c.oid = 'public.deliveries'::regclass
                  AND COALESCE(NULLIF(x.grantee, 0)::regrole::text, 'PUBLIC') = r.grantee
                  AND x.privilege_type = r.privilege
                  AND x.grantor::regrole::text = r.grantor
                  AND x.is_grantable = r.grantable) THEN
      CONTINUE;
    END IF;
    BEGIN
      IF r.grantor <> v_me THEN
        EXECUTE format('SET ROLE %I', r.grantor);
      END IF;
      IF r.grantable THEN
        EXECUTE format('GRANT %s ON public.deliveries TO %s WITH GRANT OPTION',
                       r.privilege, CASE WHEN r.grantee = 'PUBLIC' THEN 'PUBLIC' ELSE quote_ident(r.grantee) END);
      ELSE
        EXECUTE format('GRANT %s ON public.deliveries TO %s',
                       r.privilege, CASE WHEN r.grantee = 'PUBLIC' THEN 'PUBLIC' ELSE quote_ident(r.grantee) END);
      END IF;
      IF r.grantor <> v_me THEN
        RESET ROLE;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      RESET ROLE;
      RAISE EXCEPTION '556 rollback: failed to restore % on public.deliveries to % (grantor %): % / % - transaction aborted, snapshot kept',
        r.privilege, r.grantee, r.grantor, SQLSTATE, SQLERRM;
    END;
  END LOOP;
  -- every snapshot row must now exist exactly, with nothing extra
  SELECT count(*) INTO v_missing
    FROM public._556_view_snapshot s
   WHERE s.view_name = 'deliveries'
     AND NOT EXISTS (SELECT 1 FROM pg_class c
                      CROSS JOIN LATERAL aclexplode(c.relacl) x
                      WHERE c.oid = 'public.deliveries'::regclass
                        AND COALESCE(NULLIF(x.grantee, 0)::regrole::text, 'PUBLIC') = s.grantee
                        AND x.privilege_type = s.privilege
                        AND x.grantor::regrole::text = s.grantor
                        AND x.is_grantable = s.grantable);
  IF v_missing > 0 THEN
    RAISE EXCEPTION '556 rollback: % deliveries view snapshot rows not restored exactly - transaction aborted, snapshot kept', v_missing;
  END IF;
  IF (SELECT count(*) FROM pg_class c
       CROSS JOIN LATERAL aclexplode(c.relacl) x
       WHERE c.oid = 'public.deliveries'::regclass)
     <> (SELECT count(*) FROM public._556_view_snapshot WHERE view_name = 'deliveries') THEN
    RAISE EXCEPTION '556 rollback: deliveries view ACL has entries beyond the snapshot pre-image - transaction aborted, snapshot kept';
  END IF;
END $$;

DO $$
BEGIN
  ASSERT md5(pg_get_viewdef('public.deliveries'::regclass))
         = '228af4e1fa465baf165751e3f84fb7a3',
    '556 rollback: deliveries view did not restore to the exact pre-image';
  -- #284: the view owner must match the snapshotted pre-image owner
  ASSERT (SELECT pg_get_userbyid(relowner) FROM pg_class
           WHERE oid = 'public.deliveries'::regclass)
         = (SELECT owner FROM public._556_view_snapshot WHERE view_name = 'deliveries' LIMIT 1),
    '556 rollback: deliveries view owner does not match the pre-image';
END $$;

-- 2. remove the keep-lists (the replay below restores the exact pre-556
--    table-level grants)
REVOKE SELECT (id) ON public.merchants FROM authenticated;
REVOKE SELECT (id) ON public.products FROM authenticated;

-- 3. exact restore: replay ONLY the rows 452 snapshotted before
--    revoking (table/grantee/privilege/grantor/grantable).
DO $$
DECLARE
  r record;
  v_me text := current_user;
  v_missing int;
BEGIN
  FOR r IN SELECT * FROM public._556_revoked_grants ORDER BY (col IS NOT NULL), tbl LOOP
    -- already exactly present (never actually revoked, or restored
    -- earlier): grantor AND grant-option must both match
    -- pg_class.relacl + aclexplode, NOT information_schema (which hides
    -- rows not involving a currently enabled role)
    IF r.col IS NULL AND EXISTS (SELECT 1 FROM pg_class c
                JOIN pg_namespace n ON n.oid = c.relnamespace
                CROSS JOIN LATERAL aclexplode(c.relacl) x
                JOIN pg_roles ge ON ge.oid = x.grantee
                JOIN pg_roles go ON go.oid = x.grantor
                WHERE n.nspname='public' AND c.relname=r.tbl
                  AND ge.rolname=r.grantee AND x.privilege_type=r.privilege
                  AND go.rolname=r.grantor
                  AND x.is_grantable = r.grantable) THEN
      CONTINUE;
    END IF;
    IF r.col IS NOT NULL AND EXISTS (SELECT 1 FROM pg_attribute a
                JOIN pg_class c ON c.oid = a.attrelid
                JOIN pg_namespace n ON n.oid = c.relnamespace
                CROSS JOIN LATERAL aclexplode(a.attacl) x
                JOIN pg_roles ge ON ge.oid = x.grantee
                JOIN pg_roles go ON go.oid = x.grantor
                WHERE n.nspname='public' AND c.relname=r.tbl AND a.attname=r.col
                  AND ge.rolname=r.grantee AND x.privilege_type=r.privilege
                  AND go.rolname=r.grantor
                  AND x.is_grantable = r.grantable) THEN
      CONTINUE;
    END IF;
    BEGIN
      IF r.grantor <> v_me THEN
        EXECUTE format('SET ROLE %I', r.grantor);
      END IF;
      -- a plain GRANT restores the privilege; WITH GRANT OPTION also
      -- restores a lost grant option on an existing privilege
      IF r.col IS NULL THEN
        IF r.grantable THEN
          EXECUTE format('GRANT %s ON public.%I TO %I WITH GRANT OPTION', r.privilege, r.tbl, r.grantee);
        ELSE
          EXECUTE format('GRANT %s ON public.%I TO %I', r.privilege, r.tbl, r.grantee);
        END IF;
      ELSE
        IF r.grantable THEN
          EXECUTE format('GRANT %s (%I) ON public.%I TO %I WITH GRANT OPTION', r.privilege, r.col, r.tbl, r.grantee);
        ELSE
          EXECUTE format('GRANT %s (%I) ON public.%I TO %I', r.privilege, r.col, r.tbl, r.grantee);
        END IF;
      END IF;
      IF r.grantor <> v_me THEN
        RESET ROLE;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      RESET ROLE;
      RAISE EXCEPTION '556 rollback: failed to restore % on public.% to % (grantor %): % / % - transaction aborted, snapshot kept',
        r.privilege, r.tbl, r.grantee, r.grantor, SQLSTATE, SQLERRM;
    END;
  END LOOP;
  -- full exact postcondition: every snapshot row must now exist with
  -- its original grantor and grant-option
  SELECT count(*) INTO v_missing
    FROM public._556_revoked_grants g
   WHERE (g.col IS NULL AND NOT EXISTS (SELECT 1 FROM pg_class c
                      JOIN pg_namespace n ON n.oid = c.relnamespace
                      CROSS JOIN LATERAL aclexplode(c.relacl) x
                      JOIN pg_roles ge ON ge.oid = x.grantee
                      JOIN pg_roles go ON go.oid = x.grantor
                      WHERE n.nspname='public' AND c.relname=g.tbl
                        AND ge.rolname=g.grantee AND x.privilege_type=g.privilege
                        AND go.rolname=g.grantor
                        AND x.is_grantable = g.grantable))
      OR (g.col IS NOT NULL AND NOT EXISTS (SELECT 1 FROM pg_attribute a
                      JOIN pg_class c ON c.oid = a.attrelid
                      JOIN pg_namespace n ON n.oid = c.relnamespace
                      CROSS JOIN LATERAL aclexplode(a.attacl) x
                      JOIN pg_roles ge ON ge.oid = x.grantee
                      JOIN pg_roles go ON go.oid = x.grantor
                      WHERE n.nspname='public' AND c.relname=g.tbl AND a.attname=g.col
                        AND ge.rolname=g.grantee AND x.privilege_type=g.privilege
                        AND go.rolname=g.grantor
                        AND x.is_grantable = g.grantable));
  IF v_missing > 0 THEN
    RAISE EXCEPTION '556 rollback: % snapshot rows not restored exactly - transaction aborted, snapshot kept', v_missing;
  END IF;
  -- keep-lists must be gone
  IF (SELECT count(*) FROM pg_attribute a
              JOIN pg_class c ON c.oid = a.attrelid
              JOIN pg_namespace n ON n.oid = c.relnamespace
              CROSS JOIN LATERAL aclexplode(a.attacl) x
              JOIN pg_roles ge ON ge.oid = x.grantee
             WHERE n.nspname='public'
               AND c.relname IN ('merchants','products','service_providers')
               AND ge.rolname IN ('anon','authenticated')
               AND x.privilege_type = 'SELECT')
     <> (SELECT count(*) FROM public._556_revoked_grants WHERE col IS NOT NULL) THEN
    RAISE EXCEPTION '556 rollback: column SELECT grants differ from the snapshot - transaction aborted, snapshot kept';
  END IF;
END $$;
-- reached only when the postconditions passed
-- re-pin products to the restored (pre-556) surface so the 471 pin check passes again
INSERT INTO public.cashier_policy_pins(table_name, pin)
VALUES ('products', public._cashier_policy_set_md5('products'))
ON CONFLICT (table_name) DO UPDATE SET pin = EXCLUDED.pin, pinned_at = now();
DROP TABLE IF EXISTS public._556_revoked_grants;
DROP TABLE IF EXISTS public._556_view_snapshot;

COMMIT;
