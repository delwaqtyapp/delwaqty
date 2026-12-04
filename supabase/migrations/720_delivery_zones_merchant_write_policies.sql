-- 720: merchant write policies for delivery_zones (R4-M03).
--
-- The hole: delivery_zones has RLS enabled with ONLY two public SELECT
-- policies in the live baseline (000_baseline.sql:19723-19724:
-- delivery_zones_select_public and dz_view, both FOR SELECT TO public
-- USING (true)). There is no INSERT / UPDATE / DELETE policy for
-- merchants anywhere in supabase/migrations — the only
-- delivery_zones_insert/update/delete policies live in the superseded
-- archive 005_rls_hardening.sql — so a merchant PostgREST insert is
-- denied by RLS even though the table-level grants allow it, and the
-- customer app's DeliveryZoneRepository.createZone 403s for every
-- merchant. The merchant zones screen (same PR) is dead without this
-- file: the repository exists, the screen exists, the write is refused.
--
-- What this file does: adds the three merchant-self write policies,
-- mirroring branches_insert/update/delete_merchant from 359, using the
-- owner-only helper public._is_merchant_owner_only(merchant_id) (no
-- admin pass-through: an admin must not write a merchant's zones by
-- impersonating the merchant; admin zone management, if ever needed,
-- goes through a scoped admin path like 359's offers/products/branches
-- split). The two public SELECT policies are untouched: customers keep
-- reading zones through DeliveryZoneCard.
--
-- Rollback: supabase/rollback/720_delivery_zones_merchant_write_policies_rollback.sql
-- No top-level BEGIN/COMMIT here (the applier wraps the batch).

DO $apply$
BEGIN
  -- ─── A0: pre-image ──────────────────────────────────────────
  IF to_regclass('public.delivery_zones') IS NULL THEN
    RAISE EXCEPTION '720: delivery_zones missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_class
                  WHERE oid = 'public.delivery_zones'::regclass
                    AND relrowsecurity) THEN
    RAISE EXCEPTION '720: delivery_zones has no row level security - pre-image changed';
  END IF;
  IF to_regprocedure('public._is_merchant_owner_only(uuid)') IS NULL THEN
    RAISE EXCEPTION '720: _is_merchant_owner_only(uuid) missing';
  END IF;
  -- the baseline must still be exactly the two public SELECT policies
  IF (SELECT count(*) FROM pg_policies
       WHERE schemaname = 'public' AND tablename = 'delivery_zones') <> 2 THEN
    RAISE EXCEPTION '720: delivery_zones policies changed - expected exactly the 2 baseline SELECT policies';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'delivery_zones_select_public'
                    AND cmd = 'SELECT') THEN
    RAISE EXCEPTION '720: delivery_zones_select_public missing - pre-image changed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'dz_view' AND cmd = 'SELECT') THEN
    RAISE EXCEPTION '720: dz_view missing - pre-image changed';
  END IF;

  -- ─── 1. the three merchant write policies ───────────────────
  -- (359's branches block, same helper, same shapes)
  DROP POLICY IF EXISTS "delivery_zones_insert_merchant" ON public.delivery_zones;
  DROP POLICY IF EXISTS "delivery_zones_update_merchant" ON public.delivery_zones;
  DROP POLICY IF EXISTS "delivery_zones_delete_merchant" ON public.delivery_zones;
  CREATE POLICY "delivery_zones_insert_merchant" ON public.delivery_zones
    FOR INSERT TO authenticated
    WITH CHECK (public._is_merchant_owner_only(merchant_id));
  CREATE POLICY "delivery_zones_update_merchant" ON public.delivery_zones
    FOR UPDATE TO authenticated
    USING (public._is_merchant_owner_only(merchant_id))
    WITH CHECK (public._is_merchant_owner_only(merchant_id));
  CREATE POLICY "delivery_zones_delete_merchant" ON public.delivery_zones
    FOR DELETE TO authenticated
    USING (public._is_merchant_owner_only(merchant_id));

  -- ─── postchecks ─────────────────────────────────────────────
  IF (SELECT count(*) FROM pg_policies
       WHERE schemaname = 'public' AND tablename = 'delivery_zones') <> 5 THEN
    RAISE EXCEPTION '720: expected 5 delivery_zones policies after apply';
  END IF;
  -- (pg_policies renders the predicate text; pin cmd + roles exactly and
  -- the helper call by containment, not by byte equality)
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'delivery_zones_insert_merchant'
                    AND cmd = 'INSERT' AND roles = '{authenticated}'
                    AND position('_is_merchant_owner_only(merchant_id)' in coalesce(with_check, '')) > 0) THEN
    RAISE EXCEPTION '720: delivery_zones_insert_merchant is not the pinned shape';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'delivery_zones_update_merchant'
                    AND cmd = 'UPDATE' AND roles = '{authenticated}'
                    AND position('_is_merchant_owner_only(merchant_id)' in coalesce(qual, '')) > 0
                    AND position('_is_merchant_owner_only(merchant_id)' in coalesce(with_check, '')) > 0) THEN
    RAISE EXCEPTION '720: delivery_zones_update_merchant is not the pinned shape';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'delivery_zones_delete_merchant'
                    AND cmd = 'DELETE' AND roles = '{authenticated}'
                    AND position('_is_merchant_owner_only(merchant_id)' in coalesce(qual, '')) > 0) THEN
    RAISE EXCEPTION '720: delivery_zones_delete_merchant is not the pinned shape';
  END IF;
  -- the public reads must survive the apply untouched
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'delivery_zones_select_public'
                    AND cmd = 'SELECT' AND roles = '{public}') THEN
    RAISE EXCEPTION '720: the public SELECT policy changed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'dz_view'
                    AND cmd = 'SELECT' AND roles = '{public}') THEN
    RAISE EXCEPTION '720: dz_view changed';
  END IF;
END
$apply$;
