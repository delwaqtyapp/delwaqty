#!/usr/bin/env python3
"""A mutation proof: a test that has never failed has asserted nothing.

WHAT IT DOES. Given a migration, the inverse that undoes it, and a test, it runs
three phases against one database:

  1. apply the migration, run the test, require it to PASS
  2. apply the inverse, run the test, require it to FAIL
  3. re-apply the migration, run the test, require it to PASS again

Phase 2 is the point. A guard whose removal leaves the test green is a guard the
test does not observe, and a test that does not observe the guard protects
nothing. Phase 3 is the restore, and it is not a formality: if the migration does
not take on the second apply, or the test does not come back green, the run fails
with the database named as left in a mutated state rather than exiting quietly.

WHAT IT DOES NOT PROVE. It proves the test observes the change it is supposed to
observe. It proves nothing about whether the inverse is the right inverse, whether
the guard was the only thing standing between the money and the caller, or whether
the test's assertions are the ones that should have been written. A mutation proof
is evidence that an assertion can fail; it is not evidence that the assertion is
sufficient. Read it that narrowly.

Usage:
    python3 tool/mutation_proof.py --migration FILE [--mutation FILE] --test FILE \
        --target postgresql://... [--dry-run]
    python3 tool/mutation_proof.py --self-test

--mutation defaults to the file's rollback: supabase/migrations/NNN_x.sql maps to
supabase/rollback/NNN_x_rollback.sql, and a migration without that sibling is
refused rather than guessed at.
"""

import argparse
import os
import subprocess
import sys

MIGRATIONS = "supabase/migrations"
ROLLBACK = "supabase/rollback"


class Refused(Exception):
    pass


def default_mutation(migration):
    base = os.path.basename(migration)
    if not base.endswith(".sql"):
        raise Refused("%s is not a .sql file" % migration)
    return os.path.join(ROLLBACK, base[:-4] + "_rollback.sql")


def check_inputs(migration, mutation, test, target):
    """Refuse before touching a database. Every refusal names what is missing."""
    if not migration or not test or not target:
        raise Refused("--migration, --test and --target are all required")
    for label, path in (("migration", migration), ("mutation", mutation), ("test", test)):
        if not os.path.exists(path):
            raise Refused("%s file does not exist: %s" % (label, path))
    if os.path.getsize(migration) == 0:
        raise Refused("migration file is empty: %s" % migration)


class PsqlRunner:
    """psql in a subprocess. Each phase is its own session, so a phase cannot
    leave a transaction open for the next one."""

    def __init__(self, target):
        self.target = target

    def _run(self, args):
        cmd = ["psql", self.target, "-X", "-q", "-v", "ON_ERROR_STOP=1"] + args
        proc = subprocess.run(cmd, capture_output=True, text=True)
        return proc.returncode, (proc.stdout or "") + (proc.stderr or "")

    def apply(self, path):
        return self._run(["-f", path])

    def run_test(self, path):
        return self._run(["-f", path])


def prove(migration, mutation, test, runner, log=print):
    """The three phases. Returns (ok, reason). Never raises for a phase failure:
    a failed phase is a verdict, and the caller prints it."""
    rc, out = runner.apply(migration)
    log(out.strip())
    if rc != 0:
        return False, "the migration did not apply, so there is nothing to mutate"

    rc, out = runner.run_test(test)
    log(out.strip())
    if rc != 0:
        return False, "the test fails BEFORE the mutation, so a later red would prove nothing"

    rc, out = runner.apply(mutation)
    log(out.strip())
    if rc != 0:
        return False, "the mutation did not apply, so no red was observed"

    rc, out = runner.run_test(test)
    log(out.strip())
    if rc == 0:
        return False, "the test stayed green with the mutation applied: it does not observe this change"

    # Phase 3, the restore. Its failure is reported as the database's state, not
    # as a proof result, because the two mean different things to the next person.
    rc, out = runner.apply(migration)
    log(out.strip())
    if rc != 0:
        return False, "RESTORE FAILED: the migration did not re-apply; the database is left in the mutated state"
    rc, out = runner.run_test(test)
    log(out.strip())
    if rc != 0:
        return False, "RESTORE FAILED: the test is still red after re-applying the migration; the database is left in the mutated state"

    return True, "red under the mutation, green before and after it"


# --- self-test -------------------------------------------------------------

