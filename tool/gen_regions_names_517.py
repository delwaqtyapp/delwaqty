#!/usr/bin/env python3
"""Generate supabase/migrations/517_regions_english_names.sql from the reviewed evidence CSV
tool/data/regions_names_517_english_evidence.csv (high-confidence rows only)."""
import csv, pathlib
root = pathlib.Path(__file__).resolve().parent
rows = list(csv.DictReader(open(root / 'data/regions_names_517_english_evidence.csv', encoding='utf-8')))
def q(s): return "'" + s.replace("'", "''") + "'"
vals = ',\n'.join(
    f"  ({q(r['id'])}, {q(r['en'])}, {q(r['en_alt'])}, {q(r['ref'].split(':')[0])})" for r in rows)
sql = f"""-- 517: English names for villages/areas ({len(rows)} rows, high confidence only).
-- Evidence: tool/data/regions_names_517_english_evidence.csv. A GeoNames or OpenStreetMap place whose
-- Arabic name equals the unit name and lies within 3 km of the COD-AB point (nearest match, a single
-- English variant, or two sources agree). Display name = ASCII form without ayn/hamza marks; the
-- diacritic form is kept as an alias. Rows without a source stay NULL (the app shows the Arabic name).
-- Credits: GeoNames (CC BY 4.0) and OpenStreetMap contributors (ODbL), shown in the app credits line.
-- Guarded: only rows whose name_en is still NULL are written. Backup batch '517' (regions_name_fix_backup,
-- from 504). No BEGIN/COMMIT: the runner wraps the file.

CREATE TEMP TABLE _fix517 (id uuid PRIMARY KEY, new_en text NOT NULL, alt_en text NOT NULL, src text NOT NULL) ON COMMIT DROP;
INSERT INTO _fix517 (id, new_en, alt_en, src) VALUES
{vals};

INSERT INTO public.regions_name_fix_backup (id, batch, old_name_ar, old_code, old_parent_region_id, old_type, old_metadata)
SELECT r.id, '517', r.name_ar, r.code, r.parent_region_id, r.type, r.metadata
  FROM public.regions r JOIN _fix517 f ON f.id = r.id AND r.name_en IS NULL
ON CONFLICT DO NOTHING;

UPDATE public.regions r SET name_en = f.new_en
  FROM _fix517 f WHERE f.id = r.id AND r.name_en IS NULL;

INSERT INTO public.geo_aliases (entity_type, entity_id, alias, lang, is_primary, source)
SELECT 'region', f.id, a.alias, 'en', false, f.src || '_517'
  FROM _fix517 f
  JOIN public.regions r ON r.id = f.id AND r.name_en = f.new_en
  CROSS JOIN LATERAL (VALUES (f.new_en), (f.alt_en)) AS a(alias)
ON CONFLICT (entity_type, entity_id, alias, lang) DO NOTHING;
"""
out = root.parent / 'supabase/migrations/517_regions_english_names.sql'
out.write_text(sql, encoding='utf-8'); print(out, len(rows))
