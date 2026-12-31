#!/usr/bin/env python3
"""Per-file assertion counts for the pgTAP job: green is one bit, and it hid the count.

The job runs 304 psql invocations and prints one line per file, `psql <- <file>`.
A passing file printed nothing else. So the log could not tell a file that ran
forty assertions from a file that ran none, and "the suite is green" was a single
bit standing over all of them. That is the same defect as a guard that passes when
it cannot see its input: the run says the files were handed to psql and says
nothing about what they checked.

What can honestly be counted, and where each number comes from:

  * A pgTAP file prints a plan (`1..N`) and one `ok M` line per assertion. Both
    numbers are read from the captured output of the run, so they are what the run
    printed, not what the file asked for. A plan that disagrees with the ok count is
    reported as mismatch=1 - pgTAP itself only fails on that when the file also
    prints "Looks like you planned ...", which is not every shape.

  * A plpgsql-assert file prints nothing at all when it succeeds: `assert` raises on
    failure and is silent otherwise. There is no run-time count to be had, so the
    count is the number of assert statements in the file and the line says
    source=file. It is deliberately not dressed up as an observation. What makes
    those asserts hold is the run being green under ON_ERROR_STOP, not this number.

  * A file with neither is mode=none, reported as such rather than as zero, because
    zero would read as "ran and checked nothing".

Usage:
  count_test_assertions.py --output <captured psql output> [--record <tsv>] <test file>
  count_test_assertions.py --summarize <tsv>
  count_test_assertions.py --write-baseline <baseline file>
  count_test_assertions.py --check-baseline <baseline file>
  count_test_assertions.py --self-test

The baseline is the gate the counts were missing. Printing `asserts=33 source=file`
per file while every count is recorded under `|| true` and nothing compares it to
anything means a file can lose every assert and the job stays green: green then
describes psql being handed the file, not what the file checked. --check-baseline
compares the tree against the recorded floor and fails when a file falls below it,
when a baseline file is gone, and when an assert-mode file is not in the baseline
at all - a new file is added deliberately, not silently.

Counts are taken from the file with its comments removed - both `--` to end of line
and `/* ... */`, nested, inside dollar-quoted bodies as well as outside them. A count
that reads commented-out asserts is a floor a block comment can hold, which is the
hole this tool exists to close. A file whose block comment is never closed is an
error, not a zero: the counter refuses to report a number it cannot stand behind.
"""

import argparse
import os
import re
import sys

PLAN = re.compile(r"^\s*1\.\.(\d+)\s*$")
OK = re.compile(r"^\s*ok\s+(\d+)\b")
NOT_OK = re.compile(r"^\s*not ok\s+(\d+)\b")
ASSERT = re.compile(r"^\s*assert\b", re.IGNORECASE)
# $tag$ ... $tag$, or $$ ... $$. The body of a dollar-quoted block is plpgsql, and it
# is where most of the asserts in this tree live, so it is stripped as code, not text.
DOLLAR = re.compile(r"\$([A-Za-z_][A-Za-z_0-9]*)?\$")


def read_text(path):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except OSError:
        return None


def tap_counts(output):
    """(plan, ok, not_ok) read from the run's own output; plan is None when absent."""
    plan = None
    ok = 0
    not_ok = 0
    for line in output.splitlines():
        if plan is None:
            m = PLAN.match(line)
            if m:
                plan = int(m.group(1))
                continue
        if OK.match(line):
            ok += 1
        elif NOT_OK.match(line):
            not_ok += 1
    return plan, ok, not_ok


class UnterminatedComment(ValueError):
    """A block comment with no end. The file cannot be counted, so it is not counted."""


