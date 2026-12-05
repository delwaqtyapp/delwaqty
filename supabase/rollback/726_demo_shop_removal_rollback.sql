-- Rollback for 726: the demo-shop removal tool (hide + delete) goes away.
--
-- WARNING: after this rollback demo shops can no longer be hidden/restored
-- or purged completely (only the 523 admin_delete_merchant path remains),
-- and the is_demo / is_demo_hidden marks are lost. Any shop purged while
-- 726 was live stays purged — a rollback cannot resurrect deleted rows.
-- Hidden shops become visible again in merchants_public (the view is
-- restored to its pre-726 shape, 673's pinned definition). Run as the
-- migration owner (postgres). No top-level BEGIN/COMMIT.

DO $rollback726$
BEGIN
  DROP FUNCTION IF EXISTS public.admin_restore_demo_merchant(uuid);
  DROP FUNCTION IF EXISTS public.admin_hide_demo_merchant(uuid);
  DROP FUNCTION IF EXISTS public.admin_purge_demo_merchant(uuid, text);
  DROP FUNCTION IF EXISTS public.admin_set_merchant_demo(uuid, boolean);
  -- merchants_public back to its pre-726 shape (673's pinned definition:
  -- 22 columns incl. the 526 busy_until expression + fulfillment_type,
  -- no hide term). CREATE OR REPLACE VIEW keeps the live grants.
  CREATE OR REPLACE VIEW public.merchants_public
  WITH (security_barrier = true) AS
  SELECT id, name, type, status, description, logo_url, cover_url, phone,
         address, latitude, longitude, rating, total_reviews, total_orders,
         delivery_fee, min_order, delivery_time_min, is_featured, is_open,
         created_at, updated_at,
         CASE WHEN busy_until > now() THEN busy_until ELSE NULL::timestamp with time zone END AS busy_until,
         fulfillment_type
    FROM public.merchants
   WHERE status = 'active';
  ALTER TABLE public.merchants DROP COLUMN IF EXISTS is_demo_hidden;
  ALTER TABLE public.merchants DROP COLUMN IF EXISTS is_demo;
END
$rollback726$;
