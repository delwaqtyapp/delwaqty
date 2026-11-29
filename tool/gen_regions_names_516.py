#!/usr/bin/env python3
"""Generate supabase/migrations/516_regions_english_names.sql from the reviewed evidence CSV
tool/data/regions_names_516_english_evidence.csv (high-confidence rows only)."""
import csv, pathlib, sys
root = pathlib.Path(__file__).resolve().parent
rows = list(csv.DictReader(open(root / 'data/regions_names_516_english_evidence.csv', encoding='utf-8')))
sys.path.insert(0, str(root))
from regions_en_skeleton import skel_ok

# Hard rules (reviewer findings #659-#662): a row that breaks one stops the generator.
refs = {}
for r in rows:
    ok, d = skel_ok(r['ar'], r['en'])
    assert ok, f"skeleton mismatch {r['ar']} / {r['en']} (distance {d})"
    assert r['ref'] not in refs, f"source ref {r['ref']} used by two units"
    refs[r['ref']] = r['id']
    assert float(r['km']) <= 3.0, f"distance over 3 km: {r['ar']}"
    assert r['en'].replace(' ', '').isalpha() and r['en'][0].isupper() and '-' not in r['en'], r['en']
    assert all(w[:1].isupper() for w in r['en'].split()), f"style: {r['en']}"

def q(s): return "'" + s.replace("'", "''") + "'"
vals = ',\n'.join(
    f"  ({q(r['id'])}, {q(r['en'])}, {q(r['en_alt'])}, {q(r['ref'].split(':')[0])})" for r in rows)
sql = f"""-- 516: English names for villages/areas ({len(rows)} rows, high confidence only).
-- Evidence: tool/data/regions_names_516_english_evidence.csv. A GeoNames or OpenStreetMap place whose
-- Arabic name equals the unit name and lies near the COD-AB point (2 km for one source, 3 km when
-- GeoNames and OSM agree; one English variant; a source id is used by one unit only; consonant-skeleton
-- check against the Arabic name; no duplicate English name under one parent). Display name = ASCII form
-- without ayn/hamza marks, capitalised words, no hyphens; the diacritic form is kept as an alias. Rows without a source stay NULL (the app shows the Arabic name).
-- Credits: GeoNames (CC BY 4.0) and OpenStreetMap contributors (ODbL), shown in the app credits line.
-- Guarded: only rows whose name_en is still NULL are written. Backup batch '516' (regions_name_fix_backup,
-- from 504). No BEGIN/COMMIT: the runner wraps the file.

CREATE TEMP TABLE _fix516 (id uuid PRIMARY KEY, new_en text NOT NULL, alt_en text NOT NULL, src text NOT NULL) ON COMMIT DROP;
INSERT INTO _fix516 (id, new_en, alt_en, src) VALUES
{vals};

INSERT INTO public.regions_name_fix_backup (id, batch, old_name_ar, old_code, old_parent_region_id, old_type, old_metadata)
SELECT r.id, '516', r.name_ar, r.code, r.parent_region_id, r.type, r.metadata
  FROM public.regions r JOIN _fix516 f ON f.id = r.id AND r.name_en IS NULL
ON CONFLICT DO NOTHING;

UPDATE public.regions r SET name_en = f.new_en
  FROM _fix516 f WHERE f.id = r.id AND r.name_en IS NULL;

INSERT INTO public.geo_aliases (entity_type, entity_id, alias, lang, is_primary, source)
SELECT 'region', f.id, a.alias, 'en', false, f.src || '_516'
  FROM _fix516 f
  JOIN public.regions r ON r.id = f.id AND r.name_en = f.new_en
  CROSS JOIN LATERAL (VALUES (f.new_en), (f.alt_en)) AS a(alias)
ON CONFLICT (entity_type, entity_id, alias, lang) DO NOTHING;
"""
out = root.parent / 'supabase/migrations/516_regions_english_names.sql'
out.write_text(sql, encoding='utf-8'); print(out, len(rows))
