-- Rollback for 515 (manual). WARNING: it overwrites the current name of every 515 row with the
-- pre-515 name, including any manual edit made after 515 ran. No BEGIN/COMMIT. Restores the names saved in the 515 backup batch
-- and drops the 515 aliases. Aliases written by 504 or the source are untouched.
DELETE FROM public.geo_aliases WHERE source = 'geonames_515';
UPDATE public.regions r
   SET name_ar = b.old_name_ar
  FROM public.regions_name_fix_backup b
 WHERE b.id = r.id AND b.batch = '515';
