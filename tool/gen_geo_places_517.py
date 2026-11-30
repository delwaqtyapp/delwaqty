#!/usr/bin/env python3
"""Builds migration 517 (OSM hotels/resorts/tourist villages -> geo_places) from an Overpass dump.
Usage: gen_geo_places_517.py OSM_JSON OUT_CSV OUT_SQL
Query used (Overpass, 2026-11-30): area["ISO3166-1"="EG"]; nwr["tourism"~"^(resort|hotel)$"]["name"]; out center tags;
Rules: both name:ar (Arabic script) and name:en (Latin); English name has 2+ words or a lodging word; digits only with 3+ words;
Arabic/English brand tokens must agree; reviewer drops and fixes below; same English name within ~300 m keeps the first ref."""
import csv, difflib, json, re, sys

AR = re.compile(r'[\u0600-\u06FF]')
LAT = re.compile(r"^[A-Za-z][A-Za-z0-9 &'.\-,()]+$")
LODGING = re.compile(r'\b(hotel|resort|lodge|inn|hostel|camp|villa|villas|suites?|palace|village|beach|residence)\b', re.I)
DROP = set('''way/775174892 node/7014933688 node/308178426 node/4314492990 node/6715082485 node/4266796119
node/4563419799 node/6699036485 way/321326104 way/99406637 way/177905649 way/39411085 way/99803116
node/4515942290 way/314374417 way/767656909 node/4471000492 node/4612718896 way/25687905 way/227488413 way/377216127
way/99771290 way/98558230 node/14071456462 way/25563233'''.split())  # way/98558230 = same Sheraton Dreamland as node/3106812017
# Arabic and English name different places (code reviewer); matched by Arabic+English text, refs are not stable for these.
DROP_PAIRS = [('حياة ريجنسي', 'Park Regency'), ('سوفيتل', 'Mosaique'), ('أواسيس', 'Jaz Pyramids'),
              ('سندباد بيتش', 'Serry Beach'), ('آرين', "Cook's Club")]
DROP_EN = {'El Samaka Beach', 'Farah 1'}
FIX_EN = {'relation/17173739': 'Helnan Palestine Hotel', 'way/1221946920': 'Lavanaula Hotel'}
FIX_AR = {'node/1892479020': 'فندق اخناتون'}
BRANDS = [('hilton', 'هيلتون'), ('sheraton', 'شيراتون'), ('marriott', 'ماريوت'), ('hyatt', 'حياة|هيات'),
          ('sofitel', 'سوفيتل'), ('novotel', 'نوفوتيل'), ('movenpick', 'موفنبيك|موڤنبيك|موفينبيك'),
          ('rixos', 'ريكسوس'), ('kempinski', 'كمبينسكي'), ('ritz', 'ريتز'), ('fairmont', 'فيرمونت'),
          ('intercontinental', 'انتركونتيننتال|إنتركونتيننتال'), ('holiday inn', 'هوليداي'),
          ('radisson', 'راديسون'), ('steigenberger', 'شتايجنبرجر|ستيجنبرجر'), ('pyramisa', 'بيراميزا'),
          ('albatros', 'البتروس|ألباتروس'), ('mercure', 'ميركيور'), ('ibis', 'ايبيس|إيبيس'),
          ('swissotel', 'سويس'), ('four seasons', 'فور سيزونز'), ('jaz', 'جاز'), ('barcelo', 'برشلونة|بارسيلو')]


# Arabic-vs-English consonant skeleton check (lenient: half of the English words must sound like an Arabic word).
# Rows that fail and are true translations are listed in TRANSLATION_OK after manual review.

