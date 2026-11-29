-- Rollback for 517 (manual). No BEGIN/COMMIT. Sets name_en back to NULL for every row written by 517
-- (backup batch '517'); WARNING: it also clears a name_en edited by hand after 517 ran.
DELETE FROM public.geo_aliases WHERE source IN ('geonames_517', 'osm_517');
UPDATE public.regions r SET name_en = NULL
  FROM public.regions_name_fix_backup b
 WHERE b.id = r.id AND b.batch = '517';
