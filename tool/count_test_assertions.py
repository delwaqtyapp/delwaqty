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
    count is the number of assert statements in the file - counted in code
    only, with comments and quoted literals removed, and counted wherever the
    keyword appears rather than only at the start of a line - and the line says
    source=file. It is deliberately not dressed up as an observation. What makes
    those asserts hold is the run being green under ON_ERROR_STOP, not this number.

  * A file with neither is mode=none, reported as such rather than as zero, because
    zero would read as "ran and checked nothing".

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
ASSERT = re.compile(r"\bassert\b", re.IGNORECASE)
# A dollar-quote delimiter: $$ or $tag$, where the tag follows unquoted-identifier
# rules and cannot contain a dollar sign. `$1` is a positional parameter, not a
# tag, and a tag cannot start with a digit, so digits are excluded at the front.
DOLLAR_TAG = re.compile(r"\$(?:[^\W\d]\w*)?\$", re.UNICODE)


def _ident_char(ch):
    """True for a character that can continue an identifier or a parameter name."""
    return ch == "$" or ch == "_" or ch.isalnum()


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


def code_only(source):
    """The file with comments and quoted literals replaced by a space.

    A small state machine, not a regex, because three separate ways of counting
    this number wrong are all regex-shaped:

      * a `--` inside a quoted string is not a comment, and cutting the line at
        it loses every assert after the string - and would count an assert
        inside the string;
      * a block comment is a comment, and an `assert` inside one is not a
        statement - counting it inflates the number instead of deflating it;
      * an assert does not have to begin a line. `r:=f(x); assert r->>'ok'='true';`
        is a statement, and anchoring at the start of the line reports it as
        zero.

    Dollar-quoted bodies are deliberately NOT stripped: they are where a plpgsql
    block's asserts live. Do not "complete" this by stripping them - a body that
    is not walked produces a clean zero for every plpgsql test in the tree, and a
    clean zero is the one answer that looks like success.

    Three more ways this scanner can be wrong, found after the first three were
    fixed. Each has a self-test case that fails on the version before it.

      * an escape string constant (`E'it\'s'`) is a literal in which a backslash
        escapes the next character, so the quote after the backslash does not end
        it. Read as a plain string the literal ends early, and the real closing
        quote then opens a new one that swallows whatever follows: every assert
        after that point is missed, and the miss is silent because the file just
        reports a smaller number. Only E-prefixed literals get backslash
        handling. Standard strings use doubled quotes, which is what
        standard_conforming_strings=on means, and no file under supabase/tests
        sets it otherwise.

      * a `U&'...'` literal needs no backslash handling here: its escape
        character may be any single character other than a hexadecimal digit,
        the plus sign, a single or double quote, or whitespace, so a quote inside
        it can only be a doubled quote and the plain-string rule is the right
        rule. A backslash-quote inside one is not a valid Unicode escape and the
        server rejects the file, so no file that can run is mis-read.

      * a dollar-quote DELIMITER is not code, but it arrives with the body
        because the body is kept. `$assert$` used as a tag made one assert count
        3. The fix blanks the delimiter and keeps the body, and that needs the
        shape of `$tag$` recognised rather than regexed around: a lookaround that
        excluded `assert` next to a `$` would also drop a real assert that
        follows a token ending in `$`, and would be right only by accident of the
        punctuation that separates them.

        That leaves a known limit, and it is a limit on purpose: a dollar-quoted
        literal nested inside a body is walked as code like the rest of the body,
        so an `assert` written inside such a literal is counted. The other choice
        cannot be right either. A file that wraps its whole body in
        `$test$ ... $test$` and opens a `DO $$ ... $$` block inside it is
        lexically identical to a nested literal, and blanking the differently
        tagged region as one dropped three real asserts from
        985_pos_credit_sale_test.sql when it was tried - three asserts that had
        been counted before the change. Over-counting one assert inside a literal
        is visible in the number; under-counting a file to zero is the failure
        this tool exists to prevent. So the ambiguous case is counted, and the
        self-test locks that answer with the reason.

    Every one of these was found by running this tool against a file whose count
    was known by hand, which is why the self-test set exists and why it keeps
    growing: the tool has been wrong five times, and each case in it was written
    to fail on the version before it. Do not add a case that passes on both.
    """
    out = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        if ch == "-" and source.startswith("--", i):
            j = source.find("\n", i)
            i = n if j == -1 else j
            out.append(" ")
            continue
        if ch == "/" and source.startswith("/*", i):
            # PostgreSQL block comments nest.
            depth = 1
            i += 2
            while i < n and depth:
                if source.startswith("/*", i):
                    depth += 1
                    i += 2
                elif source.startswith("*/", i):
                    depth -= 1
                    i += 2
                else:
                    i += 1
            out.append(" ")
            continue
        if ch == "$" and (i == 0 or not _ident_char(source[i - 1])):
            m = DOLLAR_TAG.match(source, i)
            if m:
                out.append(" ")
                i = m.end()
                continue
        if ch in ("'", '"'):
            quote = ch
            # E'...' is the only literal in which a backslash escapes the next
            # character. The E has to be a token of its own: in `note'x'` the
            # quote follows an identifier that happens to end in e.
            escapes = (
                quote == "'"
                and i >= 1
                and source[i - 1] in "Ee"
                and (i == 1 or not _ident_char(source[i - 2]))
            )
            i += 1
            while i < n:
                if escapes and source[i] == "\\":
                    i += 2
                    continue
                if source[i] == quote:
                    if source.startswith(quote * 2, i):
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            out.append(" ")
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def assert_count(source):
    """How many assert statements the file holds.

    Counted in code only, so a comment or a quoted literal cannot contribute;
    and counted wherever the keyword appears, so a statement that follows
    another statement on the same line is included.
    """
    return len(ASSERT.findall(code_only(source)))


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

        # an assert that follows another statement on the same line is a
        # statement: 390_checkout_transitions_test.sql:39-41 is this shape, and
        # anchoring at the start of the line reported those files as zero
        inline_src = write(tmp, "i.sql",
                           "do $$\nbegin\n"
                           "  r := f(1); assert r = 1, 'one';\n"
                           "  r := f(2); assert r = 2, 'two';\n"
                           "end $$;\n")
        cases.append((format_line("i.sql", classify(inline_src, empty_out)),
                      "COUNT i.sql mode=assert asserts=2 source=file"))

        # two hyphens inside a string are not a comment: the assert after it
        # still counts, and the word assert inside the string does not
        dash_src = write(tmp, "d.sql",
                         "do $$\nbegin\n"
                         "  perform note('a -- b'); assert true, 'after a dashy string';\n"
                         "  perform note('assert 1 = 1');\n"
                         "end $$;\n")
        cases.append((format_line("d.sql", classify(dash_src, empty_out)),
                      "COUNT d.sql mode=assert asserts=1 source=file"))

        # an assert inside a block comment is not a statement, and a nested
        # block comment does not end early
        # the commented assert starts its own line, which is the shape the old
        # line-anchored count reported as a statement
        block_src = write(tmp, "c.sql",
                          "do $$\nbegin\n"
                          "  /*\n"
                          "  assert false, 'commented out';\n"
                          "  /* nested */ still out\n"
                          "  */\n"
                          "  assert true, 'real';\n"
                          "end $$;\n")
        cases.append((format_line("c.sql", classify(block_src, empty_out)),
                      "COUNT c.sql mode=assert asserts=1 source=file"))

        # an escape string constant is a literal with backslash escapes: the
        # quote after the backslash does not end it. Read as a plain string it
        # ended early, the real closing quote opened a new literal that ran to the
        # next quote, and the assert below was swallowed - the file then reported
        # mode=none, which is the answer that looks like success.
        esc_src = write(tmp, "e.sql",
                        "do $$\nbegin\n"
                        "  perform note(E'it\\'s');\n"
                        "  assert 1 = 1, 'real';\n"
                        "end $$;\n")
        cases.append((format_line("e.sql", classify(esc_src, empty_out)),
                      "COUNT e.sql mode=assert asserts=1 source=file"))

        # a dollar-quote tag is a delimiter, not code: $assert$ as a tag made one
        # assert count 3, because the word in each delimiter was counted
        tag_src = write(tmp, "g.sql",
                        "do $assert$\nbegin\n"
                        "  assert 1 = 1, 'x';\n"
                        "end $assert$;\n")
        cases.append((format_line("g.sql", classify(tag_src, empty_out)),
                      "COUNT g.sql mode=assert asserts=1 source=file"))

        # and a tag that looks like the keyword does not invent an assert in a
        # body that holds none: this file must be none, not asserts=2
        tagonly_src = write(tmp, "gt.sql",
                            "do $assert$\nbegin\n"
                            "  perform 1;\n"
                            "end $assert$;\n")
        cases.append((format_line("gt.sql", classify(tagonly_src, empty_out)),
                      "COUNT gt.sql mode=none assertions=0 note=verdict-is-exit-code"))

        # A KNOWN LIMIT, locked here on purpose, not a bug that was fixed: a
        # dollar-quoted literal nested inside a body is walked as code, so the
        # assert written inside the literal is counted and this file reads 2. It
        # is 1 in truth. Blanking the inner region was tried and cost three real
        # asserts in 985_pos_credit_sale_test.sql, which wraps its whole body in
        # $test$ and opens DO $$ blocks inside it - lexically the same shape. Do
        # not "fix" this case without running the whole tree before and after.
        inner_src = write(tmp, "n.sql",
                          "do $outer$\nbegin\n"
                          "  perform $inner$ assert 1 = 1 $inner$;\n"
                          "  assert 2 = 2, 'real';\n"
                          "end $outer$;\n")
        cases.append((format_line("n.sql", classify(inner_src, empty_out)),
                      "COUNT n.sql mode=assert asserts=2 source=file"))

        # U&'...' ends on a doubled quote like a standard string: its escape
        # character cannot be a quote, so a backslash inside cannot hide one
        u_src = write(tmp, "u.sql",
                      "do $$\nbegin\n"
                      "  perform note(U&'it''s \\0027 fine');\n"
                      "  assert 1 = 1, 'real';\n"
                      "end $$;\n")
        cases.append((format_line("u.sql", classify(u_src, empty_out)),
                      "COUNT u.sql mode=assert asserts=1 source=file"))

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