M={'ا':'','أ':'','إ':'','آ':'','ء':'','ئ':'','ؤ':'','ب':'b','ت':'t','ث':'t','ج':'g','ح':'h','خ':'k','د':'d','ذ':'d','ر':'r','ز':'z','س':'s','ش':'s','ص':'s','ض':'d','ط':'t','ظ':'z','ع':'','غ':'g','ف':'f','ق':'k','ك':'k','ل':'l','م':'m','ن':'n','ه':'h','ة':'','و':'','ي':'','ى':'','پ':'b','ڤ':'f','ڨ':'g','چ':'g','گ':'g'}
def ask(w): return ''.join(M.get(c,'') for c in w)
EQ={'c':'k','q':'k','j':'g','x':'ks','p':'b','v':'f','w':'','y':'','a':'','e':'','i':'','o':'','u':'','h':'h','z':'z'}
def esk(w):
    w=w.lower(); w=w.replace('ph','f').replace('sh','s').replace('ch','s').replace('th','t').replace('kh','k').replace('gh','g').replace('ck','k')
    return ''.join(EQ.get(c,c) for c in w if c.isalpha())
STOP={'hotel','resort','inn','lodge','the','and','of','el','al','beach','village','hostel','camp','suites','suite','palace','residence','villa','villas','sea','club','by','in','at','de','di','&'}
def sound_ok(ar,en):
    aw=[ask(w) for w in re.split(r'[\s\-]+',ar)]; aw=[a for a in aw if a]
    ew=[esk(w) for w in re.split(r"[\s\-,()&.']+",en) if w.lower() not in STOP and w]
    ew=[e for e in ew if e]
    if not ew: return True
    hit=0
    for e in ew:
        best=max([difflib.SequenceMatcher(None,e,a).ratio() for a in aw]+[0])
        if best>=0.6 or len(e)<=2: hit+=1
    return hit/len(ew)>=0.5

TRANSLATION_OK = {'node/345178106', 'node/366451946', 'node/5784657563', 'way/1560551129', 'way/83688273'}


def brand_ok(ar, en):
    el = en.lower()
    for b, arx in BRANDS:
        in_en = b in el
        in_ar = re.search(arx, ar) is not None
        if in_en != in_ar and (in_en or in_ar):
            # brand named on one side only: fine if the other side has no brand at all
            other = [bb for bb, ax in BRANDS if bb != b and ((bb in el) if in_ar else re.search(ax, ar))]
            if other:
                return False
    for b, arx in BRANDS:
        if re.search(arx, ar) and b not in el and any(bb in el for bb, _ in BRANDS):
            return False
    return True


def cap(en):
    ws = en.split(' ')
    return ' '.join(w if (w.isupper() and len(w) > 1) or (w[:1].isupper()) else w[:1].upper() + w[1:] for w in ws)


def typ(ar, en):
    if re.search(r'village', en, re.I) or ar.startswith('قرية'):
        return 'tourist_village'
    if re.search(r'resort', en, re.I) or ar.startswith('منتجع'):
        return 'resort'
    return 'hotel'


HEAD = '-- 517: @N@ hotels, resorts and tourist villages from OpenStreetMap into geo_places (data only, no schema change).\n-- Source: OSM nodes/ways tagged tourism=hotel with BOTH name:ar (Arabic script) and name:en (Latin), pulled via Overpass on 2026-11-30\n-- (ODbL 1.0, attribution already in the in-app credits). Evidence per row: tool/data/geo_places_517_osm_hotels_evidence.csv.\n-- Type: tourist_village if the name says Village/قرية, resort if Resort/منتجع, else hotel. Confidence MEDIUM, source_type SECONDARY VERIFIED.\n-- region_id comes from geo_region_for_point: a polygon hit keeps its unit; an APPROX nearest-point guess falls back to the parent unit, and to the governorate when the nearest unit is more than 10 km away (remote resorts, oases).\n-- Rows that already exist (same source, source_ref) are left alone. Idempotent. No BEGIN/COMMIT: the runner wraps the file.\nDROP TABLE IF EXISTS pg_temp._gp517;\nCREATE TEMP TABLE _gp517 (ref text PRIMARY KEY, type text NOT NULL, name_ar text NOT NULL, name_en text NOT NULL, lat double precision NOT NULL, lon double precision NOT NULL) ON COMMIT DROP;\nINSERT INTO _gp517 (ref, type, name_ar, name_en, lat, lon) VALUES\n'
TAIL = "\nINSERT INTO public.geo_places (id, type, region_id, name_ar, name_en, latitude, longitude, point, source, source_ref,\n                               source_date, source_type, confidence, provenance, license, is_active, metadata)\nSELECT md5('geo_places:osm:' || g.ref)::uuid, g.type,\n       CASE WHEN r.confidence = 'APPROX' AND r.distance_m > 10000 THEN r.governorate_id\n            WHEN r.confidence = 'APPROX' THEN r.parent_region_id ELSE r.region_id END,\n       g.name_ar, g.name_en, g.lat, g.lon,\n       ST_SetSRID(ST_MakePoint(g.lon, g.lat), 4326), 'osm', g.ref, DATE '2026-11-30', 'SECONDARY VERIFIED', 'MEDIUM',\n       jsonb_build_object('source', 'osm', 'source_ref', g.ref, 'batch', '517', 'tags', jsonb_build_array('name:ar', 'name:en')),\n       'ODbL 1.0', true, '{}'::jsonb\n  FROM _gp517 g\n  CROSS JOIN LATERAL public.geo_region_for_point(g.lat, g.lon, 3) r\n WHERE r.region_id IS NOT NULL\nON CONFLICT (source, source_ref) DO NOTHING;\n"


