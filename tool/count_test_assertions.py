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

The count is also a gate, and the gate is the point of the file. A count that
cannot be read is not a count of zero:

  * `--gate`, per file, fails the run when the captured output could not be read at
    all, when a pgTAP file's plan disagrees with the ok lines it printed, or when a
    pgTAP file declares an empty plan. The first shape is what a file full of
    assertions that print nothing looks like from the outside - PERFORM'd pgTAP
    assertions count towards `finish()` and print no ok line - and it is the shape
    that went green while asserting nothing until the failure it was written to
    detect happened to be present.

  * `--gate-report`, once per run, prints the mode breakdown including the zeroes,
    because "found nothing" and "did not run" have to look different in a log, and
    fails when any recorded row is unreadable or when no row was recorded at all.

  * mode=none is deliberately NOT a gate failure. Those files raise on failure and
    their verdict is the psql exit code under ON_ERROR_STOP, which is a real gate
    that no counter can read. 72 files in this suite are that shape and they assert
    plenty; failing them for being unreadable would teach the team to ignore this.

Usage:
  count_test_assertions.py --output <captured psql output> [--record <tsv>] [--gate] <test file>
  count_test_assertions.py --summarize <tsv>
  count_test_assertions.py --gate-report <tsv>
  count_test_assertions.py --self-test
"""

import argparse
import re
import sys

PLAN = re.compile(r"^\s*1\.\.(\d+)\s*$")
OK = re.compile(r"^\s*ok\s+(\d+)\b")
NOT_OK = re.compile(r"^\s*not ok\s+(\d+)\b")
ASSERT = re.compile(r"^\s*assert\b", re.IGNORECASE)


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


def gate_verdict(c, output_file):
    """Why this file's count cannot be trusted, or None when it can."""
    if output_file and read_text(output_file) is None:
        return "the run's captured output could not be read: %s" % output_file
    if c["mode"] != "tap":
        return None
    if c["mismatch"]:
        return "planned %s assertion(s) but printed %d ok and %d not ok" % (
            "none" if c["plan"] is None else c["plan"], c["ok"], c["not_ok"])
    if c["plan"] == 0:
        return "declared an empty plan (1..0)"
    return None


def gate_report(path):
    """(line, error): the breakdown printed on every run, and what makes it a failure."""
    text = read_text(path)
    if text is None:
        return None, "the recorded counts could not be read: %s" % path
    rows = [r.split("\t") for r in text.splitlines() if r.strip()]
    rows = [r for r in rows if len(r) >= 5]
    if not rows:
        return None, "no per-file counts were recorded: %s" % path
    assert_files = tap_files = none_files = bad = 0
    for mode, _name, plan, ok, not_ok in rows:
        if mode == "tap":
            tap_files += 1
            expected = int(plan) if plan else int(ok or 0)
            if expected != int(ok or 0) + int(not_ok or 0):
                bad += 1
            elif plan and int(plan) == 0:
                bad += 1
        elif mode == "assert":
            assert_files += 1
        else:
            none_files += 1
    line = ("gate: %d file(s) - %d assert-mode, %d pgTAP, %d exit-code-only; "
            "%d unreadable count(s)"
            % (len(rows), assert_files, tap_files, none_files, bad))
    if bad:
        return line, "%d file(s) have a count that cannot be read" % bad
    return line, None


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

        # The gate: the shapes that must fail it, and the shapes that must not.
        gate_cases = []

        def gate(label, verdict, want_none):
            gate_cases.append((label, verdict is None, want_none))

        gate("plan matches the ok lines",
             gate_verdict(classify(tap_src, tap_out), tap_out), True)
        gate("plan 5, printed 2",
             gate_verdict(classify(tap_src, short_out), short_out), False)
        gate("a failing file still plans what it ran",
             gate_verdict(classify(tap_src, bad_out), bad_out), True)
        # The shape that would have passed silently: the assertions are there in the
        # output, but not where the counter looks. A pgTAP assertion reached through
        # RAISE NOTICE prints this way, and a PERFORM'd one prints nothing at all.
        notice_out = write(tmp, "n.out", "1..5\n" + "".join(
            "NOTICE:  ok %d - via notice\n" % n for n in range(1, 6)))
        gate("five ok lines the counter cannot read",
             gate_verdict(classify(tap_src, notice_out), notice_out), False)
        zero_src = write(tmp, "z.sql", "select plan(0);\n")
        zero_out = write(tmp, "z.out", "1..0\n")
        gate("an empty plan", gate_verdict(classify(zero_src, zero_out), zero_out), False)
        gate("exit-code-only is allowed",
             gate_verdict(classify(plain_src, plain_out), plain_out), True)
        gate("assert-mode is allowed",
             gate_verdict(classify(assert_src, empty_out), empty_out), True)
        gate("output that could not be read",
             gate_verdict(classify(tap_src, os.path.join(tmp, "absent.out")),
                          os.path.join(tmp, "absent.out")), False)

        # The report prints its breakdown including the zeroes, and fails on a bad row.
        line, err = gate_report(tsv)
        cases.append((line,
                      "gate: 3 file(s) - 1 assert-mode, 1 pgTAP, 1 exit-code-only; "
                      "0 unreadable count(s)"))
        cases.append((str(err), "None"))
        bad_tsv = write(tmp, "bad.tsv", record_row("s.sql", classify(tap_src, short_out)) + "\n")
        line, err = gate_report(bad_tsv)
        cases.append((line,
                      "gate: 1 file(s) - 0 assert-mode, 1 pgTAP, 0 exit-code-only; "
                      "1 unreadable count(s)"))
        cases.append((str(err), "1 file(s) have a count that cannot be read"))
        cases.append((str(gate_report(os.path.join(tmp, "absent.tsv"))[0]), "None"))

    failed = 0
    for label, got, want in gate_cases:
        if got != want:
            failed += 1
            print("SELF-TEST FAILED (gate)")
            print("  case: %s" % label)
            print("  got:  %s" % got)
            print("  want: %s" % want)
    cases = [(str(a), str(b)) for a, b in cases]
    for got, want in cases:
        if got != want:
            failed += 1
            print("SELF-TEST FAILED")
            print("  got:  %s" % got)
            print("  want: %s" % want)
    if failed:
        print("self-test: %d of %d case(s) failed"
              % (failed, len(cases) + len(gate_cases)))
        return 1
    print("self-test: ok, %d case(s)" % (len(cases) + len(gate_cases)))
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("test_file", nargs="?")
    ap.add_argument("--output", default=None)
    ap.add_argument("--record", default=None)
    ap.add_argument("--summarize", default=None)
    ap.add_argument("--gate-report", default=None)
    ap.add_argument("--gate", action="store_true")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()

    if args.self_test:
        return self_test()
    if args.summarize:
        print(summarize(args.summarize))
        return 0
    if args.gate_report:
        line, err = gate_report(args.gate_report)
        if line:
            print(line)
        if err:
            print("gate failed: %s" % err, file=sys.stderr)
            return 1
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
    if args.gate:
        reason = gate_verdict(c, args.output)
        if reason:
            print("gate failed: %s: %s" % (args.test_file, reason), file=sys.stderr)
            return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
