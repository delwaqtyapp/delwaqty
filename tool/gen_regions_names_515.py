#!/usr/bin/env python3
"""Generate supabase/migrations/515_regions_names_geonames.sql from the reviewed evidence CSV.

Evidence CSV: tool/data/regions_names_515_evidence.csv (tier B = respacing confirmed by a
GeoNames Arabic name within 10 km; tier C = merged 'X و Y' unit, both parts found in GeoNames,
kept as ONE unit with the first name and the other parts as aliases).
"""
import csv, pathlib, sys
root = pathlib.Path(__file__).resolve().parent
rows = list(csv.DictReader(open(root / 'data/regions_names_515_evidence.csv', encoding='utf-8')))
def q(s): return "'" + s.replace("'", "''") + "'"
vals = ',\n'.join(f"  ({q(r['id'])}, {q(r['old_name'])}, {q(r['new_name'])}, {q(r['extra_aliases'])})" for r in rows)
sql = f"""-- 515: regions names, step 2 (evidence-backed respacing and merged units; {len(rows)} rows).
-- Evidence: tool/data/regions_names_515_evidence.csv (GeoNames Egypt dump, Arabic name within 10 km
-- of the COD-AB point). Merged 'X وY' units stay ONE unit (single COD pcode) named with the full
-- spaced phrase; X, Y and the old compact name are aliases. 13 rows whose best GeoNames match is
-- more than 5 km away are held back (tool/data/regions_names_515_second_source_needed.csv).
-- Source credit: GeoNames (https://www.geonames.org), CC BY 4.0; alias source = 'geonames_515'.
-- Plan: one in-app credits line for GeoNames + OpenStreetMap (ODbL) + OCHA COD-AB (CC BY-IGO).
-- Guarded by the old name, so re-runs and later manual edits are never overwritten. The old
-- compact name stays searchable as an alias. Rows with weaker evidence are NOT touched.
-- Backup table and arabic sort key come from 504. No BEGIN/COMMIT: the runner wraps the file.

CREATE TEMP TABLE _fix515 (id uuid PRIMARY KEY, old_name text NOT NULL, new_name text NOT NULL, extra text NOT NULL) ON COMMIT DROP;
INSERT INTO _fix515 (id, old_name, new_name, extra) VALUES
{vals};

INSERT INTO public.regions_name_fix_backup (id, batch, old_name_ar, old_code, old_parent_region_id, old_type, old_metadata)
SELECT r.id, '515', r.name_ar, r.code, r.parent_region_id, r.type, r.metadata
  FROM public.regions r JOIN _fix515 f ON f.id = r.id AND f.old_name = r.name_ar
ON CONFLICT DO NOTHING;

UPDATE public.regions r SET name_ar = f.new_name
  FROM _fix515 f WHERE f.id = r.id AND r.name_ar = f.old_name;

INSERT INTO public.geo_aliases (entity_type, entity_id, alias, lang, is_primary, source)
SELECT 'region', f.id, a.alias, 'ar', false, 'geonames_515'
  FROM _fix515 f
  JOIN public.regions r ON r.id = f.id AND r.name_ar = f.new_name
  CROSS JOIN LATERAL (
    SELECT f.new_name AS alias
    UNION SELECT f.old_name
    UNION SELECT btrim(x) FROM unnest(string_to_array(f.extra, '|')) AS x WHERE btrim(x) <> ''
  ) AS a
ON CONFLICT (entity_type, entity_id, alias, lang) DO NOTHING;
"""
out = root.parent / 'supabase/migrations/515_regions_names_geonames.sql'
out.write_text(sql, encoding='utf-8')
print(out, len(rows))
