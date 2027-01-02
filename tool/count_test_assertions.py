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

COVERAGE of the plan-versus-recorded report, stated here because a check that hides its
limits is a check you cannot trust:

  * It reports on files that declare a plan in their own source. A file with no plan is
    not its population, and says nothing about it either way.
  * recorded is the larger of the per-line ok/not-ok count and finish()'s summary total,
    because neither source is complete on its own: a DO-block-wrapped assertion records
    without a per-line ok, and a file can print ok lines and no summary.
  * A no_plan file has no declared count to compare against, so only the zero-recorded
    half of the rule applies to it, and a non-zero count is reported as unknown rather
    than as a pass.
  * A file whose plan is computed from the same expression that decides whether the
    assertions run can agree with itself at zero, and no counter outside the file can see
    that. It is a defect in the file's design, not a gap this report can close.
  * Completion comes from the exit code, not from the output. classify() takes the code psql
    returned and reports mode=error only when it is non-zero, because that is the fact the job
    itself acts on. An ERROR line in a run that exited 0 is reported as a note beside the real
    mode - `(ERROR line, exit 0)` - rather than as a failure, because a suite file is free to
    turn ON_ERROR_STOP off for one expected refusal: supabase/tests/1243_reapply_is_a_noop_test.sql
    does exactly that at its line 23 and exits 0. When no exit code is supplied the output is
    all there is, an ERROR line then means mode=error, and the note says the code was not
    supplied so the row never claims more than it was given.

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
import tempfile
from pathlib import Path

PLAN = re.compile(r"^\s*1\.\.(\d+)\s*$")
# A run that dies prints an error, and an error is not silence: psql prefixes it with the
# file and the line ("psql:/path:33: ERROR:  ..."), so this matches that and the bare form.
# It is read before the counts, because a file that died halfway has recorded a prefix of
# its assertions and comparing that prefix to the plan would call a crash a short run.
PSQL_ERROR = re.compile(r"(?m)^(?:psql:[^\n]*?:)?\s*ERROR:")
# The plan a file declares in its own source, read through strip_comments: the word "plan"
# appears in prose in these files - 638's "every active plan (636 and 637)" is the instance
# that put a file on a list it did not belong on.
SOURCE_PLAN = re.compile(r"(?im)^\s*select\s+plan\s*\(\s*(\d+)\s*\)")
NO_PLAN = re.compile(r"(?i)\bno_plan\b")
# finish()'s summary, in the shapes pgTAP prints it. The total is what is wanted, never
# the failures: "failed 2 tests of 8" recorded eight results.
SUMMARY_ALL = re.compile(r"\bAll\s+(\d+)\s+tests?\s+passed\b")
SUMMARY_FAILED = re.compile(r"\bfailed\s+(\d+)\s+tests?\s+of\s+(\d+)\b")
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


def plan_from_source(source):
    """The plan the file declares in its own source, or None. Comments are not code."""
    if source is None:
        return None
    m = SOURCE_PLAN.search(strip_comments(source))
    return int(m.group(1)) if m else None


def recorded_count(output):
    """(recorded, per_line, summary): the larger of the per-line count and the summary total.

    Neither source is sufficient alone. A pgTAP assertion wrapped in a DO block records
    without printing a per-line ok - 1440 records eight and prints none, while finish()
    says "failed 2 tests of 8" - and a file can print eight ok lines and no summary at all
    (1436). The larger of the two counts both, and the max means a run that prints both is
    not counted twice.
    """
    per_line = 0
    summary = 0
    for line in output.splitlines():
        if OK.match(line) or NOT_OK.match(line):
            per_line += 1
        m = SUMMARY_ALL.search(line)
        if m:
            summary = max(summary, int(m.group(1)))
        m = SUMMARY_FAILED.search(line)
        if m:
            summary = max(summary, int(m.group(2)))
    return max(per_line, summary), per_line, summary


def plan_verdict(source, output):
    """(verdict, declared, recorded): ok, zero, short, or unknown.

    unknown is the honest answer for the two shapes this cannot decide, and it says so
    rather than guessing: a file that declares no plan is not this rule's population, and a
    no_plan file has no declared count to compare against - only the zero half applies.
    """
    stripped = strip_comments(source or "")
    declared = plan_from_source(source)
    recorded = recorded_count(output)[0]
    if NO_PLAN.search(stripped):
        return ("zero" if recorded == 0 else "unknown", declared, recorded)
    if declared is None:
        return ("unknown", None, None)
    if recorded == 0:
        return ("zero", declared, recorded)
    if recorded < declared:
        return ("short", declared, recorded)
    return ("ok", declared, recorded)


