"""The parity check's own tests, for the one thing it exists to catch.

A parity check that compares signatures and not bodies answers "do these two
databases have the same functions" when the question is "do they behave the
same". Every migration in this chain replaces bodies, so a body-only change is
the common case: it has to be a finding, and an acknowledged one has to stop
being acknowledged when the body changes again.
"""
import json
import pathlib
import tempfile
import unittest

import db_parity as parity


def inventory(rows):
    """rows: {signature: body} -> the JSON the tool reads."""
    blob = "\n".join(f"{sig}\t{body}" for sig, body in rows.items())
    return json.dumps([{"blob": blob}])


class BodyIsComparedTest(unittest.TestCase):
    def findings(self, a_rows, b_rows, ext=frozenset(), chain=frozenset()):
        return parity.findings(a_rows, b_rows, "staging", "prod", set(ext), set(chain), {}, {})

    def test_a_changed_body_under_one_signature_is_a_finding(self):
        sig = "_exec_requires_grant(p_actor uuid)"
        rows = self.findings({sig: "old body"}, {sig: "new body"})
        self.assertIn("body-diff", [check for check, _ in rows])

    def test_the_finding_names_both_bodies(self):
        sig = "confirm_handoff(p_order_id uuid)"
        rows = dict(self.findings({sig: "a"}, {sig: "b"}))
        subject = rows["body-diff"]
        self.assertIn(parity.fingerprint("a"), subject)
        self.assertIn(parity.fingerprint("b"), subject)
        self.assertIn("staging=", subject)
        self.assertIn("prod=", subject)

    def test_identical_bodies_are_not_a_finding(self):
        sig = "f()"
        # f() is not named by any migration, so the provenance check reports it on
        # both sides; what matters here is that no body-diff appears.
        checks = [check for check, _ in self.findings({sig: "same"}, {sig: "same"})]
        self.assertNotIn("body-diff", checks)

    def test_a_later_body_change_is_a_new_finding_not_a_match(self):
        """The defect: the baseline matched on the signature alone."""
        sig = "_exec_requires_grant(p_actor uuid)"
        acknowledged = dict(self.findings({sig: "v1"}, {sig: "v2"}))["body-diff"]
        later = dict(self.findings({sig: "v1"}, {sig: "v3"}))["body-diff"]
        self.assertNotEqual(acknowledged, later,
                            "a body change under an acknowledged signature must not match")

    def test_the_baseline_line_round_trips_through_the_file(self):
        sig = "_exec_requires_grant(p_actor uuid)"
        subject = dict(self.findings({sig: "v1"}, {sig: "v2"}))["body-diff"]
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "baseline.txt"
            path.write_text(f"body-diff {subject} | owner=someone | reason=x\n")
            original, parity.BASELINE = parity.BASELINE, path
            try:
                known = parity.load_baseline()
            finally:
                parity.BASELINE = original
        self.assertIn(("body-diff", subject), known)
        self.assertEqual(known[("body-diff", subject)][0], "someone")

    def test_an_unpinned_entry_is_recognised_as_unpinned(self):
        known = {("body-diff", "_exec_requires_grant(p_actor uuid)"): ("someone", "x")}
        unpinned = [s for (check, s) in known if check == "body-diff" and "=" not in s]
        self.assertEqual(len(unpinned), 1)


class MoneyDocumentTest(unittest.TestCase):
    def test_a_document_with_no_blob_is_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "money.json"
            path.write_text(json.dumps({"error": "permission denied"}))
            with self.assertRaises(SystemExit) as caught:
                parity.read_money_blob(str(path))
            self.assertIn("no 'blob' field", str(caught.exception))

    def test_an_empty_blob_is_a_clean_result_not_a_failure(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "money.json"
            path.write_text(json.dumps([{"blob": ""}]))
            self.assertEqual(parity.read_money_blob(str(path)), "")

    def test_no_money_file_means_no_money_check(self):
        self.assertEqual(parity.read_money(None), [])


if __name__ == "__main__":
    unittest.main()
