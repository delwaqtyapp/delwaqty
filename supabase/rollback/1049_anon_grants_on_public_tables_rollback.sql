-- Rollback for 1049. Restores the exact production grant set of 2026-12-07.
--
-- production, before 1049:
--   spatial_ref_sys     anon: SELECT, INSERT, UPDATE, DELETE
--   geometry_columns    anon: SELECT, INSERT, UPDATE, DELETE
--   geography_columns   anon: SELECT, INSERT, UPDATE, DELETE
--   order_items         anon: SELECT
--
-- service_reviews and restaurant_settings are untouched by 1049, so they are
-- untouched here.

GRANT INSERT, UPDATE, DELETE ON public.spatial_ref_sys TO anon;
GRANT INSERT, UPDATE, DELETE ON public.geometry_columns TO anon;
GRANT INSERT, UPDATE, DELETE ON public.geography_columns TO anon;
GRANT SELECT ON public.order_items TO anon;
