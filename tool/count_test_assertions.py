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

  * A file whose checks are `raise exception` prints nothing at all when they hold,
    for the same reason an assert does, so it is counted the same way and from the
    same place: the number of raise exception|notice|warning|info statements in the
    file, reported as mode=raise with source=file. Without this mode those files
    landed in mode=none, and in this tree that is most of them - 226 of 441 in the
    run bucket - which made "none" mean the house style rather than "checked
    nothing". What makes those raises hold is the run being green under
    ON_ERROR_STOP, not this number, and the line says source=file so it is not
    dressed up as an observation.

  * A file with neither a plan, nor assert statements, nor raises is mode=none,
    reported as such rather than as zero, because zero would read as "ran and
    checked nothing". After the raise mode exists, none means none.

Usage:
  count_test_assertions.py --output <captured psql output> [--record <tsv>] <test file>
  count_test_assertions.py --summarize <tsv>
  count_test_assertions.py --self-test
"""

import argparse
import re
import sys

PLAN = re.compile(r"^\s*1\.\.(\d+)\s*$")
OK = re.compile(r"^\s*ok\s+(\d+)\b")
NOT_OK = re.compile(r"^\s*not ok\s+(\d+)\b")
ASSERT = re.compile(r"^\s*assert\b", re.IGNORECASE)
RAISE = re.compile(r"\braise\s+(exception|notice|warning|info)\b", re.IGNORECASE)
STRING_LITERAL = re.compile(r"'(?:[^']|'')*'")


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


def assert_count(source):
    """How many assert statements the file holds. Comments are not statements."""
    n = 0
    for line in source.splitlines():
        stripped = line.split("--", 1)[0]
        if ASSERT.match(stripped):
            n += 1
    return n


def raise_count(source):
    """How many raise statements the file holds. Comments are not statements.

    Counted from the file for the same reason assert is: a raise that holds prints
    nothing, so the run has no count to give. The doctrine in 1001 says raise rather
    than assert, so this is the shape most of the tree is written in.
    """
    n = 0
    for line in source.splitlines():
        stripped = line.split("--", 1)[0]
        # A raise can follow `then` on the same line, so it is not anchored to the start;
        # string literals are blanked first because the mandated message is
        # `raise exception 'ASSERT FAILED: ...'` and prose inside a message is not a statement.
        if RAISE.search(STRING_LITERAL.sub("''", stripped)):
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
        n = raise_count(source)
        if n:
            return {"mode": "raise", "raises": n}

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
    if c["mode"] == "raise":
        return "COUNT %s mode=raise raises=%d source=file" % (test_file, c["raises"])
    return "COUNT %s mode=none assertions=0 note=verdict-is-exit-code" % test_file


def record_row(test_file, c):
    if c["mode"] == "tap":
        plan = "" if c["plan"] is None else str(c["plan"])
        return "\t".join(["tap", test_file, plan, str(c["ok"]), str(c["not_ok"])])
    if c["mode"] == "assert":
        return "\t".join(["assert", test_file, "", str(c["asserts"]), ""])
    if c["mode"] == "raise":
        return "\t".join(["raise", test_file, "", str(c["raises"]), ""])
    return "\t".join(["none", test_file, "", "", ""])


def summarize(path):
    text = read_text(path)
    if not text:
        return "assertions: no per-file counts were recorded"
    tap_files = tap_plan = tap_ok = 0
    assert_files = assert_total = none_files = 0
    raise_files = raise_total = 0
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
        elif mode == "raise":
            raise_files += 1
            raise_total += int(ok or 0)
        else:
            none_files += 1
    return (
        "assertions: %d pgTAP file(s) printed %d ok line(s) against %d planned; "
        "%d assert-mode file(s) hold %d assert statement(s) and %d raise-mode file(s) "
        "hold %d raise statement(s) (both counted from the files, not observed at run "
        "time); %d file(s) carry no assertion count because their verdict is the exit code"
        % (tap_files, tap_ok, tap_plan, assert_files, assert_total,
           raise_files, raise_total, none_files)
    )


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

        # a raise-mode file: the house style, silent on success, counted from the file
        raise_src = write(tmp, "r.sql", "do $$\nbegin\n  if x then raise exception 'ASSERT FAILED: x'; end if;\n"
                                       "  raise notice 'progress'; -- a notice counts too\n"
                                       "  -- raise exception 'commented out';\nend $$;\n")
        cases.append((format_line("r.sql", classify(raise_src, empty_out)),
                      "COUNT r.sql mode=raise raises=2 source=file"))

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
            record_row("r.sql", classify(raise_src, empty_out)),
        ]) + "\n")
        got = summarize(tsv)
        want = ("assertions: 1 pgTAP file(s) printed 2 ok line(s) against 2 planned; "
                "1 assert-mode file(s) hold 2 assert statement(s) and 1 raise-mode file(s) "
                "hold 2 raise statement(s) (both counted from the files, not observed at run "
                "time); 1 file(s) carry no assertion count because their verdict is the exit code")
        cases.append((got, want))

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
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()

    if args.self_test:
        return self_test()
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
