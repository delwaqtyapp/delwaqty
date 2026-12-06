#!/usr/bin/env python3
"""Adversarial tests for check_owner_citations.py.

Every case here is an input that was written to get past the gate. The scanner
was first tested only against comments that were trying to pass, which is why
four holes survived a review: a shortened id, a claim wrapped across a block
comment, an apostrophe that swallowed the rest of a file, and a backslash in a
XAML attribute. Each of those is a case below, and so is the one class of defect
a count cannot see - a baseline that swaps one exemption for another.

Run: python3 scripts/test_check_owner_citations.py
Exit: 0 when every case behaves, 1 otherwise.
"""

import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
CHECKER = os.path.join(HERE, "check_owner_citations.py")

WAMID = ("wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUNBNTMyOUIwOUJFMkYxQUNB"
         "NzhBMEFGOTE3RTA1MzkA")
SHORT = "wamid.HBgMMjAxMDY1ODcyMDcxFQIAEhggQUNB"
RECORD = "record 4fdd032b-94a9-5bf7-94df-d24606745dbe"


def run(root, *args, paths=("supabase/migrations",)):
    proc = subprocess.run(
        [sys.executable, CHECKER, "--root", root, "--paths", *paths, *args],
        capture_output=True, text=True,
    )
    return proc.returncode, proc.stdout + proc.stderr


class Tree:
    def __init__(self):
        self.root = tempfile.mkdtemp(prefix="owner-cite-")
        os.makedirs(os.path.join(self.root, "supabase", "migrations"))

    def sql(self, name, body):
        with open(os.path.join(self.root, "supabase", "migrations", name), "w") as fh:
            fh.write(body)

    def pos(self, name, body):
        d = os.path.join(self.root, "pos")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, name), "w") as fh:
            fh.write(body)

    def close(self):
        shutil.rmtree(self.root, ignore_errors=True)


class Citation(unittest.TestCase):
    def setUp(self):
        self.t = Tree()

    def tearDown(self):
        self.t.close()

    def assertFails(self, *args):
        code, out = run(self.t.root, "--no-baseline", *args)
        self.assertEqual(code, 1, out)

    def assertPasses(self, *args):
        code, out = run(self.t.root, "--no-baseline", *args)
        self.assertEqual(code, 0, out)

    # --- the citation forms the policy allows ------------------------------

    def test_full_id_and_time_passes(self):
        self.t.sql("a.sql", f"-- Owner decision 2026-12-05 14:52:10, {WAMID}\nselect 1;\n")
        self.assertPasses()

    def test_record_reference_and_time_passes(self):
        self.t.sql("a.sql", f"-- Owner decision 2026-12-05 14:52:10, {RECORD}\nselect 1;\n")
        self.assertPasses()

    def test_record_reference_without_time_fails(self):
        self.t.sql("a.sql", f"-- Owner decision on the fee, {RECORD}\nselect 1;\n")
        self.assertFails()

    def test_shortened_id_with_time_fails(self):
        self.t.sql("a.sql", f"-- Owner decision 2026-12-05 14:52:10, {SHORT}\nselect 1;\n")
        self.assertFails()

    def test_ellipsis_id_with_time_fails(self):
        self.t.sql("a.sql", "-- Owner decision 2026-12-05 14:52:10, wamid ...QUNBNTMyOUIw...\nselect 1;\n")
        self.assertFails()

    def test_date_and_source_word_only_fails(self):
        self.t.sql("a.sql", "-- Owner decision 2026-12-03 (owner WhatsApp 21:51)\nselect 1;\n")
        self.assertFails()

    # --- claim granularity -------------------------------------------------

    def test_claim_and_citation_on_separate_line_comments_fails(self):
        self.t.sql("a.sql", f"-- Owner decision 2026-12-05 14:52:10 on the fee.\n-- {WAMID}\nselect 1;\n")
        self.assertFails()

    def test_block_with_citation_inside_passes(self):
        self.t.sql("a.sql", f"/* Owner decision 2026-12-05 14:52:10 on the fee,\n   {WAMID} */\nselect 1;\n")
        self.assertPasses()

    def test_claim_wrapped_across_block_lines_is_checked(self):
        # The claim only exists when its lines are read together, which is why a
        # block is one claim. With no citation anywhere in the block it fails.
        self.t.sql("a.sql", "/* Owner decision 2026-12-05 14:52:10:\n   one commission charge per order. */\nselect 1;\n")
        self.assertFails()

    def test_citation_after_the_block_does_not_count(self):
        self.t.sql("a.sql", f"/* Owner decision 2026-12-05 14:52:10 on the fee */\n-- {WAMID}\nselect 1;\n")
        self.assertFails()

    # --- exemptions --------------------------------------------------------

    def test_all_exempt_clauses_pass(self):
        self.t.sql("a.sql", "-- Not an owner decision; the owner's ruling is still pending.\nselect 1;\n")
        self.assertPasses()

    def test_exempt_assertion_does_not_excuse_the_affirmative_one(self):
        self.t.sql("a.sql", "-- The refund is pending approval and the owner approved the fee waiver on Dec 3 2026.\nselect 1;\n")
        self.assertFails()

    # --- scanners ----------------------------------------------------------

    def test_apostrophe_inside_dollar_quoted_body_does_not_swallow_the_file(self):
        body = ("create function f() returns void as $$\n"
                "  select 'it is fine';\n"
                "$$ language sql;\n"
                "-- Owner decision 2026-12-05 14:52:10 on the fee.\n")
        self.t.sql("a.sql", body)
        self.assertFails()

    def test_xaml_backslash_does_not_escape_the_quote(self):
        body = ('<TextBlock Text="C:\\temp"/>\n'
                '<!-- Owner decision 2026-12-05 14:52:10 on the fee -->\n')
        self.t.pos("a.xaml", body)
        code, out = run(self.t.root, "--no-baseline", paths=("pos",))
        self.assertEqual(code, 1, out)

    def test_csharp_backslash_still_escapes(self):
        body = ('var s = "C:\\\\";\n'
                '// Owner decision 2026-12-05 14:52:10 on the fee.\n')
        self.t.pos("a.cs", body)
        code, out = run(self.t.root, "--no-baseline", paths=("pos",))
        self.assertEqual(code, 1, out)


