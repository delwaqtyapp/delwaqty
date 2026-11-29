-- Rollback for 516 (manual). No BEGIN/COMMIT. Sets name_en back to NULL for every row written by 516
-- (backup batch '516'); WARNING: it also clears a name_en edited by hand after 516 ran.
DELETE FROM public.geo_aliases WHERE source IN ('geonames_516', 'osm_516');
UPDATE public.regions r SET name_en = NULL
  FROM public.regions_name_fix_backup b
 WHERE b.id = r.id AND b.batch = '516';