def strip_comments(source):
    """The source with every comment removed and every string copied through.

    A count that only strips `--` is a count a block comment can hold: one `/*` before
    the first assert and one `*/` after the last leaves every line where it was,
    executes nothing, and a counter that reads those lines still reports the old number.
    The measured shape is that pair of markers, not one comment per line, so both
    comment forms are removed before anything is counted.

    Quotes are honoured, because `--` and `/*` inside a string are text:
      * a single-quoted string is copied through, with '' as its escape;
      * a dollar-quoted block is recursed into rather than copied through, because its
        body is plpgsql that runs - an assert in it is a real assert, and a comment in
        it hides one just as well as a comment at the top level.
    Postgres block comments nest, so `/* /* */ */` is one comment and not two.

    Raises UnterminatedComment rather than returning a short file: a counter that
    swallows the rest of the file reports a floor of zero and calls that a pass.
    """
    out = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        if ch == "-" and source.startswith("--", i):
            j = source.find("\n", i)
            i = n if j < 0 else j  # the newline stays, so line structure survives
            continue
        if ch == "/" and source.startswith("/*", i):
            depth = 0
            j = i
            while j < n:
                if source.startswith("/*", j):
                    depth += 1
                    j += 2
                elif source.startswith("*/", j):
                    depth -= 1
                    j += 2
                    if depth == 0:
                        break
                else:
                    j += 1
            if depth != 0:
                raise UnterminatedComment("block comment is never closed")
            out.append("\n" * source.count("\n", i, j))
            i = j
            continue
        if ch == "'":
            j = i + 1
            while j < n:
                if source[j] == "'":
                    if j + 1 < n and source[j + 1] == "'":
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            out.append(source[i:j])
            i = j
            continue
        if ch == "$":
            m = DOLLAR.match(source, i)
            if m:
                tag = m.group(0)
                end = source.find(tag, m.end())
                if end < 0:
                    out.append(source[i:])
                    i = n
                    continue
                out.append(tag)
                out.append(strip_comments(source[m.end():end]))
                out.append(tag)
                i = end + len(tag)
                continue
        out.append(ch)
        i += 1
    return "".join(out)


def assert_count(source):
    """How many assert statements the file holds. Comments are not statements.

    A statement is counted when `assert` starts its line, which is how every assert-mode
    file in this tree writes them. An assert moved off the start of a line makes the
    count fall, and a fall is what the baseline fails on - that limit is loud, not a hole.
    """
    n = 0
    for line in strip_comments(source).splitlines():
        if ASSERT.match(line):
            n += 1
    return n


def classify(test_file, output_file):
    output = read_text(output_file) if output_file else None
    source = read_text(test_file)

    if output is not None:
        plan, ok, not_ok = tap_counts(output)
        if plan is not None or ok or not_ok:
            expected = plan if plan is not None else ok
            return {
                "mode": "tap",
                "plan": plan,
                "ok": ok,
                "not_ok": not_ok,
                "mismatch": 1 if (expected != ok + not_ok) else 0,
            }

    if source is not None:
        n = assert_count(source)
        if n:
            return {"mode": "assert", "asserts": n}

    return {"mode": "none"}


def format_line(test_file, c):
    if c["mode"] == "tap":
        plan = "-" if c["plan"] is None else str(c["plan"])
        return (
            "COUNT %s mode=tap plan=%s ok=%d not_ok=%d mismatch=%d"
            % (test_file, plan, c["ok"], c["not_ok"], c["mismatch"])
        )
    if c["mode"] == "assert":
        return "COUNT %s mode=assert asserts=%d source=file" % (test_file, c["asserts"])
    return "COUNT %s mode=none assertions=0 note=verdict-is-exit-code" % test_file


def record_row(test_file, c):
    if c["mode"] == "tap":
        plan = "" if c["plan"] is None else str(c["plan"])
        return "\t".join(["tap", test_file, plan, str(c["ok"]), str(c["not_ok"])])
    if c["mode"] == "assert":
        return "\t".join(["assert", test_file, "", str(c["asserts"]), ""])
    return "\t".join(["none", test_file, "", "", ""])


