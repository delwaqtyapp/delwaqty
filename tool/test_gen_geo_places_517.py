import csv, os, unittest
import gen_geo_places_517 as g

CSV = os.path.join(os.path.dirname(__file__), 'data', 'geo_places_517_osm_hotels_evidence.csv')


class Gen517(unittest.TestCase):
    def test_brand_mismatch_dropped(self):
        self.assertFalse(g.brand_ok('سوفيتل', 'Mosaique Beach Resort'))
        self.assertTrue(g.brand_ok('هيلتون الغردقة', 'Hilton Hurghada Resort'))

    def test_evidence_rows_clean(self):
        rows = list(csv.DictReader(open(CSV, encoding='utf-8')))
        self.assertGreater(len(rows), 100)
        refs = [r['ref'] for r in rows]
        self.assertEqual(len(refs), len(set(refs)))
        for r in rows:
            self.assertNotIn(r['ref'], g.DROP)
            self.assertTrue(g.brand_ok(r['name_ar'], r['name_en']), r['ref'])
            self.assertTrue(g.sound_ok(r['name_ar'], r['name_en']) or r['ref'] in g.TRANSLATION_OK, r['ref'])
            self.assertFalse(r['name_en'] == r['name_en'].lower())


if __name__ == '__main__':
    unittest.main()
