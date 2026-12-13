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

  * The count is also a gate. tool/test_assert_count_baseline.tsv records every
    assert-mode file's count, and --baseline fails the run when a file's count falls
    below its line, when a new assert-mode file has no line, or when a line went
    stale. Without that, "the suite is green" says the files were handed to psql
    and says nothing about whether the assertions are still in them: deleting an
    assert from a passing file changes nothing but a number in a log nobody reads.

Usage:
  count_test_assertions.py --output <captured psql output> [--record <tsv>] <test file>
  count_test_assertions.py --summarize <tsv>
  count_test_assertions.py --mode-only <test file>
  count_test_assertions.py --baseline <baseline.tsv> --tests-dir <dir> [--exclude <path>]...
  count_test_assertions.py --write-baseline <out.tsv> --tests-dir <dir> [--exclude <path>]...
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


def parse_baseline(text):
    base = {}
    for line in (text or "").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        name, _, n = line.partition("\t")
        try:
            base[name.strip()] = int(n.strip())
        except ValueError:
            return None
    return base


def baseline_problems(baseline_text, generated_text):
    """Every way the tree's assert counts disagree with the committed baseline.

    The baseline is a claim about the files, so the comparison is between the
    committed file and a fresh walk of the tree, not between the committed file and
    one run: an assert-mode file's count is its assert statements, and that number
    does not depend on a database being reachable. A count that fell is the defect
    this file exists for. A count that rose is a line that must be raised in the same
    commit, or the baseline rots downward and the next deletion goes unnoticed.
    """
    base = parse_baseline(baseline_text)
    if base is None:
        return ["BAD BASELINE LINE: every line must be path<TAB>count"]
    gen = parse_baseline(generated_text)
    if gen is None:
        return ["BAD GENERATED LINE: every line must be path<TAB>count"]
    problems = []
    for name in sorted(base):
        if name not in gen:
            problems.append(
                "MISSING %s: baselined at %d assert statement(s) and the file no longer "
                "holds any, so its assertions are gone or commented out" % (name, base[name])
            )
    for name in sorted(gen):
        if name not in base:
            problems.append(
                "NEW %s: %d assert statement(s) and no baseline line; add one to "
                "tool/test_assert_count_baseline.tsv in this commit" % (name, gen[name])
            )
        elif gen[name] < base[name]:
            problems.append(
                "DROPPED %s: %d assert statement(s) where the baseline says %d"
                % (name, gen[name], base[name])
            )
        elif gen[name] > base[name]:
            problems.append(
                "RAISED %s: %d assert statement(s) where the baseline says %d; raise the "
                "line in tool/test_assert_count_baseline.tsv in this commit"
                % (name, gen[name], base[name])
            )
    return problems


def write_baseline(tests_dir, excludes):
    """One `path<TAB>count` line per assert-mode file, from the files alone.

    Nothing here reads a run: an assert-mode file's count is its assert statements,
    which is why the line says source=file. The exclusion set is the workflow's own
    list, passed in, so the baseline covers exactly the population the job runs.
    """
    import os

    skip = set(excludes or [])
    rows = []
    for root, dirs, files in os.walk(tests_dir):
        dirs[:] = [d for d in dirs if d != "vendor"]
        for name in sorted(files):
            if not name.endswith(".sql"):
                continue
            path = os.path.join(root, name).replace(os.sep, "/")
            if path in skip:
                continue
            c = classify(path, None)
            if c["mode"] == "assert":
                rows.append((path, c["asserts"]))
    return "".join("%s\t%d\n" % (p, n) for p, n in sorted(rows))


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

        # the count is a gate, not a log line: a file that lost an assert has to fail
        # the run and name itself, and a file that gained one has to raise its line in
        # the same commit or the baseline rots downward
        base_tsv = "a.sql\t2\n"
        cases.append(("; ".join(baseline_problems(base_tsv, "a.sql\t2\n")), ""))

        cases.append(("; ".join(baseline_problems(base_tsv, "a.sql\t1\n")),
                      "DROPPED a.sql: 1 assert statement(s) where the baseline says 2"))

        cases.append(("; ".join(baseline_problems(base_tsv, "a.sql\t3\n")),
                      "RAISED a.sql: 3 assert statement(s) where the baseline says 2; raise "
                      "the line in tool/test_assert_count_baseline.tsv in this commit"))

        cases.append(("; ".join(baseline_problems(base_tsv, "")),
                      "MISSING a.sql: baselined at 2 assert statement(s) and the file no "
                      "longer holds any, so its assertions are gone or commented out"))

        cases.append(("; ".join(baseline_problems(base_tsv, "a.sql\t2\nn.sql\t2\n")),
                      "NEW n.sql: 2 assert statement(s) and no baseline line; add one to "
                      "tool/test_assert_count_baseline.tsv in this commit"))

        # the mode is decided from the file before the run, so the loop can keep the
        # NOTICEs of an assert-mode file and drop psql's quiet flag for exactly those
        cases.append((classify(assert_src, None)["mode"], "assert"))
        cases.append((classify(plain_src, None)["mode"], "none"))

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
    ap.add_argument("--mode-only", default=None)
    ap.add_argument("--baseline", default=None)
    ap.add_argument("--write-baseline", dest="write_baseline_path", default=None)
    ap.add_argument("--tests-dir", default=None)
    ap.add_argument("--exclude", action="append", default=[])
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()

    if args.self_test:
        return self_test()
    if args.mode_only:
        # The mode before the run, so the loop can decide whether to keep psql's
        # NOTICEs: an assert-mode file prints nothing on success, and its notices are
        # the only line in the log that says which case it checked.
        print(classify(args.mode_only, None)["mode"])
        return 0
    if args.write_baseline_path:
        if not args.tests_dir:
            ap.error("--write-baseline needs --tests-dir")
        text = write_baseline(args.tests_dir, args.exclude)
        with open(args.write_baseline_path, "w", encoding="utf-8") as fh:
            fh.write(text)
        print("baseline: %d assert-mode file(s) written to %s"
              % (text.count("\n"), args.write_baseline_path))
        return 0
    if args.baseline:
        text = read_text(args.baseline)
        if text is None:
            print("baseline: %s could not be read" % args.baseline)
            return 1
        if not args.tests_dir:
            ap.error("--baseline needs --tests-dir")
        problems = baseline_problems(text, write_baseline(args.tests_dir, args.exclude))
        for line in problems:
            print("BASELINE %s" % line)
        if problems:
            print("baseline: %d file(s) disagree with %s" % (len(problems), args.baseline))
            return 1
        print("baseline: every assert-mode file matches %s" % args.baseline)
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
