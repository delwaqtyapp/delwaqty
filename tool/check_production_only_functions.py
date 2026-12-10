#!/usr/bin/env python3
"""A migration may not replace a production-only function's body without saying so.

`supabase/reference/production_only_function_bodies_2026_12_07.sql` records 85 functions
that exist in production and nowhere in the tree, each with the md5 of its live prosrc. Its
header states the rule this checker enforces: no migration may CREATE OR REPLACE one of them
without the reference entry being updated in the same change. Until this file existed the
rule was prose, and 11 of the 85 had changed in production since the document was written
without anything failing.

What it does NOT do: it does not decide which body is live, and it does not know about a
body installed by EXECUTE inside a DO block. It answers one question - does this set of
migration files install a body for a reference function that differs from the reference md5.

Two things it refuses to do quietly, because a checker that passes by absence is worse than
no checker: it fails when the reference file is missing or when it parses to zero entries,
and it always prints how many entries it read.

    python3 tool/check_production_only_functions.py
    python3 tool/check_production_only_functions.py --self-test
"""
from __future__ import annotations

import argparse
import os
import re
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sqlbody  # noqa: E402

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_REFERENCE = os.path.join(
    HERE, "supabase", "reference", "production_only_function_bodies_2026_12_07.sql"
)
DEFAULT_MIGRATIONS = os.path.join(HERE, "supabase", "migrations")

_ENTRY = re.compile(
    r"^--\s*public\.([A-Za-z0-9_]+)\(.*?\)\s*$\n^--\s*md5\(prosrc\)\s*=\s*([0-9a-f]{32})",
    re.M,
)


class ReferenceError_(Exception):
    pass


def read_reference(path: str) -> dict:
    """{bare name: md5 of the live prosrc}. Raises rather than returning an empty map."""
    if not os.path.exists(path):
        raise ReferenceError_("reference file is missing: %s" % path)
    text = sqlbody.read_text(path)
    entries = {}
    for name, md5 in _ENTRY.findall(text):
        entries[name.lower()] = md5.lower()
    if not entries:
        raise ReferenceError_(
            "reference file parsed to zero entries (%s). A checker that reads nothing must not "
            "report success: the file is either unparsable or its format changed." % path
        )
    return entries


def installed_bodies(directory: str):
    """[(path, name, md5, length)] for every CREATE [OR REPLACE] FUNCTION body in the directory."""
    out = []
    for fname in sorted(os.listdir(directory)):
        if not fname.endswith(".sql"):
            continue
        path = os.path.join(directory, fname)
        text = sqlbody.read_text(path)
        try:
            bodies = sqlbody.function_bodies(text)
        except sqlbody.SqlBodyError as exc:
            out.append((path, None, "unparsable: %s" % exc, 0))
            continue
        for name, lst in bodies.items():
            for body in lst:
                out.append((path, name.lower().split(".")[-1], body.md5, body.length))
    return out


def check_files(reference: str, paths) -> int:
    """Gate mode: only the files named, so a change is judged rather than the whole history."""
    entries = read_reference(reference)
    print("reference: %s" % reference)
    print("entries read: %d" % len(entries))
    violations = seen = 0
    for path in paths:
        if not path.endswith(".sql") or not os.path.exists(path):
            continue
        try:
            bodies = sqlbody.function_bodies(sqlbody.read_text(path))
        except sqlbody.SqlBodyError as exc:
            print("REFUSED: %s could not be parsed: %s" % (os.path.basename(path), exc))
            violations += 1
            continue
        for name, lst in bodies.items():
            bare = name.lower().split(".")[-1]
            if bare not in entries:
                continue
            for body in lst:
                seen += 1
                if body.md5 != entries[bare]:
                    print(
                        "REFUSED: %s installs %s with prosrc md5 %s, but production runs %s."
                        % (os.path.basename(path), bare, body.md5, entries[bare])
                    )
                    violations += 1
    print("reference functions installed by these files: %d" % seen)
    if violations:
        print("NOT CLEAN: %d violation(s)" % violations)
        return 1
    print("CLEAN: no changed migration replaces a production-only body")
    return 0


