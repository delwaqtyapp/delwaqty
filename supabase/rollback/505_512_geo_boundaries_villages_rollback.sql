-- Rollback for 505-512: removes the village/area polygons (level 3, source ocha-hdx-cod-ab). Level 1-2 rows are untouched. Apply the 513 rollback first.
DELETE FROM public.geo_admin_boundaries WHERE level = 3 AND source = 'ocha-hdx-cod-ab';