def classify(test_file, output_file, exit_code=None):
    """The mode for one file, with the exit code as the authority on whether it completed.

    Two classifiers for one fact is how a table comes to be wrong: grepping the output for
    an ERROR line and reading the exit code agree only while every per-file psql call carries
    ON_ERROR_STOP=1, and a suite file is free to turn that off for an expected refusal - 1243
    does exactly that and exits 0. So completion comes from the exit code, which is what the
    job itself acts on, and an ERROR line in a run that exited 0 is reported as a note beside
    the real mode rather than replacing it. With no exit code supplied, the output is all
    there is, and the row says so rather than guessing.
    """
    output = read_text(output_file) if output_file else None
    source = read_text(test_file)

    saw_error_line = bool(output is not None and PSQL_ERROR.search(output))
    note = ""
    if exit_code is not None:
        if exit_code != 0:
            # A run that died is an error whatever else it printed: a plan line and a prefix
            # of ok lines do not make a crashed run a short one.
            return {"mode": "error", "note": "exit %d" % exit_code}
        if saw_error_line:
            note = "ERROR line, exit 0"
    elif saw_error_line:
        # No exit code to go on, so the output is all there is: a run that printed an ERROR
        # line and whose completion nobody recorded is reported as an error rather than
        # quietly counted as a silent file.
        return {"mode": "error", "note": "exit code not supplied"}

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
                "note": note,
            }

    if source is not None:
        n = assert_count(source)
        if n:
            return {"mode": "assert", "asserts": n, "note": note}

    return {"mode": "none", "note": note}


def format_line(test_file, c):
    if c["mode"] == "tap":
        plan = "-" if c["plan"] is None else str(c["plan"])
        return (
            "COUNT %s mode=tap plan=%s ok=%d not_ok=%d mismatch=%d"
            % (test_file, plan, c["ok"], c["not_ok"], c["mismatch"])
        )
    if c["mode"] == "assert":
        return "COUNT %s mode=assert asserts=%d source=file" % (test_file, c["asserts"])
    if c["mode"] == "error":
        return "COUNT %s mode=error note=run-did-not-complete" % test_file
    return "COUNT %s mode=none assertions=0 note=verdict-is-exit-code" % test_file


def record_row(test_file, c, declared=None, verdict=None):
    """The TSV row. The last two fields carry the plan check, so the summary can report the
    denominator instead of leaving it to whoever greps the log."""
    def tail():
        # The note is the eighth field: it carries what the mode cannot, such as an ERROR line
        # in a run that exited 0. Appended last so an older reader of seven fields still works.
        return ["" if declared is None else str(declared), verdict or "", c.get("note", "")]
    if c["mode"] == "tap":
        plan = "" if c["plan"] is None else str(c["plan"])
        return "\t".join(["tap", test_file, plan, str(c["ok"]), str(c["not_ok"])] + tail())
    if c["mode"] == "assert":
        return "\t".join(["assert", test_file, "", str(c["asserts"]), ""] + tail())
    if c["mode"] == "error":
        return "\t".join(["error", test_file, "", "", ""] + tail())
    return "\t".join(["none", test_file, "", "", ""] + tail())


def table_rows(path):
    """The per-file classification as markdown rows, so the page shows the table, not a count.

    One row per file, with the mode it was classified as, the plan it declared, what the
    run recorded, and the plan verdict where there is one. A reader who cannot see this
    cannot tell a file that asserted from a file that printed nothing.
    """
    text = read_text(path) or ""
    rows = []
    for row in text.splitlines():
        parts = row.split("\t")
        if len(parts) < 5:
            continue
        mode, name, plan, ok, not_ok = parts[0], parts[1], parts[2], parts[3], parts[4]
        declared = parts[5] if len(parts) > 5 else ""
        verdict = parts[6] if len(parts) > 6 else ""
        note = parts[7] if len(parts) > 7 else ""
        if mode == "tap":
            recorded = "%s of %s" % (int(ok or 0) + int(not_ok or 0), plan or "?")
        elif mode == "assert":
            recorded = "%s assert(s) counted from the file" % (ok or 0)
        elif mode == "error":
            recorded = "did not complete"
        else:
            recorded = "nothing recorded"
        if note:
            recorded = "%s (%s)" % (recorded, note)
        # A plan verdict only exists where a plan was declared. "unknown" against the other
        # rows reads as a problem where the answer is "not applicable".
        verdict_cell = verdict if declared else "-"
        rows.append("| %s | %s | %s | %s | %s |"
                    % (name, mode, declared or "-", recorded, verdict_cell or "-"))
    return rows


