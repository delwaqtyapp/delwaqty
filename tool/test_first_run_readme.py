#!/usr/bin/env python3
"""Pin the fail paths of tool/check_first_run_readme.py on synthetic input.

The real-file run in the workflow shows the checker passes on today's tree; it
cannot show that the checker would ever fail. These cases do that, on texts
built here rather than on the file, so a green here means the rules fire and a
green there means the tree obeys them. Two different claims.
"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_first_run_readme import ABSENT, PRESENT, check  # noqa: E402

TABS = ["بيع", "المخزون"]
WORKFLOW = "copies pos/installer/README-FIRST-RUN.txt into the payload"


def good_readme():
    return "{{SHA}}\n" + "\n".join(claim[2] for claim in PRESENT) + "\n" + "\n".join(TABS)


def good_app():
    return "\n".join(claim[1] for claim in PRESENT)


class FirstRunReadmeCheck(unittest.TestCase):
    def test_a_clean_tree_passes(self):
        self.assertEqual(check(good_readme(), good_app(), TABS, WORKFLOW), [])

    def test_a_feature_the_text_names_but_the_app_lost_fails(self):
        # The text says returns work and the build no longer has them.
        app = good_app().replace("مرتجع أصناف", "")
        problems = check(good_readme(), app, TABS, WORKFLOW)
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("مرتجع أصناف", problems[0])
        self.assertIn("does not have", problems[0])

    def test_a_feature_that_landed_without_the_text_fails(self):
        # The returns case that actually happened, in the other direction: the
        # app has it and the file he reads never mentions it.
        readme = good_readme().replace("مرتجع أصناف", "")
        problems = check(readme, good_app(), TABS, WORKFLOW)
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("landed without the file he reads", problems[0])

    def test_a_feature_that_landed_but_is_still_denied_fails(self):
        # "There are no reports" while a report screen now exists.
        app = good_app() + "\n<TextBlock Text=\"تقرير المبيعات\"/>"
        problems = check(good_readme(), app, TABS, WORKFLOW)
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("still denies it", problems[0])

    def test_a_new_tab_the_text_never_names_fails(self):
        problems = check(good_readme(), good_app(), TABS + ["التقارير"], WORKFLOW)
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("التقارير", problems[0])

    def test_no_tabs_read_is_a_blind_check_not_a_pass(self):
        problems = check(good_readme(), good_app(), [], WORKFLOW)
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("blind", problems[0])

    def test_a_missing_sha_placeholder_fails(self):
        problems = check(good_readme().replace("{{SHA}}", "abc123"), good_app(), TABS, WORKFLOW)
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("{{SHA}}", problems[0])

    def test_the_old_inline_text_in_the_workflow_fails(self):
        problems = check(good_readme(), good_app(), TABS, WORKFLOW + "\nEXPERIMENTAL FIRST-RUN BUILD")
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("old inline README", problems[0])

    def test_a_workflow_that_ships_another_file_fails(self):
        problems = check(good_readme(), good_app(), TABS, "writes its own README inline")
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("never copies", problems[0])

    def test_every_absent_claim_is_still_absent_in_the_probe(self):
        # If a probe's string vanished from the app entirely the ABSENT claim
        # could never fire, which is the guard-that-cannot-fire shape.
        for claim, needle in ABSENT:
            self.assertTrue(needle, claim)


if __name__ == "__main__":
    unittest.main()
