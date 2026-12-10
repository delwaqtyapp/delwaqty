#!/usr/bin/env python3
"""A migration that pins a function body must pin a marker somebody wrote.

THE FAILURE THIS EXISTS FOR. A migration that replaces a function body usually
refuses to run unless the body it is about to replace is the one it was written
against, and it proves that by looking for a marker inside the live definition:

    v_req := pg_get_functiondef('public.merchant_request_payout(numeric,uuid,text)'::regprocedure);
    IF position('417 v2: bound the optional idempotency key' in v_req) = 0 THEN
      RAISE EXCEPTION '1023 aborted: merchant_request_payout is not the 417 body';

Three times in one day the marker was a string nobody had written:

  * '417 v2: idempotent retry'  - 417 says 'bound the optional idempotency key'.
                                  "idempotent retry" existed nowhere except in
                                  the guard that wanted it.
  * '1022 owner-only'           - 1022 installs '-- 1022: owner only'. The pinned
                                  spelling was what the guard's own file writes
                                  into its own replacement body, so the pin was
                                  reading the new text and calling it the old one.
  * an md5 of resolve_topup_receivers - pinned against a body a later migration
                                  had already replaced.

Each one aborted the migration on the first database it met, and none of them
needed a database to catch.

WHAT IT CHECKS, AND WHAT IT DELIBERATELY DOES NOT.

It reads only the migrations a branch ADDS OR CHANGES, against a base ref. That
is a choice, not an oversight: the same "refuse unless the body still contains
X" shape is used for the opposite purpose all over the existing tree - 749 and
788 rewrite a body and then assert their own anchor landed - and the two cannot
be told apart from the text. A whole-tree version of this check produced 24
findings on master, all of them that second, legitimate shape. A check with 24
false positives gets switched off within a week, and one tuned until it is
silent proves nothing. So this audits the code under review and says plainly
that it does not audit the legacy tree.

Within a changed migration:

  * A position('X' in v) where v was assigned from pg_get_functiondef is a body
    pin. Anything else is string surgery and is not this tool's business.
  * If the pin sits BEFORE this file's first definition of the function it pins,
    it is a pre-image pin: X must occur in a migration numbered below this one,
    because that is what the database holds when this file runs.
  * If it sits AFTER, the file is asserting the result of its own edit, and it
    is out of scope.
  * A guard whose failure branch raises NOTICE ('already applied') is an
    idempotency check, not a pin, and is out of scope.
  * A compound condition passes if any of its markers resolves, because the
    guard then accepts a body it recognises by another name.

NOT CHECKED: md5 and length pins. A hash of a body is not a string in the tree,
so this tool cannot read it and will not pretend to. That shape has its own fix,
which is to pin the one line rather than the whole body.

Exit codes: 0 clean, 1 findings, 3 could not run.
"""

import argparse
import os
import re
import subprocess
import sys

MIGRATIONS = "supabase/migrations"

NUMBERED = re.compile(r"^(\d+)_")
DEFINES = re.compile(r"create\s+or\s+replace\s+function\s+(?:public\.)?([a-z0-9_]+)\s*\(",
                     re.IGNORECASE)
ASSIGN = re.compile(r"(\w+)\s*:=\s*pg_get_functiondef\(\s*'([^']+)'", re.IGNORECASE)
POSITION = re.compile(r"position\(\s*'((?:[^']|'')*)'\s+in\s+(\w+)", re.IGNORECASE)
RAISE_NOTICE = re.compile(r"raise\s+notice", re.IGNORECASE)
LOOKAHEAD = 6


def migration_number(path):
    match = NUMBERED.match(os.path.basename(path))
    return int(match.group(1)) if match else None


def function_of(signature):
    return signature.split("(")[0].strip().split(".")[-1].lower()


def unquote(literal):
    return literal.replace("''", "'")