def main(src, out_csv, out_sql):
    els = json.load(open(src))['elements']
    rows, why = [], {}
    def no(k): why[k] = why.get(k, 0) + 1
    for e in els:
        t = e['tags']
        ar = re.sub(r'\s+', ' ', (t.get('name:ar') or '').strip())
        en = re.sub(r'\s+', ' ', (t.get('name:en') or '').strip())
        ref = f"{e['type']}/{e['id']}"
        if not (ar and en and AR.search(ar) and LAT.match(en)): continue
        ar = FIX_AR.get(ref, ar)
        en = cap(FIX_EN.get(ref, en))
        if ref in DROP: no('reviewer_ref'); continue
        if en in DROP_EN: no('reviewer_name'); continue
        if any(a in ar and b.lower() in en.lower() for a, b in DROP_PAIRS): no('ar_en_mismatch'); continue
        words = en.split(' ')
        if len(words) < 2 and not LODGING.search(en): no('single_word'); continue
        if re.search(r'\d', en) and len(words) < 3: no('digit_name'); continue
        if not brand_ok(ar, en): no('brand_mismatch'); continue
        if not sound_ok(ar, en) and ref not in TRANSLATION_OK: no('sound_mismatch'); continue
        lat = e.get('lat') or e['center']['lat']; lon = e.get('lon') or e['center']['lon']
        rows.append(dict(ref=ref, ar=ar, en=en, lat=round(lat, 6), lon=round(lon, 6), stars=t.get('stars') or '', type=typ(ar, en)))
    rows.sort(key=lambda r: r['ref'])
    keep = []
    for r in rows:
        if any(k['en'].lower() == r['en'].lower() and abs(k['lat'] - r['lat']) < 0.003 and abs(k['lon'] - r['lon']) < 0.003 for k in keep):
            no('duplicate_nearby'); continue
        keep.append(r)
    with open(out_csv, 'w', newline='', encoding='utf-8') as f:
        w = csv.writer(f); w.writerow(['ref', 'type', 'name_ar', 'name_en', 'lat', 'lon', 'stars'])
        for r in keep: w.writerow([r['ref'], r['type'], r['ar'], r['en'], r['lat'], r['lon'], r['stars']])
    lit = lambda s: "'" + s.replace("'", "''") + "'"
    vals = ",\n".join(f"  ({lit(r['ref'])}, {lit(r['type'])}, {lit(r['ar'])}, {lit(r['en'])}, {r['lat']}, {r['lon']})" for r in keep)
    open(out_sql, 'w').write(HEAD.replace('@N@', str(len(keep))) + vals + ";\n" + TAIL)
    print(len(keep), why)


if __name__ == '__main__':
    main(*sys.argv[1:4])
