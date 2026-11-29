-- Rollback for 514: recreates the split row 'كفر الدليل' from the 514 backup and the shared flag on Kom El Nour.
-- No BEGIN/COMMIT. Only meaningful if 514 ran (backup batch '514' present).
INSERT INTO public.regions (id, code, parent_region_id, country_code, type, name_ar, name_en, is_active, metadata)
SELECT b.id, b.old_code, b.old_parent_region_id, 'EG', b.old_type, b.old_name_ar, NULL, TRUE, b.old_metadata
  FROM public.regions_name_fix_backup b
 WHERE b.batch = '514' AND b.id = md5('regions:EG121345:2')::uuid
ON CONFLICT (id) DO NOTHING;
UPDATE public.regions r SET metadata = b.old_metadata
  FROM public.regions_name_fix_backup b
 WHERE b.batch = '514' AND b.id = r.id AND r.id = 'fe37483a-0059-5b53-b0f5-fe3251282c45';
DELETE FROM public.geo_aliases WHERE source = 'name_fix_514';
INSERT INTO public.geo_aliases (entity_type, entity_id, alias, lang, is_primary, source)
VALUES ('region', md5('regions:EG121345:2')::uuid, 'كفر الدليل', 'ar', false, 'name_fix_504'),
       ('region', md5('regions:EG121345:2')::uuid, 'كفرالدليل', 'ar', false, 'name_fix_504'),
       ('region', md5('regions:EG121345:2')::uuid, 'كومالنوروكفرالدليل', 'ar', false, 'name_fix_504')
ON CONFLICT (entity_type, entity_id, alias, lang) DO NOTHING;
