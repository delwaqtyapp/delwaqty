#!/usr/bin/env python3
"""Prove that a migration's pre-image pin refuses a body it did not pin.

A pin that has only ever run against the body it expects has not been shown to
distinguish anything. This harness installs a body the migration did NOT pin -
the real function with one comment appended - runs the real migration file from
supabase/migrations by path, and requires three things:

  1. the run FAILS (a pin that accepts a foreign body is not a pin);
  2. the refusal NAMES THE BODY IT FOUND - the md5 of the body this harness
     installed has to appear in the output, not just "precondition failed";
  3. the migration still APPLIES on the body it did pin, in the same database
     afterwards, so the harness cannot pass by breaking the file.

It runs the file itself, never a copy of its guard: a copy drifts, the committed
file cannot.

Usage:
  tool/pin_refusal_harness.py --migration PATH --function 'public.f(uuid,jsonb)'
  tool/pin_refusal_harness.py ... --self-test     # must exit non-zero

Exit codes: 0 = the pin distinguished; 1 = it did not; 2 = --self-test, where the
harness is expected to report failure, which is how it is shown that it can; 3 = the
harness could not run at all.
"""

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

DEFAULT_DB = os.environ.get(
    "PIN_HARNESS_DB", "postgresql://postgres:postgres@localhost:54322/postgres"
)
MUTATION = "\n-- pin harness: this body is deliberately not the pinned one\n"


def run_psql(db, args, stdin_text=None):
    cmd = ["psql", db, "-v", "ON_ERROR_STOP=1", "-At", *args]
    return subprocess.run(cmd, input=stdin_text, capture_output=True, text=True)


def die(msg):
    print("HARNESS ERROR: " + msg, file=sys.stderr)
    sys.exit(3)


def query(db, sql):
    r = run_psql(db, ["-c", sql])
    if r.returncode != 0:
        die("query failed: %s\n%s" % (sql, r.stderr.strip()))
    return r.stdout.strip()


def owns_transaction(path):
    """True when the file opens or ends its own transaction.

    Asked of the applier's own Migration object and its own owns_transaction(), so
    this harness and the applier cannot disagree about which files those are. A
    file that owns its transaction cannot be proved by a harness that runs it
    inside one: the file's COMMIT ends the transaction the finally block is
    supposed to restore inside of, and the restore then runs somewhere else - or
    nowhere - while all three steps still report as passed.
    """
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    try:
        import apply_migration as am
        import apply_migration_chain as chain
    except ImportError as exc:
        die("cannot import the migration applier to ask whether this file owns "
            "its transaction: %s" % exc)
    try:
        # check_transactions=False: the question here is whether the file owns a
        # transaction, so the checker that refuses one must not fire first.
        migration = am.Migration(Path(path), check_transactions=False)
        return chain.owns_transaction(migration)
    except SystemExit as exc:  # the applier's own refusal, e.g. no statements
        die("cannot tell whether %s owns its transaction: %s" % (path, exc))
    except Exception as exc:  # pglast missing, or the file will not parse
        die("cannot tell whether %s owns its transaction: %s" % (path, exc))


def function_def(db, signature):
    out = query(db, "select pg_get_functiondef('%s'::regprocedure)" % signature)
    if not out:
        die("pg_get_functiondef returned nothing for %s" % signature)
    return out


def mutate(def_text):
    """Append one comment line inside the function body."""
    m = re.search(r"\bAS\s+(\$[A-Za-z_0-9]*\$)", def_text)
    if not m:
        die("cannot find the dollar-quoted body in pg_get_functiondef output")
    tag = m.group(1)
    idx = def_text.rfind(tag)
    if idx <= m.end():
        die("cannot find the closing %s in pg_get_functiondef output" % tag)
    return def_text[:idx] + MUTATION + def_text[idx:]


def install(db, def_text):
    r = run_psql(db, ["-c", def_text])
    if r.returncode != 0:
        die("could not install the body:\n" + r.stderr.strip())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--migration", required=True)
    ap.add_argument("--function", required=True, dest="signature")
    ap.add_argument("--db", default=DEFAULT_DB)
    ap.add_argument(
        "--self-test",
        action="store_true",
        help="expect the WRONG md5, so a correct pin reports failure; proves the harness can go red",
    )
    args = ap.parse_args()

    if not os.path.isfile(args.migration):
        die("no such migration: %s" % args.migration)

    number = os.path.basename(args.migration).split("_")[0]

    if owns_transaction(args.migration):
        die(
            "refusing to prove %s: it opens or ends its own transaction, and this "
            "harness runs the file inside one. Its COMMIT would end the transaction "
            "the body restore relies on, so the harness could report three passes "
            "while restoring the wrong thing. Prove that file by hand, or give it a "
            "harness that runs it the way the applier does." % args.migration
        )

    original = function_def(args.db, args.signature)
    install(args.db, mutate(original))
    try:
        found = query(
            args.db,
            "select md5(prosrc) from pg_proc where oid = '%s'::regprocedure"
            % args.signature,
        )
        expected = "00000000000000000000000000000000" if args.self_test else found

        # Case 1: the foreign body must be refused, by name.
        r = run_psql(args.db, ["-1", "-f", args.migration])
        out = (r.stdout or "") + (r.stderr or "")
        refused = r.returncode != 0
        named = expected in out
        mentions_file = number in out

        print("case 1: installed body md5 %s" % found)
        print("case 1: migration exited %d (refused: %s)" % (r.returncode, refused))
        print("case 1: refusal names the found body: %s" % named)
        print("case 1: refusal names %s: %s" % (number, mentions_file))
        if out.strip():
            print("---- refusal output ----")
            print(out.strip())
            print("------------------------")

        if not (refused and named and mentions_file):
            print(
                "FAIL: the pin did not distinguish a foreign body from the pinned one",
                file=sys.stderr,
            )
            return 2 if args.self_test else 1
    finally:
        # Restore the body the migration pins, whatever happened above.
        install(args.db, original)

    # Case 2: on the pinned body the same file has to apply.
    r2 = run_psql(args.db, ["-1", "-f", args.migration])
    print("case 2: migration exited %d on the pinned body" % r2.returncode)
    if r2.returncode != 0:
        print(
            "FAIL: the migration refuses the body it pins\n" + (r2.stderr or ""),
            file=sys.stderr,
        )
        return 1

    print("PASS: %s refuses a foreign body, names it, and applies on its own" % number)
    return 0


if __name__ == "__main__":
    sys.exit(main())