def read(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        return handle.read()


def changed_migrations(base_ref):
    """Migration files this branch adds or changes, relative to base_ref."""
    try:
        out = subprocess.run(
            ["git", "diff", "--name-only", "%s...HEAD" % base_ref, "--", MIGRATIONS],
            check=True, capture_output=True, text=True).stdout
    except subprocess.CalledProcessError as error:
        print("cannot run: git diff against %s failed: %s" % (base_ref, error.stderr.strip()))
        return None
    return [line for line in out.splitlines() if line.endswith(".sql") and os.path.exists(line)]


def earlier_texts(number, exclude):
    """Every migration numbered below `number`, as one string, minus `exclude`."""
    blob = []
    for name in sorted(os.listdir(MIGRATIONS)):
        if not name.endswith(".sql"):
            continue
        path = os.path.join(MIGRATIONS, name)
        other = migration_number(path)
        if other is None or other >= number or os.path.abspath(path) == os.path.abspath(exclude):
            continue
        blob.append(read(path))
    return "\n".join(blob)


def scan_file(path):
    """Findings for one migration file: [(line, marker, function, why)]."""
    text = read(path)
    lines = text.splitlines()
    number = migration_number(path)
    if number is None:
        return [(1, "", "", "file name carries no migration number, so 'earlier than this' "
                              "cannot be decided")]

    definitions = [(match.start(), match.group(1).lower()) for match in DEFINES.finditer(text)]
    offsets, running = [], 0
    for line in lines:
        offsets.append(running)
        running += len(line) + 1

    variables = {match.group(1).lower(): function_of(match.group(2))
                 for match in ASSIGN.finditer(text)}
    if not variables:
        return []

    earlier = None
    findings = []
    for index, line in enumerate(lines):
        for match in POSITION.finditer(line):
            variable = match.group(2).lower()
            if variable not in variables:
                continue
            function = variables[variable]
            here = offsets[index] + match.start()

            first_definition = min(
                [start for start, name in definitions if name == function], default=None)
            if first_definition is not None and here > first_definition:
                continue  # post-condition on this file's own edit

            window = [line[match.start():]] + lines[index + 1:index + 1 + LOOKAHEAD]
            if any(RAISE_NOTICE.search(chunk) for chunk in window):
                continue  # idempotency check

            # A compound condition may recognise the body by any of its markers,
            # so read the whole IF: back to the line that opens it, forward to
            # its THEN.
            start = index
            while start > 0 and not re.match(r"\s*(if|elsif)\b", lines[start], re.IGNORECASE):
                start -= 1
            end = index
            while end < len(lines) - 1 and not re.search(r"\bthen\b", lines[end], re.IGNORECASE):
                end += 1
            condition = " ".join(lines[start:end + 1])
            markers = {unquote(m.group(1)) for m in POSITION.finditer(condition)}
            markers.add(unquote(match.group(1)))

            if earlier is None:
                earlier = earlier_texts(number, path)
            if any(marker and marker in earlier for marker in markers):
                continue

            findings.append((
                index + 1,
                unquote(match.group(1)),
                function,
                "no migration below %d writes this string into %s, so the pin cannot be "
                "satisfied on a database built in order" % (number, function)))
    return findings


def report(paths):
    total = 0
    for path in paths:
        findings = scan_file(path)
        for line, marker, function, why in findings:
            total += 1
            print("%s:%d: %r (pin on %s)" % (path, line, marker, function))
            print("    %s" % why)
    print("%d changed migration(s) checked, %d finding(s)" % (len(paths), total))
    return 1 if total else 0


def self_test():
    import shutil
    import tempfile

    cases = []
    original = os.getcwd()
    try:
        directory = tempfile.mkdtemp()
        os.makedirs(os.path.join(directory, MIGRATIONS))
        os.chdir(directory)

        def write(name, body):
            with open(os.path.join(MIGRATIONS, name), "w", encoding="utf-8") as handle:
                handle.write(body)

        pin = ("do $$\nbegin\n"
               "  v_req := pg_get_functiondef('public.f(numeric)'::regprocedure);\n"
               "  if position('%s' in v_req) = 0 then\n"
               "    raise exception 'aborted';\n  end if;\nend $$;\n")

        write("100_base.sql", "-- 100: the real marker\nselect 1;\n")
        write("101_ok.sql", pin % "100: the real marker")
        cases.append(("a pin naming an earlier migration's marker passes",
                      not scan_file(os.path.join(MIGRATIONS, "101_ok.sql"))))

        write("102_bad.sql", pin % "a marker nobody wrote")
        cases.append(("a pin naming a string nobody wrote fails",
                      len(scan_file(os.path.join(MIGRATIONS, "102_bad.sql"))) == 1))

        write("103_self.sql", "-- 103 writes this itself: 103 own wording\n"
                              + (pin % "103 own wording"))
        cases.append(("a pin satisfied only by its own file fails",
                      len(scan_file(os.path.join(MIGRATIONS, "103_self.sql"))) == 1))

        write("104_post.sql",
              "create or replace function public.f(numeric) returns int as $$\n"
              "-- 104 body marker\nselect 1; $$;\n" + (pin % "104 body marker"))
        cases.append(("a pin after the file's own definition is a post-condition",
                      not scan_file(os.path.join(MIGRATIONS, "104_post.sql"))))

        write("105_idem.sql",
              "do $$\nbegin\n"
              "  v_def := pg_get_functiondef('public.f(numeric)'::regprocedure);\n"
              "  if position('105: mine' in v_def) > 0 then\n"
              "    raise notice 'already applied';\n    return;\n  end if;\nend $$;\n")
        cases.append(("an 'already applied' check is not a pin",
                      not scan_file(os.path.join(MIGRATIONS, "105_idem.sql"))))

        write("106_compound.sql",
              "do $$\nbegin\n"
              "  v_def := pg_get_functiondef('public.f(numeric)'::regprocedure);\n"
              "  if position('106: mine' in v_def) = 0\n"
              "     and position('100: the real marker' in v_def) = 0 then\n"
              "    raise exception 'aborted';\n  end if;\nend $$;\n")
        cases.append(("a compound condition passes on its other, satisfied marker",
                      not scan_file(os.path.join(MIGRATIONS, "106_compound.sql"))))

        write("107_md5.sql",
              "do $$\nbegin\n"
              "  v_def := pg_get_functiondef('public.f(numeric)'::regprocedure);\n"
              "  if md5(v_def) <> 'abc' then\n    raise exception 'aborted';\n  end if;\nend $$;\n")
        cases.append(("an md5 pin is out of scope rather than guessed at",
                      not scan_file(os.path.join(MIGRATIONS, "107_md5.sql"))))
    finally:
        os.chdir(original)
        shutil.rmtree(directory, ignore_errors=True)

    failed = [name for name, ok in cases if not ok]
    for name, ok in cases:
        print("%s %s" % ("ok  " if ok else "FAIL", name))
    if failed:
        print("%d self-test case(s) failed" % len(failed))
        return 1
    print("all %d self-test cases pass" % len(cases))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--changed-from", metavar="REF",
                        help="base ref to diff against, e.g. origin/master (the CI mode)")
    parser.add_argument("--file", action="append", default=[],
                        help="check one migration file (repeatable)")
    parser.add_argument("--self-test", action="store_true",
                        help="prove the classification on fixtures, no repository needed")
    args = parser.parse_args()

    if args.self_test:
        return self_test()

    if not os.path.isdir(MIGRATIONS):
        print("cannot run: %s is not a directory" % MIGRATIONS)
        return 3

    if args.file:
        paths = args.file
    elif args.changed_from:
        paths = changed_migrations(args.changed_from)
        if paths is None:
            return 3
    else:
        print("cannot run: pass --changed-from REF (the mode this check is for), "
              "--file PATH, or --self-test")
        return 3

    return report(paths)


if __name__ == "__main__":
    sys.exit(main())
