import unittest, pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from regions_en_skeleton import skel_ok

class Skeleton(unittest.TestCase):
    def test_accepts(self):
        for ar, en in [('كفرشبرازنجي', 'Kafr Shubra Zinji'), ('ميتأبوعلي', 'Mit Abu Ali'), ('نجععزوز', 'Nagaa Azzuz')]:
            self.assertTrue(skel_ok(ar, en)[0], (ar, en))
    def test_rejects(self):
        for ar, en in [('طوه', 'Tawwat Bani Ibrahim'), ('كفرالشرفا', 'Ash Shurafa'), ('ميتحبيب', 'Hayy Habib'), ('الدوير', 'Duwayr Ayid')]:
            self.assertFalse(skel_ok(ar, en)[0], (ar, en))
if __name__ == '__main__':
    unittest.main()