def check(reference: str, directory: str) -> int:
    entries = read_reference(reference)
    print("reference: %s" % reference)
    print("entries read: %d" % len(entries))
    violations = 0
    seen = 0
    for path, name, md5, length in installed_bodies(directory):
        if name is None:
            print("REFUSED: %s could not be parsed: %s" % (os.path.basename(path), md5))
            violations += 1
            continue
        if name not in entries:
            continue
        seen += 1
        if md5 != entries[name]:
            print(
                "REFUSED: %s installs %s with prosrc md5 %s, but production runs %s. A "
                "production-only body may not be replaced without updating the reference entry "
                "in the same change."
                % (os.path.basename(path), name, md5, entries[name])
            )
            violations += 1
    print("reference functions installed by these files: %d" % seen)
    if violations:
        print("NOT CLEAN: %d violation(s)" % violations)
        return 1
    print("CLEAN: no migration replaces a production-only body")
    return 0


def self_test() -> int:
    passed = failed = 0

    def case(name, want, got, extra=""):
        nonlocal passed, failed
        if got == want:
            passed += 1
            print("PASS  %s (exit %s)" % (name, got))
        else:
            failed += 1
            print("FAIL  %s (exit %s, wanted %s) %s" % (name, got, want, extra))

    body = "\nBEGIN\n  RETURN 1;\nEND;\n"   # what sits between the dollar tags, newline included
    md5 = sqlbody.md5_of(body)
    with tempfile.TemporaryDirectory() as tmp:
        ref = os.path.join(tmp, "ref.sql")
        with open(ref, "w") as fh:
            fh.write(
                "-- public.prod_only(a integer)\n-- md5(prosrc) = %s   bytes = %d\n"
                "$prosrc_begin$%s$prosrc_end$\n" % (md5, len(body), body)
            )
        d = os.path.join(tmp, "migrations")
        os.makedirs(d)
        # a migration that installs the same body: not a violation
        with open(os.path.join(d, "001_ok.sql"), "w") as fh:
            fh.write("CREATE OR REPLACE FUNCTION public.prod_only(a integer)\nAS $fn$%s$fn$;\n" % body)
        case("a migration that reinstalls the production body is clean", 0, check(ref, d))
        # a migration that installs a different body: violation
        with open(os.path.join(d, "002_bad.sql"), "w") as fh:
            fh.write("CREATE OR REPLACE FUNCTION public.prod_only(a integer)\nAS $fn$\nBEGIN\n  RETURN 2;\nEND;\n$fn$;\n")
        case("a migration that replaces it with another body is refused", 1, check(ref, d))
        os.remove(os.path.join(d, "002_bad.sql"))
        # a function the reference does not name: never a violation
        with open(os.path.join(d, "003_other.sql"), "w") as fh:
            fh.write("CREATE OR REPLACE FUNCTION public.other_fn()\nAS $fn$\nBEGIN\n  RETURN 3;\nEND;\n$fn$;\n")
        case("a function the reference does not name is ignored", 0, check(ref, d))
        # a reference file that parses to nothing must not pass by absence
        empty = os.path.join(tmp, "empty.sql")
        open(empty, "w").write("-- nothing here\n")
        try:
            check(empty, d)
            case("a reference file with no entries is refused, not passed", 1, 0)
        except ReferenceError_:
            case("a reference file with no entries is refused, not passed", 1, 1)
        missing = os.path.join(tmp, "nope.sql")
        try:
            read_reference(missing)
            case("a missing reference file is refused", 1, 0)
        except ReferenceError_:
            case("a missing reference file is refused", 1, 1)
    print("self-test: %d passed, %d failed" % (passed, failed))
    return 0 if failed == 0 else 1


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--reference", default=DEFAULT_REFERENCE)
    ap.add_argument("--migrations", default=DEFAULT_MIGRATIONS)
    ap.add_argument(
        "--files",
        nargs="*",
        default=None,
        help="gate mode: check only these migration files (the changed ones). Without it the "
        "whole directory is audited, which reports history rather than a change.",
    )
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    try:
        if args.files:
            return check_files(args.reference, args.files)
        return check(args.reference, args.migrations)
    except ReferenceError_ as exc:
        print("REFUSED: %s" % exc)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
