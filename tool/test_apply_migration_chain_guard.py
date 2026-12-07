"""The chain tool's disposable-target guard: the one thing that matters is that it
refuses.

The guard exists because some files in the tree carry their own BEGIN/COMMIT, and the
registry row for each of them is written after the file commits, in a second
transaction. On a database that will be discarded that window costs nothing. On one
that will not, a failure between the two leaves the schema applied with no row, and
the next run sees a number above the high-water and applies the file again.

`58` is the figure this tool's own header was written with. It is not a number this
test measures, and the guard does not present it as one: the guard prints the
enumeration of the files on the chain, and that enumeration is the evidence. Nothing
here asserts that 58 is still the count.

`owns_transaction` is stubbed in the end-to-end cases because the applier's parser is
what answers it, that parser is not the subject here, and a test that needed it would
fail on a machine without pglast rather than on a broken guard. psql is stubbed so a
passing run cannot reach a database.
"""

import io
import os
import shutil
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from types import SimpleNamespace

import apply_migration_chain as chain

REMOTE = "postgresql://postgres:pw@db.example.com:5432/postgres"


class DisposableTargetTest(unittest.TestCase):
    def test_a_local_host_is_disposable(self):
        for target in ("postgresql://postgres@127.0.0.1:54322/postgres",
                       "postgresql://postgres@localhost:54322/postgres"):
            established, why = chain.disposable_target(target)
            self.assertTrue(established, "%s: %s" % (target, why))

    def test_a_unix_socket_directory_is_disposable(self):
        established, why = chain.disposable_target(
            "postgresql://postgres@/postgres?host=/var/run/postgresql")
        self.assertTrue(established, why)

    def test_a_remote_host_is_refused_and_the_reason_names_it(self):
        established, why = chain.disposable_target(REMOTE)
        self.assertFalse(established)
        self.assertIn("db.example.com", why)

    def test_the_management_api_route_is_never_disposable(self):
        established, why = chain.disposable_target("project:abcdefghijklmnop")
        self.assertFalse(established)
        self.assertIn("management API", why)


def named(filename):
    """The two attributes the refusal reads off a migration: its stem and its filename."""
    return SimpleNamespace(name=filename[:-4], path=SimpleNamespace(name=filename))


class RefusalSentenceTest(unittest.TestCase):
    OWN = [named("000_baseline.sql"), named("471_staff_roles.sql")]

    def sentence(self, own=None, total=417):
        return chain.own_transaction_refusal(own or self.OWN, total, REMOTE,
                                            "host db.example.com, which is not this machine")

    def test_it_names_every_file_rather_than_counting_them_silently(self):
        text = self.sentence()
        for migration in self.OWN:
            self.assertIn(migration.name, text)

    def test_it_quotes_the_header_figure_and_the_total(self):
        text = self.sentence()
        self.assertIn("58", text)
        self.assertIn("417", text)

    def test_it_carries_no_subtracted_figure(self):
        text = self.sentence()
        self.assertNotIn(str(417 - len(self.OWN)), text)

    def test_it_states_the_assumption_the_per_file_guarantee_rests_on(self):
        text = self.sentence()
        self.assertIn("ON_ERROR_STOP=1", text)
        self.assertIn("unverified", text)


class GuardThroughMainTest(unittest.TestCase):
    def setUp(self):
        root = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, root, True)
        # The applier refuses a path outside supabase/migrations, so the fixture is
        # built where the tool expects a migration to live rather than in a bare temp dir.
        self.dir = os.path.join(root, "supabase", "migrations")
        os.makedirs(self.dir)
        with open(os.path.join(self.dir, "1088_guard_fixture.sql"), "w",
                  encoding="utf-8") as handle:
            handle.write("BEGIN;\nSELECT 1;\nCOMMIT;\n")
        # resolve_input only vouches for a path under the applier's MIGRATIONS_DIR, so
        # the fixture dir is handed to the applier as that directory for this test.
        self.addCleanup(setattr, chain.am, "MIGRATIONS_DIR", chain.am.MIGRATIONS_DIR)
        chain.am.MIGRATIONS_DIR = self.dir
        self.addCleanup(setattr, chain, "owns_transaction", chain.owns_transaction)
        chain.owns_transaction = lambda migration: True

    def run_main(self, argv):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            try:
                code = chain.main(["--dir", self.dir] + argv)
            except SystemExit as stop:
                return stop.code, out.getvalue(), err.getvalue()
        return code, out.getvalue(), err.getvalue()

    def test_a_non_local_target_is_refused_before_anything_connects(self):
        code, out, err = self.run_main(["--target", REMOTE])
        self.assertIsInstance(code, str)
        self.assertIn("chain: refused:", code)
        self.assertIn("1088_guard_fixture.sql", code)
        self.assertNotIn("applied", out)

    def test_the_flag_lets_the_same_target_through_and_reprints_the_sentence(self):
        calls = []

        def fake_run(argv, **kwargs):
            calls.append(argv)
            return SimpleNamespace(returncode=0, stderr="", stdout="")

        for module, name, stub in (
                (chain.subprocess, "run", fake_run),
                (chain.am, "transport_for", lambda target: SimpleNamespace(url=target)),
                (chain.am, "prove_target", lambda transport: ("db", "server", "user"))):
            self.addCleanup(setattr, module, name, getattr(module, name))
            setattr(module, name, stub)

        code, out, err = self.run_main(["--target", REMOTE, "--allow-own-transaction"])
        self.assertEqual(code, 0, err)
        self.assertIn("chain: refused:", out)
        self.assertIn("applied 1 migration", out)
        self.assertEqual(len(calls), 1)


if __name__ == "__main__":
    unittest.main()
