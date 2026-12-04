-- Rollback for 720: drops the three merchant write policies on
-- delivery_zones, restoring the baseline state (the two public SELECT
-- policies only; merchant writes denied by RLS again).
--
-- WARNING: after this rollback the merchant zones screen can read zones
-- but every create / edit / delete fails with a 403 again (R4-M03 as
-- found). That is the pre-720 behaviour, restored deliberately.
--
-- Run as the migration owner (postgres). No top-level BEGIN/COMMIT.

DROP POLICY IF EXISTS "delivery_zones_insert_merchant" ON public.delivery_zones;
DROP POLICY IF EXISTS "delivery_zones_update_merchant" ON public.delivery_zones;
DROP POLICY IF EXISTS "delivery_zones_delete_merchant" ON public.delivery_zones;

DO $post$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_policies
              WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                AND policyname LIKE 'delivery_zones_%_merchant') THEN
    RAISE EXCEPTION '720 rollback: a merchant write policy is still present';
  END IF;
  IF (SELECT count(*) FROM pg_policies
       WHERE schemaname = 'public' AND tablename = 'delivery_zones') <> 2 THEN
    RAISE EXCEPTION '720 rollback: expected exactly the 2 baseline SELECT policies';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'delivery_zones_select_public'
                    AND cmd = 'SELECT') THEN
    RAISE EXCEPTION '720 rollback: delivery_zones_select_public is gone';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies
                  WHERE schemaname = 'public' AND tablename = 'delivery_zones'
                    AND policyname = 'dz_view' AND cmd = 'SELECT') THEN
    RAISE EXCEPTION '720 rollback: dz_view is gone';
  END IF;
END
$post$;