def format_table(path):
    """The whole table: the header and one row per file. A count is not a table."""
    rows = table_rows(path)
    if not rows:
        return "No per-file classification was recorded."
    header = ["| file | mode | declared plan | recorded | plan verdict |",
              "| --- | --- | --- | --- | --- |"]
    return "\n".join(header + rows)


def summarize(path):
    text = read_text(path)
    if not text:
        return "assertions: no per-file counts were recorded"
    tap_files = tap_plan = tap_ok = 0
    assert_files = assert_total = none_files = error_files = 0
    plan_files = zero_files = short_files = 0
    for row in text.splitlines():
        parts = row.split("\t")
        if len(parts) < 5:
            continue
        mode, _name, plan, ok, _not_ok = parts[0], parts[1], parts[2], parts[3], parts[4]
        declared = parts[5] if len(parts) > 5 else ""
        verdict = parts[6] if len(parts) > 6 else ""
        if declared:
            plan_files += 1
            if verdict == "zero":
                zero_files += 1
            elif verdict == "short":
                short_files += 1
        if mode == "tap":
            tap_files += 1
            tap_plan += int(plan) if plan else int(ok or 0)
            tap_ok += int(ok or 0)
        elif mode == "assert":
            assert_files += 1
            assert_total += int(ok or 0)
        elif mode == "error":
            error_files += 1
        else:
            none_files += 1
    return (
        "assertions: %d pgTAP file(s) printed %d ok line(s) against %d planned; "
        "%d assert-mode file(s) hold %d assert statement(s) (counted from the files, "
        "not observed at run time); %d file(s) carry no assertion count because their "
        "verdict is the exit code; %d file(s) did not complete and are counted as "
        "errors, not as silence; %d file(s) declare a plan and were compared against it: "
        "%d recorded nothing, %d recorded fewer than they declared"
        % (tap_files, tap_ok, tap_plan, assert_files, assert_total, none_files, error_files,
           plan_files, zero_files, short_files)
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
        # ---- the plan-versus-recorded rule, and the two shapes it must not get wrong ----
        # 1436's shape: eight ok lines, no summary at all.
        tap8_src = write(tmp, "t8.sql", "select plan(8);\n")
        tap8_out = write(tmp, "t8.out", "\n".join("ok %d - t" % i for i in range(1, 9)) + "\n")
        cases.append((str(plan_verdict(read_text(tap8_src), read_text(tap8_out))),
                      "('ok', 8, 8)"))
        # 1440's shape: no per-line output, and finish()'s summary says eight.
        summary_out = write(tmp, "s8.out", "# failed 2 tests of 8\n")
        cases.append((str(plan_verdict(read_text(tap8_src), read_text(summary_out))),
                      "('ok', 8, 8)"))
        # a plan and nothing recorded is the case this exists for.
        nothing_out = write(tmp, "n8.out", "1..8\n")
        cases.append((str(plan_verdict(read_text(tap8_src), read_text(nothing_out))),
                      "('zero', 8, 0)"))
        # fewer than declared is short, not zero and not ok.
        short_out2 = write(tmp, "short8.out", "1..8\nok 1 - a\nok 2 - b\n")
        cases.append((str(plan_verdict(read_text(tap8_src), read_text(short_out2))),
                      "('short', 8, 2)"))
        # a run that died is an error, even with a plan line and ok lines printed first.
        died_out = write(tmp, "died.out", "1..8\nok 1 - a\npsql:/tmp/t8.sql:33: ERROR:  boom\n")
        cases.append((format_line("died.sql", classify(tap8_src, died_out)),
                      "COUNT died.sql mode=error note=run-did-not-complete"))
        # no_plan: only the zero half applies, and the rest is unknown rather than a guess.
        noplan_src = write(tmp, "np.sql", "select no_plan();\n")
        cases.append((str(plan_verdict(read_text(noplan_src), read_text(nothing_out))),
                      "('zero', None, 0)"))
        # the word plan in a comment is not a declared plan: 638's shape.
        comment_src = write(tmp, "c.sql", "-- every active plan (636 and 637)\nselect 1;\n")
        cases.append((str(plan_from_source(read_text(comment_src))), "None"))

        cases.append((format_line("p.sql", classify(plain_src, plain_out)),
                      "COUNT p.sql mode=none assertions=0 note=verdict-is-exit-code"))

        # the summary reads the recorded rows and adds them up
        tsv = write(tmp, "counts.tsv", "\n".join([
            record_row("t.sql", classify(tap_src, tap_out)),
            record_row("a.sql", classify(assert_src, empty_out)),
            record_row("p.sql", classify(plain_src, plain_out)),
        ]) + "\n")
        # the population line counts plan-declaring files and their verdicts, so the
        # denominator is reported rather than inferred from a grep
        tsv2 = write(tmp, "counts2.tsv", "\n".join([
            record_row("t8.sql", classify(tap8_src, tap8_out), 8, "ok"),
            record_row("n8.sql", classify(tap8_src, nothing_out), 8, "zero"),
            record_row("s8.sql", classify(tap8_src, short_out2), 8, "short"),
            record_row("a.sql", classify(assert_src, empty_out), None, "unknown"),
        ]) + "\n")
        got2 = summarize(tsv2)
        cases.append((got2.split("; ")[-1],
                      "3 file(s) declare a plan and were compared against it: "
                      "1 recorded nothing, 1 recorded fewer than they declared"))
        got = summarize(tsv)
        want = ("assertions: 1 pgTAP file(s) printed 2 ok line(s) against 2 planned; "
                "1 assert-mode file(s) hold 2 assert statement(s) (counted from the files, "
                "not observed at run time); 1 file(s) carry no assertion count because their "
                "verdict is the exit code; 0 file(s) did not complete and are counted as "
                "errors, not as silence; 0 file(s) declare a plan and were compared against "
                "it: 0 recorded nothing, 0 recorded fewer than they declared")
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

    with tempfile.TemporaryDirectory() as tmp:
        # THE GATE, driven through the real path: a source file and the output psql produced are
        # written to disk, classified, recorded into a tsv, and then read back by the mode ci.yml
        # runs, together with the list of files psql was handed. Starting from a tsv the test wrote
        # itself would prove the branch exists; the defects are the ones that survive the whole
        # pipeline, so these cases start where the pipeline starts.
        tsv_gate = Path(tmp) / "gate.tsv"
        ran = Path(tmp) / "ran.txt"
        shapes = [
            # name, source, the output psql produced, whether psql was handed it
            ("silent_plan", "SELECT plan(3);\nSELECT ok(true);\n", "1..3\n", True),
            ("short", "SELECT plan(3);\nSELECT ok(true);\n", "1..3\nok 1\n", True),
            ("empty_source", "", "", True),
            # comment-only, in the three shapes that were measured: a line comment, a block
            # comment, and comment lines with whitespace. strip_comments leaves nothing in any of
            # them and `source.strip()` leaves plenty, so a byte-size check passes all three. A
            # commented-out test is the shape someone reaches for when a test is inconvenient.
            ("comment_line", "-- nothing here\n", "", True),
            ("comment_block", "/* nothing here either */\n", "", True),
            ("comment_lines_ws", "-- one\n   \n-- two\n\t\n", "", True),
            # and the guard against over-stripping: a -- inside a string literal is text, so this
            # file carries a statement and must not be read as comment-only
            ("string_not_comment", "SELECT '-- not a comment';\n", "", True),
            ("good", "SELECT plan(2);\nSELECT ok(true);\n", "1..2\nok 1\nok 2\n", True),
            # A raise-based test: a DO block that asserts by raising and prints nothing when it
            # holds. Of the 454 .sql files under supabase/tests - vendor and quarantine excluded,
            # 444 of which the job hands to psql - 89 have no assert statement, no plan and no
            # ok/is/isnt call, and every one of them classifies as mode=none with a zero count.
            # A gate that reads that as "recorded nothing" fires on all 89.
            ("raises", "DO $$ BEGIN IF 1 <> 1 THEN RAISE EXCEPTION 'x'; END IF; END $$;\n", "", True),
            # handed to psql, never recorded: the recorder failed on this one
            ("never_recorded", "SELECT 1;\n", "", True),
        ]
        listed = []
        for name, src_text, out_text, _handed in shapes:
            src = Path(tmp) / ("%s.sql" % name)
            out = Path(tmp) / ("%s.log" % name)
            src.write_text(src_text, encoding="utf-8")
            out.write_text(out_text, encoding="utf-8")
            listed.append(str(src))
            if name == "never_recorded":
                continue
            c = classify(str(src), str(out), 0)
            verdict, declared, recorded = plan_verdict(src_text, out_text)
            with open(tsv_gate, "a", encoding="utf-8") as fh:
                fh.write(record_row(str(src), c, declared, verdict) + "\n")
        ran.write_text("\n".join(listed) + "\n", encoding="utf-8")
        gate = unrecorded_rows(str(tsv_gate), str(ran))
        named = "\n".join(gate)
        cases.append(("silent plan: %s" % ("finding" if "declared a plan of 3 and recorded none" in named
                                           else "pass"), "silent plan: finding"))
        cases.append(("short plan: %s" % ("finding" if "recorded 1 of a declared plan of 3" in named
                                          else "pass"), "short plan: finding"))
        cases.append(("no statement (0 bytes): %s" % ("finding" if "carries no statement" in named
                                                      else "pass"), "no statement (0 bytes): finding"))
        for shape in ("comment_line", "comment_block", "comment_lines_ws"):
            cases.append(("%s: %s" % (shape, "finding" if "%s.sql: the file carries no statement"
                                      % shape in named else "pass"), "%s: finding" % shape))
        cases.append(("a -- inside a string is not a comment: %s" % (
            "finding" if "string_not_comment.sql" in named else "not a finding"),
            "a -- inside a string is not a comment: not a finding"))
        cases.append(("raise-based test: %s" % ("finding" if "raises.sql" in named else "not a finding"),
                      "raise-based test: not a finding"))
        cases.append(("handed but not recorded: %s" % (
            "named" if "handed to psql and the table has no row for it" in named else "missed"),
            "handed but not recorded: named"))
        cases.append(("a fully recorded file: %s" % ("finding" if "good.sql" in named else "not a finding"),
                      "a fully recorded file: not a finding"))
        cases.append(("findings: %d" % len(gate), "findings: 8"))

    with tempfile.TemporaryDirectory() as tmp:
        # THE INPUTS THAT DEFEAT THE GATE, each of which returned [] in the version that shipped.
        # The recorder is invoked with `|| true`, so its failure arrives here as a missing or empty
        # table rather than as an error, and a gate that reads that as "no problems" reports a
        # sentence about a file it never read.
        good_src = Path(tmp) / "a_test.sql"
        good_src.write_text("SELECT plan(2);\nSELECT ok(true);\n", encoding="utf-8")
        one_list = Path(tmp) / "one.txt"
        one_list.write_text(str(good_src) + "\n", encoding="utf-8")

        # THE SENTENCE MUST PRINT THE DECLARED PLAN, NOT THE PRINTED ONE. 749_settlement_fix_test
        # declares plan(53) and a fixture printed 1..33, so the row carries 33 in the printed-plan
        # field (parts[2]) and 53 in the declared one (parts[5]). A finding that read the first said
        # "recorded 33 of a declared plan of 33", which reads as a pass.
        mixed = write(tmp, "declared_vs_printed.tsv",
                      "tap\t%s\t33\t33\t0\t53\tshort\t\n" % good_src)
        mixed_msg = "\n".join(unrecorded_rows(mixed, str(one_list)))
        cases.append(("declared plan in the sentence: %s" % (
            "declared 53" if "of a declared plan of 53" in mixed_msg else mixed_msg or "no finding"),
            "declared plan in the sentence: declared 53"))
        gone = os.path.join(tmp, "never-written.tsv")
        missing_problems = unrecorded_rows(gone, str(one_list))
        cases.append(("missing table: %s" % ("finding" if missing_problems
                                             and "no recorded table" in missing_problems[0]
                                             else "pass"),
                      "missing table: finding"))
        blank = write(tmp, "blank.tsv", "")
        blank_problems = unrecorded_rows(blank, str(one_list))
        cases.append(("empty table: %s" % ("finding" if blank_problems
                                           and "is empty" in blank_problems[0] else "pass"),
                      "empty table: finding"))
        # no list at all: the gate cannot say what the table should cover
        no_list = unrecorded_rows(str(blank), os.path.join(tmp, "no-list.txt"))
        cases.append(("no list of the files psql was handed: %s" % (
            "finding" if no_list and "no list" in no_list[0] else "pass"),
            "no list of the files psql was handed: finding"))
        empty_list = write(tmp, "empty-list.txt", "")
        cases.append(("an empty list: %s" % (
            "finding" if "list of files psql was handed is empty" in "\n".join(
                unrecorded_rows(str(blank), empty_list)) else "pass"),
            "an empty list: finding"))
        torn = write(tmp, "torn.tsv", "tap\t%s\t2\n" % good_src)
        cases.append(("torn row: %s" % ("named" if any(
                          "line 1 is not a recorded row" in p
                          for p in unrecorded_rows(torn, str(one_list))) else "skipped"),
                      "torn row: named"))
        # a row for a file psql was not handed is a finding: the table describes a run that did
        # not happen, which is the stale-table case
        other_src = Path(tmp) / "b_test.sql"
        other_src.write_text("SELECT plan(2);\nSELECT ok(true);\n", encoding="utf-8")
        stray = write(tmp, "stray.tsv", "tap\t%s\t2\t2\t0\t2\tok\n" % other_src)
        cases.append(("a row for a file psql was not handed: %s" % (
            "finding" if any("psql was not handed" in p for p in unrecorded_rows(stray, str(one_list)))
            else "pass"), "a row for a file psql was not handed: finding"))
        # a short table: one row, two files handed to psql
        two_list = write(tmp, "two.txt", "%s\n%s\n" % (good_src, other_src))
        full = write(tmp, "full.tsv",
                     "tap\t%s\t2\t2\t0\t2\tok\n" % good_src)
        short_problems = unrecorded_rows(full, two_list)
        cases.append(("2 files, 1 row: %s" % ("finding" if any(
                          "1 recorded row(s) for 2 file(s)" in p for p in short_problems) else "pass"),
                      "2 files, 1 row: finding"))
        # 1243's shape through the gate: an ERROR line beside a fully recorded plan is a real
        # shape in this suite, and it is not a finding. This case is why the note branch is gone.
        err_tsv = write(tmp, "error_line.tsv",
                        "tap\t%s\t2\t2\t0\t2\tok\tERROR line, exit 0\n" % good_src)
        cases.append(("ERROR line, plan recorded: %s" % (" ".join(
                          unrecorded_rows(err_tsv, str(one_list))) or "no finding"),
                      "ERROR line, plan recorded: no finding"))

    failed = 0
    for got, want in cases:
        if got != want:
            failed += 1
            print("SELF-TEST FAILED")
            print("  got:  %s" % got)
            print("  want: %s" % want)
    with tempfile.TemporaryDirectory() as tmp:
        tsv = Path(tmp) / "counts.tsv"
        tsv.write_text(
            "tap\tsupabase/tests/a_test.sql\t3\t3\t0\t3\tok\n"
            "assert\tsupabase/tests/b_test.sql\t\t5\t\t\t\n"
            "error\tsupabase/tests/c_test.sql\t\t\t\t\t\n"
            "none\tsupabase/tests/d_test.sql\t\t\t\t\t\n", encoding="utf-8")
        table = format_table(str(tsv))
        cases.append(("the table has a header and one row per file",
                      table.count("\n") == 5 and "| file | mode |" in table))
        cases.append(("a tap row shows what was recorded against what it declared",
                      "| supabase/tests/a_test.sql | tap | 3 | 3 of 3 | ok |" in table))
        cases.append(("an error row says it did not complete, not that it recorded nothing",
                      "| supabase/tests/c_test.sql | error | - | did not complete | - |" in table))
        cases.append(("a none row says nothing was recorded",
                      "| supabase/tests/d_test.sql | none | - | nothing recorded | - |" in table))
        empty = Path(tmp) / "empty.tsv"
        empty.write_text("", encoding="utf-8")
        cases.append(("an empty record says so instead of printing a header alone",
                      format_table(str(empty)) == "No per-file classification was recorded."))
        # A missing record is the state the table exists for: the suite died before writing
        # one. It has to read the same as an empty record, not raise.
        missing = Path(tmp) / "never-written.tsv"
        try:
            missing_table = format_table(str(missing))
        except Exception as exc:  # the failure is the finding
            missing_table = "raised %s" % type(exc).__name__
        cases.append(("a missing record reads like an empty one rather than raising",
                      missing_table == "No per-file classification was recorded."))
        # 1243's shape, which is the reason the exit code decides: a file that turns
        # ON_ERROR_STOP off for one expected refusal prints an ERROR line and exits 0.
        with tempfile.TemporaryDirectory() as tmp2:
            src_1243 = Path(tmp2) / "1243.sql"
            src_1243.write_text("BEGIN;\nSELECT plan(2);\n\\set ON_ERROR_STOP off\n"
                                "SELECT 1;\n\\set ON_ERROR_STOP on\nROLLBACK;\n", encoding="utf-8")
            out_1243 = Path(tmp2) / "1243.log"
            out_1243.write_text("1..2\nok 1\npsql:x:4: ERROR:  refused, as designed\nok 2\n",
                                encoding="utf-8")
            cases.append(("an ERROR line in a run that exited 0 is not an error row",
                          classify(str(src_1243), str(out_1243), 0)["mode"] == "tap"))
            cases.append(("and the row says so rather than staying silent",
                          classify(str(src_1243), str(out_1243), 0).get("note") == "ERROR line, exit 0"))
            cases.append(("a non-zero exit is an error row even with no ERROR line",
                          classify(str(src_1243), str(out_1243), 2)["mode"] == "error"))
            cases.append(("with no exit code supplied the output is the only evidence",
                          classify(str(src_1243), str(out_1243))["mode"] == "error"))
        tsv_note = Path(tmp) / "note.tsv"
        tsv_note.write_text(
            "tap\tsupabase/tests/a_test.sql\t2\t2\t0\t2\tok\tERROR line, exit 0\n"
            "assert\tsupabase/tests/b_test.sql\t\t5\t\t\t\n", encoding="utf-8")
        note_table = format_table(str(tsv_note))
        cases.append(("the note is rendered beside what was recorded",
                      "2 of 2 (ERROR line, exit 0)" in note_table))
        cases.append(("a plan verdict is not claimed where no plan was declared",
                      "| supabase/tests/b_test.sql | assert | - | 5 assert(s) counted from the file | - |"
                      in note_table))
    if failed:
        print("self-test: %d of %d case(s) failed" % (failed, len(cases)))
        return 1
    print("self-test: ok, %d case(s)" % len(cases))
    return 0


def unrecorded_rows(path, files_from):
    """The findings in a recorded table: what it cannot read, and what it covers badly.

    THE GATE THE TABLE WAS ALREADY COMPUTING. plan_verdict() returns zero, short, ok or unknown
    and record_row() writes it, and until now nothing acted on it: ci.yml decided pass or fail
    from psql's exit code and a grep for "not ok", so a file that printed its plan and no
    assertions, and a 0-byte file that printed nothing at all, both read green.

    A ZERO COUNT IS NOT A FINDING ON ITS OWN, and that is the correction this function carries.
    A raise-based test - a DO block that asserts by raising, silent when it holds - prints no
    plan, no ok line and has no assert statement, so it classifies as mode=none with a zero
    count, and so do 89 of the 454 .sql files under supabase/tests - vendor and quarantine
    excluded, 444 of which the job hands to psql. Reading that count as "recorded nothing" fires
    on all 89. What the count cannot tell apart is a file with no assertion
    mechanism from a file with nothing in it, so the gate takes the list of files psql was handed
    and reads each file's own source: a source that carries no statement is a finding - blank, every
    line a -- comment, or inside a block comment, which is the shape someone reaches for when a test
    is inconvenient - as is a declared plan that recorded nothing or less than it declared, while a
    file with no assertion mechanism is not.

    AN INPUT THE GATE CANNOT READ IS A FINDING TOO. The tsv is written only inside the per-file
    loop, so a loop body that never ran leaves no file; a recorder that fails on every file leaves
    an empty one; a half-written row is what a parser skips. Each of those used to arrive here as
    no rows, no problems, and the sentence "every file in the run recorded assertions" - this
    mode's own defect one level up, a gate reporting on a file it could not read. So a missing
    table, a missing or empty file list, a table with no parsed row, a torn row, a row for a file
    psql was not handed, a file handed to psql with no row, and a row count that disagrees with
    the list are each named.

    AN ERROR LINE IS NOT A FINDING. An earlier version failed a row whose note mentioned an
    ERROR line, which failed 1243 - the shape classify()'s docstring describes: ON_ERROR_STOP off
    for one expected refusal, an ERROR line printed, exit 0, and the plan fully recorded. The
    recorded count is the evidence here, and a file that prints an ERROR line and records nothing
    is caught by the plan rules above.
    """
    problems = []
    listing = read_text(files_from)
    if listing is None:
        problems.append("%s: no list of the files psql was handed - the gate cannot say what the "
                        "table should cover" % files_from)
        return problems
    listed = [line.strip() for line in listing.splitlines() if line.strip()]
    if not listed:
        problems.append("%s: the list of files psql was handed is empty" % files_from)
        return problems
    text = read_text(path)
    if text is None:
        problems.append("%s: no recorded table - the run wrote none, so nothing was counted" % path)
        return problems
    lines = [line for line in text.splitlines() if line.strip()]
    if not lines:
        problems.append("%s: the recorded table is empty - no file in the run recorded a count" % path)
        return problems
    rows = 0
    seen = set()
    for lineno, row in enumerate(lines, 1):
        parts = row.split("\t")
        if len(parts) < 5:
            problems.append("%s: line %d is not a recorded row (%d field(s), 5 required)"
                            % (path, lineno, len(parts)))
            continue
        rows += 1
        mode, name, plan, ok, not_ok = parts[0], parts[1], parts[2], parts[3], parts[4]
        # parts[2] is the plan the RUN printed, parts[5] is the plan the FILE declares. They are
        # different facts and both are in the row, so a finding that says "of a declared plan"
        # has to read the declared one: a fixture whose printed plan is 1..33 for a file that
        # declares plan(53) otherwise produces "recorded 33 of a declared plan of 33", a finding
        # whose own words read as a pass.
        declared = parts[5] if len(parts) > 5 else ""
        verdict = parts[6] if len(parts) > 6 else ""
        seen.add(name)
        if mode == "error":
            # A run that died is the job's business, not this mode's: it is already red there,
            # and counting it here would name the same file twice for one cause.
            continue
        if name not in listed:
            problems.append("%s: a row for a file psql was not handed" % name)
            continue
        source = read_text(name)
        if source is None:
            problems.append("%s: the row names a file that is not in this tree" % name)
            continue
        try:
            code = strip_comments(source)
        except UnterminatedComment:
            problems.append("%s: its block comment never ends, so nothing in the file can be "
                            "counted" % name)
            continue
        if not code.strip():
            problems.append("%s: the file carries no statement - every line is blank, a -- comment, "
                            "or inside a block comment, so a green from it means nothing" % name)
            continue
        try:
            recorded = int(ok or 0) + int(not_ok or 0)
        except ValueError:
            problems.append("%s: line %d records a count that is not a number (%s)"
                            % (path, lineno, ok))
            continue
        if verdict == "short":
            problems.append("%s: recorded %d of a declared plan of %s"
                            % (name, recorded, declared or plan or "?"))
        elif verdict == "zero":
            problems.append("%s: declared a plan of %s and recorded none"
                            % (name, declared or plan or "?"))
    for name in listed:
        if name not in seen:
            problems.append("%s: handed to psql and the table has no row for it" % name)
    if rows != len(listed):
        problems.append("%s: %d recorded row(s) for %d file(s) handed to psql"
                        % (path, rows, len(listed)))
    return problems


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("test_file", nargs="?")
    ap.add_argument("--output", default=None)
    ap.add_argument("--record", default=None)
    ap.add_argument("--summarize", default=None)
    ap.add_argument("--table", default=None, help="print the per-file classification as a markdown table")
    ap.add_argument("--require-recorded", dest="require_recorded", default=None,
                    help="read a recorded tsv and exit 1 naming every file that recorded no "
                         "assertions or fewer than it declared; this is the gate, not a report")
    ap.add_argument("--files-from", dest="files_from", default=None,
                    help="with --require-recorded: a file listing every test file psql was handed, "
                         "one path per line. Required with the gate, because the row count and the "
                         "per-file source check both come from it: a table cannot be gated without "
                         "one, and a zero count is not a finding on its own")
    ap.add_argument("--exit-code", dest="exit_code", type=int, default=None,
                    help="the exit code psql returned for this file; the authority on whether it completed")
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
    if args.require_recorded:
        if not args.files_from:
            ap.error("--require-recorded needs --files-from: the gate compares the table against "
                     "the files psql was handed and reads each file's source, because a row that "
                     "recorded nothing is a raise-based test as often as it is an empty file")
        problems = unrecorded_rows(args.require_recorded, args.files_from)
        for p in problems:
            print("UNRECORDED: %s" % p, file=sys.stderr)
        if problems:
            print("::error::%d finding(s): a file recorded nothing, or fewer assertions than it "
                  "declared, or the recorded table does not cover the run. A run that examined "
                  "nothing is not a run that found nothing wrong"
                  % len(problems), file=sys.stderr)
            return 1
        # The count is printed, not just the verdict: "every file recorded assertions" with no
        # number is the same one-bit green this whole change exists to replace.
        rows = sum(1 for line in (read_text(args.require_recorded) or "").splitlines()
                   if len(line.split("\t")) >= 5)
        print("recorded: %d row(s), every file in the run recorded assertions" % rows)
        return 0
    if args.table:
        print(format_table(args.table))
        return 0
    if not args.test_file:
        ap.error("a test file is required unless --summarize or --self-test is used")

    c = classify(args.test_file, args.output, args.exit_code)
    print(format_line(args.test_file, c))
    # Report only. The verdict is printed and the exit code is unchanged: making this a gate
    # is a separate one-line change, taken after one real chain has been read, because a
    # counter that reddens a file for the wrong reason is worse than one that says nothing.
    verdict, declared, recorded = plan_verdict(
        read_text(args.test_file), read_text(args.output) if args.output else "")
    if verdict in ("zero", "short") and c["mode"] != "error":
        print("PLANCHECK %s declared=%s recorded=%s verdict=%s"
              % (args.test_file, declared, recorded, verdict))
    if args.record:
        try:
            with open(args.record, "a", encoding="utf-8") as fh:
                fh.write(record_row(args.test_file, c, declared, verdict) + "\n")
        except OSError as exc:
            # A count that cannot be recorded must not fail the suite it describes.
            print("count record failed: %s" % exc, file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