class Baseline(unittest.TestCase):
    def setUp(self):
        self.t = Tree()
        self.bl = os.path.join(self.t.root, "scripts", "owner-citations-baseline.txt")
        os.makedirs(os.path.dirname(self.bl), exist_ok=True)
        self.t.sql("a.sql", "-- Owner decision 2026-12-05 14:52:10 one.\nselect 1;\n")

    def tearDown(self):
        self.t.close()

    def git(self, *args):
        subprocess.run(["git", "-C", self.t.root, *args], check=True,
                       capture_output=True, text=True)

    def init_repo(self):
        self.git("init", "-q", ".")
        self.git("config", "user.email", "t@example.invalid")
        self.git("config", "user.name", "t")
        code, _ = run(self.t.root, "--baseline", self.bl, "--write-baseline")
        self.assertEqual(code, 0)
        self.git("add", "-A")
        self.git("commit", "-qm", "base")
        self.git("branch", "-M", "master")

    def test_ceiling_is_enforced(self):
        run(self.t.root, "--baseline", self.bl, "--write-baseline")
        code, out = run(self.t.root, "--baseline", self.bl, "--ceiling", "0")
        self.assertEqual(code, 2, out)

    def test_growth_against_the_target_fails(self):
        self.init_repo()
        self.t.sql("b.sql", "-- Owner decision 2026-12-06 06:10:27 two.\nselect 2;\n")
        run(self.t.root, "--baseline", self.bl, "--write-baseline")
        code, out = run(self.t.root, "--baseline", self.bl, "--base-ref", "master")
        self.assertEqual(code, 2, out)
        self.assertIn("new or increased", out)

    def test_substitution_at_constant_count_fails(self):
        # The case a total cannot see: one entry out, one in, same count.
        self.init_repo()
        os.remove(os.path.join(self.t.root, "supabase", "migrations", "a.sql"))
        self.t.sql("b.sql", "-- Owner decision 2026-12-06 06:10:27 two.\nselect 2;\n")
        code, _ = run(self.t.root, "--baseline", self.bl, "--write-baseline")
        self.assertEqual(code, 0)
        code, out = run(self.t.root, "--baseline", self.bl, "--base-ref", "master")
        self.assertEqual(code, 2, out)
        self.assertIn("new or increased", out)

    def test_unresolvable_ref_fails_closed(self):
        self.init_repo()
        code, out = run(self.t.root, "--baseline", self.bl, "--base-ref", "origin/nope")
        self.assertEqual(code, 2, out)

    def test_target_without_a_baseline_is_the_installation_base(self):
        self.init_repo()
        os.remove(self.bl)
        self.git("rm", "-q", "--cached", "scripts/owner-citations-baseline.txt")
        self.git("commit", "-qm", "drop baseline")
        code, _ = run(self.t.root, "--baseline", self.bl, "--write-baseline")
        self.assertEqual(code, 0)
        code, out = run(self.t.root, "--baseline", self.bl, "--base-ref", "master", "--ceiling", "5")
        self.assertEqual(code, 0, out)
        self.assertIn("installation base", out)

    def test_baseline_excerpt_carries_no_id(self):
        self.t.sql("c.sql", f"-- Owner decision 2026-12-05 14:52:10 {WAMID}\nselect 1;\n")
        self.t.sql("d.sql", f"-- Owner decision 2026-12-05 14:52:10 {SHORT}\nselect 1;\n")
        run(self.t.root, "--baseline", self.bl, "--write-baseline")
        with open(self.bl) as fh:
            text = fh.read()
        self.assertNotIn("wamid.", text)
        self.assertNotIn("HBgM", text)


if __name__ == "__main__":
    unittest.main(verbosity=1)