def summarize(path):
    text = read_text(path)
    if not text:
        return "assertions: no per-file counts were recorded"
    tap_files = tap_plan = tap_ok = 0
    assert_files = assert_total = none_files = 0
    for row in text.splitlines():
        parts = row.split("\t")
        if len(parts) < 5:
            continue
        mode, _name, plan, ok, _not_ok = parts[0], parts[1], parts[2], parts[3], parts[4]
        if mode == "tap":
            tap_files += 1
            tap_plan += int(plan) if plan else int(ok or 0)
            tap_ok += int(ok or 0)
        elif mode == "assert":
            assert_files += 1
            assert_total += int(ok or 0)
        else:
            none_files += 1
    return (
        "assertions: %d pgTAP file(s) printed %d ok line(s) against %d planned; "
        "%d assert-mode file(s) hold %d assert statement(s) (counted from the files, "
        "not observed at run time); %d file(s) carry no assertion count because their "
        "verdict is the exit code"
        % (tap_files, tap_ok, tap_plan, assert_files, assert_total, none_files)
    )


TESTS_DIR = "supabase/tests"
# Discovery matches the CI job: the vendor helper library and the quarantine
# directory are out of scope, and a file in either is not part of this list.
SKIP_DIRS = ("supabase/tests/vendor/", "supabase/tests/quarantine/")


def discover_tests(root):
    """Every .sql test under the tests directory, sorted, minus vendor and quarantine."""
    import os

    found = []
    base = os.path.join(root, TESTS_DIR)
    for dirpath, _dirnames, filenames in os.walk(base):
        for name in filenames:
            if not name.endswith(".sql"):
                continue
            path = os.path.join(dirpath, name)
            rel = os.path.relpath(path, root).replace(os.sep, "/")
            if any(rel.startswith(skip) for skip in SKIP_DIRS):
                continue
            found.append(rel)
    return sorted(found)


def tree_counts(root):
    """{path: assert_count} for the assert-mode files in the tree, counted from source."""
    counts = {}
    for rel in discover_tests(root):
        source = read_text(os.path.join(root, rel))
        if source is None:
            continue
        n = assert_count(source)
        if n:
            counts[rel] = n
    return counts


def read_baseline(path):
    text = read_text(path)
    if text is None:
        return None
    rows = {}
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) != 2:
            raise ValueError("baseline line is not <path>TAB<count>: %r" % line)
        rows[parts[0]] = int(parts[1])
    return rows


def write_baseline(path, root):
    counts = tree_counts(root)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write("# assert counts per assert-mode test file, generated by\n")
        fh.write("#   python3 tool/count_test_assertions.py --write-baseline tool/assert_count_baseline.txt\n")
        fh.write("# A count here is a FLOOR: the file may gain assertions, never lose them.\n")
        fh.write("# Regenerate only when a file legitimately shrinks, and say why in the commit.\n")
        for rel in sorted(counts):
            fh.write("%s\t%d\n" % (rel, counts[rel]))
    return len(counts)


def check_baseline(path, root):
    """The list of failures; empty means the tree is at or above every recorded floor."""
    baseline = read_baseline(path)
    if baseline is None:
        return ["baseline file is missing: %s" % path]
    current = tree_counts(root)
    problems = []
    for rel, floor in sorted(baseline.items()):
        if not os.path.exists(os.path.join(root, rel)):
            problems.append("%s: in the baseline but no longer in the tree (%d assert(s) gone)" % (rel, floor))
            continue
        now = current.get(rel, 0)
        if now < floor:
            problems.append("%s: %d assert(s) now, baseline says %d - a file may gain assertions, never lose them" % (rel, now, floor))
    for rel, now in sorted(current.items()):
        if rel not in baseline:
            problems.append("%s: %d assert(s) and not in the baseline - add it deliberately with --write-baseline" % (rel, now))
    return problems


