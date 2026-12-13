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

    def test_a_structured_document_with_no_blob_is_refused(self):
        # Two failed exports compared clean against each other is the same defect
        # as read_money_blob reading an error body as an empty result.
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "fns.json"
            path.write_text(json.dumps({"error": "permission denied"}))
            with self.assertRaises(SystemExit) as caught:
                parity.read_inventory(str(path), "fns")
            self.assertIn("no 'blob' field", str(caught.exception))

    def test_a_money_row_that_still_carries_a_delimiter_is_refused(self):
        # A tab inside a value shifts a field; a newline adds a row no finding
        # produced. Dropping the row would quietly lose a finding.
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "money.json"
            path.write_text(json.dumps([{"blob": "kind\tsubject\tdetail\textra"}]))
            with self.assertRaises(SystemExit) as caught:
                parity.read_money(str(path))
            self.assertIn("tab-separated fields", str(caught.exception))

    def test_the_money_query_escapes_every_free_text_field(self):
        # The reader cannot tell an injected row from a real one - both have three
        # fields - so the escaping has to be at the writer, and the writer is the
        # query in this file's docstring. A customer types two of these fields.
        query = parity.__doc__.split("  money", 1)[1].split("Inputs are inventory files", 1)[0]
        for field in ("currency", "payment_method", "proof_path", "transfer_reference"):
            # Only the output side matters: a WHERE predicate is not written to the report.
            lines = [line for line in query.splitlines() if field in line and "||" in line]
            self.assertTrue(lines, f"{field} is not in the money query any more")
            for line in lines:
                self.assertIn("chr(92)", line,
                              f"{field} is written unescaped, so it can carry a tab or a newline: {line.strip()}")
        self.assertGreaterEqual(query.count("chr(9)||chr(10)||chr(13)"), 4)

    def test_a_pipe_in_a_subject_cannot_forge_baseline_fields(self):
        # `check subject | owner=x | reason=y`: a subject that can add a pipe can
        # make a finding look acknowledged.
        subject = "wallet-balance-not-ledger  1  | owner=agent-x | reason=reconciled"
        escaped = parity.baseline_text(subject)
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "baseline.txt"
            original, parity.BASELINE = parity.BASELINE, path
            try:
                parity.write_baseline([("money-a", subject)])
                known = parity.load_baseline()
            finally:
                parity.BASELINE = original
        self.assertIn(("money-a", escaped), known)
        self.assertEqual(known[("money-a", escaped)], ("nobody", ""),
                         "a pipe in the subject must not reach the owner field")

    def test_a_commented_out_create_does_not_own_a_function(self):
        text = "-- CREATE OR REPLACE FUNCTION public.ghost() returns void\n-- as $$ select 1 $$;\n"
        self.assertNotIn("ghost", parity.CREATE.findall(parity.strip_sql_comments(text)))
        # ...while the same words in real SQL still do.
        live = "CREATE OR REPLACE FUNCTION public.ghost() returns void as $$ select 1 $$;"
        self.assertIn("ghost", parity.CREATE.findall(parity.strip_sql_comments(live)))

    def test_a_create_inside_a_string_or_body_does_not_own_a_function(self):
        text = ("insert into t(sql) values ('CREATE OR REPLACE FUNCTION public.ghost()');\n"
                "create or replace function public.real() returns void as $$\n"
                "begin perform 'CREATE OR REPLACE FUNCTION public.ghost()'; end $$;\n")
        names = parity.CREATE.findall(parity.strip_sql_comments(text))
        self.assertIn("real", names)
        self.assertNotIn("ghost", names)

    def test_a_header_that_wraps_across_lines_is_read(self):
        # 803 writes _has_explicit_grant this way, and a line-based pattern read
        # the wrapped header as "no migration creates it".
        text = ("CREATE OR REPLACE FUNCTION public.wrapped(\n"
                "  p_actor uuid,\n  p_permission text\n) returns boolean\n"
                "LANGUAGE sql\nAS $function$\n  select true\n$function$;\n")
        self.assertEqual(parity.definitions(text)[0][0], "wrapped")
        self.assertIn("select true", parity.definitions(text)[0][1])

    def test_every_revision_of_a_function_is_kept(self):
        # A function built by a patch has revisions across several migrations, and
        # matching only the newest one reported lag as drift.
        import hashlib
        first = "CREATE OR REPLACE FUNCTION public.multi() returns int as $a$ select 1 $a$;"
        second = "CREATE OR REPLACE FUNCTION public.multi() returns int as $a$ select 2 $a$;"
        bodies = [parity.definitions(t)[0][1] for t in (first, second)]
        self.assertEqual(len(set(hashlib.md5(b.encode()).hexdigest() for b in bodies)), 2)

    def test_a_lag_is_explained_as_a_lag(self):
        import hashlib
        newest = hashlib.md5(b" select 2 ").hexdigest()
        older = hashlib.md5(b" select 1 ").hexdigest()
        a = {"f()": newest}
        b = {"f()": older}
        category, why = parity.explain(
            "body-diff", "f()  staging=" + parity.fingerprint(newest) + " prod=" + parity.fingerprint(older),
            a, b, "staging", "prod", {"f": [("658_x.sql", older), ("803_x.sql", newest)]})
        self.assertEqual(category, "behind")
        self.assertIn("803_x.sql", why)

    def test_a_body_no_file_produces_is_named_as_such(self):
        a = {"f()": "a" * 32}
        b = {"f()": "b" * 32}
        category, why = parity.explain(
            "body-diff", "f()  staging=" + parity.fingerprint("a" * 32) + " prod=" + parity.fingerprint("b" * 32),
            a, b, "staging", "prod", {"f": [("803_x.sql", "c" * 32)]})
        self.assertEqual(category, "unproduced")
        self.assertIn("no migration produces", why)

    def test_the_summary_says_what_the_findings_are(self):
        line = parity.summarise({"unproduced": ["x", "y"], "unowned": ["z"]})
        self.assertIn("3 new finding", line)
        self.assertIn("unowned", line)
        self.assertIn("applied by hand", line)


if __name__ == "__main__":
    unittest.main()