class FakeRunner:
    """A runner whose phases are scripted, so the harness's own verdicts can be
    proved without a database. Each entry is a list of (rc, text) per call."""

    def __init__(self, applies, tests):
        self.applies = list(applies)
        self.tests = list(tests)
        self.calls = []

    def apply(self, path):
        self.calls.append(("apply", path))
        return self.applies.pop(0) if self.applies else (0, "")

    def run_test(self, path):
        self.calls.append(("test", path))
        return self.tests.pop(0) if self.tests else (0, "")


def self_test():
    quiet = lambda *_: None
    ok = True

    def expect(label, want_ok, want_fragment, applies, tests, **kw):
        nonlocal ok
        runner = FakeRunner(applies, tests)
        got_ok, reason = prove(kw.get("migration", "m.sql"), "m_rb.sql", "t.sql", runner, log=quiet)
        good = got_ok == want_ok and want_fragment.lower() in reason.lower()
        print("%-58s %s  %s" % (label, "ok" if good else "FAIL", reason))
        ok = ok and good

    # The case the harness exists for: green, red under the mutation, green again.
    expect("green, red under the mutation, green after restore", True,
           "red under the mutation", [(0, ""), (0, ""), (0, "")], [(0, ""), (1, ""), (0, "")])

    # A migration that does not apply.
    expect("migration does not apply", False, "did not apply",
           [(1, "boom")], [(0, "")])

    # A test that is red before anything is mutated.
    expect("test red at baseline", False, "BEFORE the mutation",
           [(0, "")], [(1, "")])

    # A mutation that does not apply.
    expect("mutation does not apply", False, "mutation did not apply",
           [(0, ""), (1, "boom")], [(0, "")])

    # The over-read the tool must refuse: the test does not observe the change.
    expect("test stays green under the mutation", False, "does not observe",
           [(0, ""), (0, "")], [(0, ""), (0, "")])

    # The restore failing, both ways, must name the database's state.
    expect("restore does not re-apply", False, "left in the mutated state",
           [(0, ""), (0, ""), (1, "boom")], [(0, ""), (1, "")])
    expect("restore re-applies but the test stays red", False, "left in the mutated state",
           [(0, ""), (0, ""), (0, "")], [(0, ""), (1, ""), (1, "")])

    # Refusals before any database is touched.
    for label, args, frag in (
        ("no arguments", ("", "", "", ""), "required"),
        ("migration file missing", ("/nonexistent/m.sql", "/nonexistent/r.sql", "/nonexistent/t.sql", "postgresql://x"), "does not exist"),
    ):
        try:
            check_inputs(*args)
            print("%-58s FAIL  it did not refuse" % label)
            ok = False
        except Refused as exc:
            good = frag.lower() in str(exc).lower()
            print("%-58s %s  %s" % (label, "ok" if good else "FAIL", exc))
            ok = ok and good

    # The default mutation path is derived, and a migration with no sibling is not guessed at.
    got = default_mutation("supabase/migrations/1266_x.sql")
    want = "supabase/rollback/1266_x_rollback.sql"
    print("%-58s %s  %s" % ("default mutation path is derived", "ok" if got == want else "FAIL", got))
    ok = ok and got == want

    print()
    print("self-test: %s" % ("PASS" if ok else "FAIL"))
    return 0 if ok else 1


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--migration")
    ap.add_argument("--mutation")
    ap.add_argument("--test")
    ap.add_argument("--target", help="psql connection string")
    ap.add_argument("--dry-run", action="store_true", help="print the three phases and touch nothing")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args(argv)

    if args.self_test:
        return self_test()

    if not args.migration and not args.test and not args.target:
        print("refused: no --migration, --test or --target was given, so there is nothing to prove")
        return 2

    mutation = args.mutation or default_mutation(args.migration or "")
    try:
        check_inputs(args.migration, mutation, args.test, args.target)
    except Refused as exc:
        print("refused: %s" % exc)
        return 2

    if args.dry_run:
        print("mutation proof, dry run - nothing is applied")
        print("  1. apply %s, run %s, require PASS" % (args.migration, args.test))
        print("  2. apply %s, run %s, require FAIL" % (mutation, args.test))
        print("  3. re-apply %s, run %s, require PASS (the restore)" % (args.migration, args.test))
        return 0

    ok, reason = prove(args.migration, mutation, args.test, PsqlRunner(args.target))
    print()
    print("mutation proof: %s - %s" % ("PASS" if ok else "FAIL", reason))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