def self_test():
    import tempfile
    import os

    cases = []

    def write(dirname, name, text):
        path = os.path.join(dirname, name)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(text)
        return path

    with tempfile.TemporaryDirectory() as tmp:
        # a pgTAP file whose plan matches its ok lines
        tap_src = write(tmp, "t.sql", "-- comment\nselect plan(2);\n")
        tap_out = write(tmp, "t.out", "1..2\nok 1 - one\nok 2 - two\n")
        cases.append((format_line("t.sql", classify(tap_src, tap_out)),
                      "COUNT t.sql mode=tap plan=2 ok=2 not_ok=0 mismatch=0"))

        # a pgTAP file that printed fewer ok lines than it planned
        short_out = write(tmp, "s.out", "1..5\nok 1 - one\nok 2 - two\n")
        cases.append((format_line("s.sql", classify(tap_src, short_out)),
                      "COUNT s.sql mode=tap plan=5 ok=2 not_ok=0 mismatch=1"))

        # a failing pgTAP file: not ok lines count towards the plan, and the file is
        # still reported as tap rather than as an assert file
        bad_out = write(tmp, "b.out", "1..2\nok 1 - one\nnot ok 2 - two\n")
        cases.append((format_line("b.sql", classify(tap_src, bad_out)),
                      "COUNT b.sql mode=tap plan=2 ok=1 not_ok=1 mismatch=0"))

        # an assert-mode file: no output at all, count comes from the file
        assert_src = write(tmp, "a.sql", "do $$\nbegin\n  assert 1 = 1, 'x';\n"
                                        "  assert 2 = 2, 'y'; -- trailing comment\n"
                                        "  -- assert 3 = 3, 'commented out';\nend $$;\n")
        empty_out = write(tmp, "a.out", "")
        cases.append((format_line("a.sql", classify(assert_src, empty_out)),
                      "COUNT a.sql mode=assert asserts=2 source=file"))

        # the measured shape: one /* before the first assert, one */ after the last.
        # Every assert line is where it was, nothing executes, and the count must be 0.
        one_block = write(tmp, "o.sql", "do $$\nbegin\n/*\n"
                                        "  assert 1 = 1, 'x';\n  assert 2 = 2, 'y';\n"
                                        "*/\nend $$;\n")
        cases.append((format_line("o.sql", classify(one_block, empty_out)),
                      "COUNT o.sql mode=none assertions=0 note=verdict-is-exit-code"))

        # the same comment one level in: the body of a dollar-quoted block is plpgsql
        # that runs, so a comment in it hides an assert exactly as well
        cases.append((str(assert_count("do $q$\nbegin\n/*\n  assert 1 = 1;\n*/\nend $q$;\n")),
                      "0"))

        # block comments nest, and a nested pair is one comment and not two
        cases.append((str(assert_count("/* a /* b */ assert 1 = 1; */\n")), "0"))

        # a -- inside a string is text, not the start of a comment
        cases.append((str(assert_count("do $$ begin\n  assert x = '--' , 'y';\nend $$;\n")), "1"))

        # an unterminated block comment is an error, not a file with nothing in it
        try:
            assert_count("do $$ begin\n/* assert 1 = 1;\nend $$;\n")
            cases.append(("no error raised", "UnterminatedComment"))
        except UnterminatedComment:
            cases.append(("UnterminatedComment", "UnterminatedComment"))

        # nothing to count is reported as none, never as zero assertions
        plain_src = write(tmp, "p.sql", "begin;\nselect 1;\nrollback;\n")
        plain_out = write(tmp, "p.out", "")
        cases.append((format_line("p.sql", classify(plain_src, plain_out)),
                      "COUNT p.sql mode=none assertions=0 note=verdict-is-exit-code"))

        # the summary reads the recorded rows and adds them up
        tsv = write(tmp, "counts.tsv", "\n".join([
            record_row("t.sql", classify(tap_src, tap_out)),
            record_row("a.sql", classify(assert_src, empty_out)),
            record_row("p.sql", classify(plain_src, plain_out)),
        ]) + "\n")
        got = summarize(tsv)
        want = ("assertions: 1 pgTAP file(s) printed 2 ok line(s) against 2 planned; "
                "1 assert-mode file(s) hold 2 assert statement(s) (counted from the files, "
                "not observed at run time); 1 file(s) carry no assertion count because their "
                "verdict is the exit code")
        cases.append((got, want))

        # ---- the baseline: a floor, and a list of what must be there
        root = os.path.join(tmp, "repo")
        tests = os.path.join(root, TESTS_DIR)
        os.makedirs(os.path.join(tests, "vendor"), exist_ok=True)
        os.makedirs(os.path.join(tests, "quarantine"), exist_ok=True)
        write(tests, "a_test.sql", "do $$\nbegin\n  assert 1 = 1;\n  assert 2 = 2;\nend $$;\n")
        write(tests, "b_test.sql", "do $$\nbegin\n  assert 1 = 1;\nend $$;\n")
        write(tests, "plain.sql", "begin; select 1; rollback;\n")
        write(os.path.join(tests, "vendor"), "helper.sql", "do $$\nbegin\n  assert 1 = 1;\nend $$;\n")
        write(os.path.join(tests, "quarantine"), "q.sql", "do $$\nbegin\n  assert 1 = 1;\nend $$;\n")
        base = os.path.join(tmp, "baseline.txt")
        write_baseline(base, root)
        cases.append((str(sorted(read_baseline(base).items())),
                      str([("supabase/tests/a_test.sql", 2), ("supabase/tests/b_test.sql", 1)])))
        cases.append((str(check_baseline(base, root)), "[]"))

        # a file that loses an assert is a failure, and so is a file that vanishes
        write(tests, "a_test.sql", "do $$\nbegin\n  assert 1 = 1;\nend $$;\n")
        problems = check_baseline(base, root)
        cases.append((str(len(problems) == 1 and "never lose them" in problems[0]), "True"))
        os.remove(os.path.join(tests, "a_test.sql"))
        problems = check_baseline(base, root)
        cases.append((str(any("no longer in the tree" in p for p in problems)), "True"))

        # the hole this re-cut closes: the file keeps every line, one /* */ pair holds
        # them all, nothing runs, and the baseline used to stay green
        write(tests, "b_test.sql", "do $$\nbegin\n/*\n  assert 1 = 1;\n*/\nend $$;\n")
        problems = check_baseline(base, root)
        cases.append((str(any("b_test.sql" in p and "never lose them" in p for p in problems)),
                      "True"))
        write(tests, "b_test.sql", "do $$\nbegin\n  assert 1 = 1;\nend $$;\n")

        # a new assert file that nobody baselined is a failure, not a silent addition
        write(tests, "c_test.sql", "do $$\nbegin\n  assert 1 = 1;\nend $$;\n")
        problems = check_baseline(base, root)
        cases.append((str(any("not in the baseline" in p for p in problems)), "True"))

    failed = 0
    for got, want in cases:
        if got != want:
            failed += 1
            print("SELF-TEST FAILED")
            print("  got:  %s" % got)
            print("  want: %s" % want)
    if failed:
        print("self-test: %d of %d case(s) failed" % (failed, len(cases)))
        return 1
    print("self-test: ok, %d case(s)" % len(cases))
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("test_file", nargs="?")
    ap.add_argument("--output", default=None)
    ap.add_argument("--record", default=None)
    ap.add_argument("--summarize", default=None)
    ap.add_argument("--write-baseline", dest="write_baseline", default=None)
    ap.add_argument("--check-baseline", dest="check_baseline", default=None)
    ap.add_argument("--root", default=".", help="repository root, for the baseline modes")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()

    if args.self_test:
        return self_test()
    if args.write_baseline:
        n = write_baseline(args.write_baseline, args.root)
        print("wrote %d assert-mode file(s) to %s" % (n, args.write_baseline))
        return 0
    if args.check_baseline:
        problems = check_baseline(args.check_baseline, args.root)
        for p in problems:
            print("ASSERT-BASELINE: %s" % p, file=sys.stderr)
        if problems:
            print("::error::%d file(s) fall below the assert baseline - a file may gain assertions, never lose them" % len(problems), file=sys.stderr)
            return 1
        print("assert baseline: every assert-mode file is at or above its recorded count")
        return 0
    if args.summarize:
        print(summarize(args.summarize))
        return 0
    if not args.test_file:
        ap.error("a test file is required unless --summarize or --self-test is used")

    c = classify(args.test_file, args.output)
    print(format_line(args.test_file, c))
    if args.record:
        try:
            with open(args.record, "a", encoding="utf-8") as fh:
                fh.write(record_row(args.test_file, c) + "\n")
        except OSError as exc:
            # A count that cannot be recorded must not fail the suite it describes.
            print("count record failed: %s" % exc, file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
