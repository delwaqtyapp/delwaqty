-- 514: Kom El Nour and Kafr El Dalil are ONE official unit, not two villages.
-- Evidence (owner decision 2026-11-30): OCHA COD-AB has one pcode (EG121345), the 2006 census counts
-- "كوم النور وكفر الدليل" together (ar.wikipedia, كوم النور (الدقهلية)), GeoNames lists one populated place
-- "Kom el-Nur wa Kafr el-Dali". 504 had split it; this removes the split row again.
-- The row id fe37483a keeps the name 'كوم النور' and the polygon; every name stays searchable as an alias.
-- Aborts (ROLLBACK_BLOCKED) if anything references the removed row, in any uuid column of any public table
-- (FK or not). Idempotent: does nothing when the split row is already gone. No BEGIN/COMMIT.
DO $$
DECLARE
  v_split uuid := md5('regions:EG121345:2')::uuid;
  v_keep uuid := 'fe37483a-0059-5b53-b0f5-fe3251282c45';
  c record;
  n bigint;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.regions WHERE id = v_split) THEN
    RETURN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.regions WHERE id = v_keep AND code = 'EG-ADM3-121345') THEN
    RAISE EXCEPTION 'KEEP_ROW_MISSING';
  END IF;

  -- reference scan: every uuid column of every public base table
  FOR c IN
    SELECT col.table_name, col.column_name
      FROM information_schema.columns col
      JOIN information_schema.tables t
        ON t.table_schema = col.table_schema AND t.table_name = col.table_name
       AND t.table_type = 'BASE TABLE'
     WHERE col.table_schema = 'public' AND col.data_type = 'uuid'
       AND NOT (col.table_name = 'regions' AND col.column_name = 'id')
       AND NOT (col.table_name = 'regions_name_fix_backup' AND col.column_name = 'id')
       AND NOT (col.table_name = 'geo_aliases' AND col.column_name = 'entity_id')
  LOOP
    EXECUTE format('SELECT count(*) FROM public.%I WHERE %I = $1', c.table_name, c.column_name)
      INTO n USING v_split;
    IF n > 0 THEN
      RAISE EXCEPTION 'ROLLBACK_BLOCKED: % rows in %.% reference the split village',
        n, c.table_name, c.column_name;
    END IF;
  END LOOP;

  INSERT INTO public.regions_name_fix_backup
    (id, batch, old_name_ar, old_code, old_parent_region_id, old_type, old_metadata)
  SELECT id, '514', name_ar, code, parent_region_id, type, metadata
    FROM public.regions WHERE id = v_split
  ON CONFLICT DO NOTHING;
  INSERT INTO public.regions_name_fix_backup
    (id, batch, old_name_ar, old_code, old_parent_region_id, old_type, old_metadata)
  SELECT id, '514', name_ar, code, parent_region_id, type, metadata
    FROM public.regions WHERE id = v_keep
  ON CONFLICT DO NOTHING;

  -- all names of the unit stay searchable on the kept row
  INSERT INTO public.geo_aliases (entity_type, entity_id, alias, lang, is_primary, source)
  SELECT 'region', v_keep, a.alias, 'ar', false, 'name_fix_514'
    FROM (SELECT alias FROM public.geo_aliases WHERE entity_type = 'region' AND entity_id = v_split
          UNION VALUES ('كوم النور وكفر الدليل'), ('كفر الدليل'), ('كفرالدليل')) AS a(alias)
  ON CONFLICT (entity_type, entity_id, alias, lang) DO NOTHING;
  DELETE FROM public.geo_aliases WHERE entity_type = 'region' AND entity_id = v_split;

  DELETE FROM public.regions WHERE id = v_split;

  -- no longer a shared polygon: the unit is one village, HIGH inside its polygon
  UPDATE public.regions
     SET metadata = coalesce(metadata, '{}'::jsonb) - 'shared_coordinates' - 'split_from'
   WHERE id = v_keep;
END $$;
