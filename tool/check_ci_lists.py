#!/usr/bin/env python3
"""CI list guard: a list that other people fold into must not drift silently.

Two shapes, and they fail for the same reason - a list several people append to
by hand, with nothing checking the result:

  * a bash array inside a workflow (`.github/workflows/*.yml`). Folds append a
    line to these. The admin audit folded master four times in one night and
    appended its pgTAP line to the same array each time; the file ended up
    listing that test four times. Harmless in effect - it would have run four
    times - but nothing in CI would have said a word.
This guard used to compare ENFORCED in tool/check_rollback_coverage.py against
the base branch, and fail when a migration enforced on base was enforced by
nothing here - the 749 failure in its cheapest form: the rollback is there, it
parses, it is no longer checked, and it leaves a cron job pointing at a dropped
function.

That comparison is gone, and not because it was wrong. check_rollback_coverage.py
no longer keeps a list: it sweeps every migration that ships a rollback, so there
is no hand-kept list left to drop a line from and nothing for a base-versus-head
comparison to compare. The property the comparison protected is now guaranteed by
construction rather than by a list, which is the better place for it - a list that
has to be kept in step is exactly what let a green tick cover files it never
opened.

The guard reports:
  * a name assigned as an array more than once in one workflow file, and
  * any entry listed twice in the same array, with both line numbers.

It does not care what the entries are, so it survives the arrays being renamed
or replaced - #720 drops the hand-written files= array for a glob and adds
quarantine= and exclusions= in its place, and this check reads whichever arrays
the file has.
"""

import argparse
import ast
import os
import shlex
import subprocess
import re
import io
import sys
import tempfile
from pathlib import Path

ARRAY_START = re.compile(r"^(\s*)([A-Za-z_][A-Za-z0-9_]*)=\((.*)$")


def strip_shell_comment(text):
    """Drop a trailing # comment that bash would treat as one.

    Inside double quotes a backslash escapes the next character, so `"a\" # b"`
    is one entry containing a quote and a hash, not a string that ends at the
    escaped quote followed by a comment. Reading it the second way truncated the
    rest of the line and hid every entry on it.
    """
    out = []
    quote = None
    i = 0
    while i < len(text):
        ch = text[i]
        if quote == '"' and ch == "\\" and i + 1 < len(text):
            out.append(ch)
            out.append(text[i + 1])
            i += 2
            continue
        if quote:
            if ch == quote:
                quote = None
        elif ch in ("'", '"'):
            quote = ch
        elif ch == "#" and (i == 0 or text[i - 1].isspace()):
            break
        out.append(ch)
        i += 1
    return "".join(out)


def split_words(line):
    """Shell-style word split, so a quoted entry with spaces stays one entry."""
    try:
        return shlex.split(line, comments=False, posix=True)
    except ValueError:
        return line.split()


def split_array_line(body):
    """Split one line of an array body into (words, closed).

    `closed` says whether the array's closing parenthesis is on this line. It is
    found by scanning rather than by looking for a trailing ")", because a
    quoted entry can contain one: "a)" is an entry, not the terminator. Getting
    that wrong either ate the paren and swallowed the rest of the file, or left
    the last entry of the array unread.
    """
    quote = None
    close_at = None
    i = 0
    while i < len(body):
        ch = body[i]
        if quote != "'" and ch == "\\" and i + 1 < len(body):
            # A backslash escapes the next character outside quotes and inside
            # double quotes, so an escaped paren is an entry character and not
            # the terminator. Inside single quotes it is a literal character:
            # 'a\\' is an entry ending in a backslash, and skipping the closing
            # quote there left the string open, so the array's closing paren was
            # read as text and every entry after it went unread.
            i += 2
            continue
        if quote:
            if ch == quote:
                quote = None
        elif ch in ("'", '"'):
            quote = ch
        elif ch == ")":
            close_at = i
        i += 1
    if close_at is None:
        return split_words(body), False
    return split_words(body[:close_at]), True


def parse_arrays(text):
    """Return ({name: [(line, [entry, ...]), ...]}, [unterminated start lines])."""
    found = {}
    unterminated = []
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        m = ARRAY_START.match(lines[i])
        if not m:
            i += 1
            continue
        name = m.group(2)
        line_no = i + 1
        entries = []
        closed = False
        # Entries on the opening line: `files=(a.sql` and `files=(a.sql b.sql)`
        # both put real entries there, and skipping them undercounted the list.
        rest = strip_shell_comment(m.group(3)).strip()
        if rest:
            words, closed = split_array_line(rest)
            entries.extend(words)
        i += 1
        while not closed and i < len(lines):
            body = strip_shell_comment(lines[i]).strip()
            if not body:
                i += 1
                continue
            if body == ")":
                closed = True
            else:
                words, closed = split_array_line(body)
                entries.extend(words)
            i += 1
        if not closed:
            # An array that never closes swallowed the rest of the file, and the
            # checks below then reported the arrays they did read as if that were
            # all of them. A guard that cannot tell "nothing to check" from "the
            # check stopped early" has to say so.
            unterminated.append(line_no)
        found.setdefault(name, []).append((line_no, entries))
    return found, unterminated


def duplicates(entries):
    """Return {entry: [index, ...]} for entries appearing more than once."""
    seen = {}
    for index, entry in enumerate(entries):
        seen.setdefault(entry, []).append(index)
    return {k: v for k, v in seen.items() if len(v) > 1}


def check_workflow(path, out=sys.stdout):
    text = Path(path).read_text(encoding="utf-8")
    arrays, unterminated = parse_arrays(text)
    problems = 0
    for line_no in unterminated:
        print(
            "%s:%d: an array is never closed, so every entry after this line was "
            "read as part of it and nothing below was checked" % (path, line_no),
            file=out,
        )
        problems += 1
    for name in sorted(arrays):
        blocks = arrays[name]
        if len(blocks) > 1:
            where = ", ".join(str(line) for line, _ in blocks)
            print(
                "%s: array %s= is assigned %d times (lines %s)"
                % (path, name, len(blocks), where),
                file=out,
            )
            problems += 1
        for line_no, entries in blocks:
            for entry, indexes in sorted(duplicates(entries).items()):
                print(
                    "%s:%d: array %s= lists %s twice (entries %s)"
                    % (
                        path,
                        line_no,
                        name,
                        entry,
                        ", ".join(str(i + 1) for i in indexes),
                    ),
                    file=out,
                )
                problems += 1
    return problems


# THE REQUIRED CONTEXTS THAT MUST ALWAYS REPORT. `Analyze & Format` and `Test` are required status
# checks, so a job-level condition that can skip them makes the context vanish and branch protection
# waits for ever - which happened on #1527. The jobs therefore carry `if: ${{ always() }}` and their
# Dart steps are conditional instead.
#
# This exists because of what the always() guard replaced: ci.yml used to publish a SECOND check run
# under each of those names - conclusion success, zero steps, title "no Dart changes, nothing ran" -
# so that a path filter could not make the context vanish. When the job itself became always(), that
# publisher was left in place, and it could only do one thing: add a newer green under a name whose
# real job might be red. On #1655 at 5c88d286 it did exactly that. The steps are deleted; this rule
# keeps the reason they were safe to delete, so a future path filter on those jobs fails here
# instead of quietly taking a required context out of every non-Dart pull request.
REQUIRED_ALWAYS_JOBS = ("Analyze & Format", "Test")


def check_required_context_jobs(path, out=sys.stdout):
    path = Path(path)
    if not path.exists():
        return 0
    lines = path.read_text(encoding="utf-8").splitlines()
    starts = [i for i, line in enumerate(lines) if line[:2] == "  " and line.strip().endswith(":") and line[2] != " "]
    problems = 0
    for index, start in enumerate(starts):
        end = starts[index + 1] if index + 1 < len(starts) else len(lines)
        block = lines[start:end]
        name = None
        for line in block:
            stripped = line.strip()
            if stripped.startswith("name: "):
                name = stripped[len("name: "):].strip()
                break
        if name not in REQUIRED_ALWAYS_JOBS:
            continue
        guard = [line.strip() for line in block if line.startswith("    if:")]
        if not guard or "always()" not in guard[0]:
            print(
                "%s:%d: the job publishing the required context %r does not carry "
                "`if: ${{ always() }}` (its condition is %s), so a job-level skip can "
                "take a required check off every head it filters. The Dart steps are "
                "the ones that should be conditional, not the job."
                % (str(path), start + 1, name, guard[0] if guard else "absent"),
                file=out,
            )
            problems += 1
    return problems


UNGATED_STEP = "Assert counts never fall below the baseline"
# A condition is narrowed by naming a dependency, an output, the event, or the event
# payload. Kept as a list so the failure message can say which one it saw.
NARROWING_TOKENS = ("needs.", "outputs.", "event_name", "github.event")


def _normalise_condition(raw):
    """The `if:` value with its `${{ }}` wrapper and every space removed."""
    text = raw.strip()
    if text.startswith("if:"):
        text = text[3:].strip()
    if text.startswith("${{") and text.endswith("}}"):
        text = text[3:-2]
    return re.sub(r"\s+", "", text)


def check_ungated_tree_checks(path, out=sys.stdout):
    """A check that reads files and needs no database must not be gated on the DB detector.

    The assert-count gate was first written with `if: needs.changes.outputs.db != 'false'`,
    which meant a diff touching only tool/ never ran it - and the file that gate protects is
    a tool script. A condition like that is invisible in review, so it is checked here.

    Four ways this gate comes back, all checked:
      * the condition is exactly `always()`. A first version of this check passed anything
        containing the substring, and `always() && needs.changes.outputs.db != 'false'`
        contains it - nobody re-adds a gate without keeping the always() that was there to
        fix it, so the conjunction, not the bare condition, is the shape that returns.
      * `continue-on-error: true` beside an untouched `always()` leaves the gate on the page
        and off the build: the step runs, fails, and the job is still green.
      * the owning job's own `if:` is held to the same exact test. A step-level `always()`
        does not survive its job being skipped, so gating the job disables the step just as
        completely - and reading only the step's block would call that green.
      * the step is present at all. A workflow without it reports counts and enforces none.
      * the step depends on something that is itself gated. This one is the reason the check
        exists twice over: the guard used to read the step's `if:` and the job's `if:`, and a
        step that reads files depends on a third - the checkout's. A gated checkout leaves
        an unconditional step running in an empty workspace, where it fails on a missing
        file. That is the same nothing-ran shape one level down, and it shipped: a step
        added under `always()` beside a `db != 'false'` checkout was red on every docs-only
        pull request until a docs-only pull request found it. The general form is what to
        keep: for every step, ask what it needs, and whether that thing is conditional too.
    """
    path = Path(path)
    if not path.exists():
        return 0
    text = path.read_text(encoding="utf-8")
    problems = 0
    index = text.find("- name: " + UNGATED_STEP)
    if index < 0:
        print(
            "%s: the step %r is not in this workflow. It is the gate that stops an "
            "assert-mode test file losing its assertions silently; a workflow without it "
            "reports counts and enforces none." % (str(path), UNGATED_STEP),
            file=out,
        )
        return 1
    # The step's own lines run to the next step at the same indentation.
    block = text[index:]
    nxt = block.find("\n      - name: ", 1)
    if nxt > 0:
        block = block[:nxt]
    guards = [line.strip() for line in block.splitlines() if line.strip().startswith("if:")]
    if guards:
        problems += _narrowed_condition(
            path, "the step %r" % UNGATED_STEP, guards[0],
            "It reads files and needs no database, so a diff that touches only tool/ "
            "would skip the one check that protects the tool.", out,
        )
    # unconditional is the strongest form; with no if: there is nothing to narrow

    # the step runs and fails, and the job is still green
    for line in block.splitlines():
        if line.strip().startswith("continue-on-error:"):
            value = _normalise_condition(line.strip()[len("continue-on-error:"):])
            if value not in ("false", ""):
                print(
                    "%s: the step %r carries %r. The check runs, fails, and the job is "
                    "still green - the gate is on the page and off the build."
                    % (str(path), UNGATED_STEP, line.strip()),
                    file=out,
                )
                problems += 1
            break

    # the third condition: the tree this step reads comes from the checkout, and a gated
    # checkout leaves an unconditional step with nothing to read.
    checkout_if = _owning_checkout_if(text, index)
    if checkout_if is not None:
        problems += _narrowed_condition(
            path, "the checkout the step %r depends on" % UNGATED_STEP, checkout_if,
            "The step reads files. When the checkout that supplies them is gated, the step "
            "runs in an empty workspace and fails on a missing file - the same nothing-ran "
            "shape this step exists to stop, one level down.", out,
        )

    # a step-level always() does not survive a skipped job
    job_if = _owning_job_if(text, index)
    if job_if is not None:
        problems += _narrowed_condition(
            path, "the job that owns the step %r" % UNGATED_STEP, job_if,
            "A step-level always() does not survive its job being skipped, so a gated job "
            "disables this step as completely as a gated step would.", out,
        )
    return problems


NOOP_STEP = "Nothing to test, and this step proves it"
NOOP_CONDITION = "${{ needs.changes.outputs.db == 'false' }}"


def check_noop_proof_step(path, out=sys.stdout):
    """The pgTAP no-SQL branch must prove its claim, and the proof must still be there.

    The context is required, so the job always runs and always reports. On a diff with no SQL
    the database steps are skipped and the job concludes success - and to anything reading a
    status and a conclusion that is identical to "the suite ran and passed". The step this
    guard protects re-derives the no-SQL answer from the diff with the same detector the
    changes job used, and fails when the two disagree or when the diff is empty.

    Three ways this becomes a green with nothing behind it, all checked:
      * the step is absent. The job still reports success; nothing proves anything. This is the
        original defect, and deleting the step is the quietest way back to it.
      * the step is present but its run block does not carry the prover's status to the
        step's own exit status. The word is not the proof and neither is a command whose
        result is thrown away. The block must run the prover, capture `$?` into a named
        variable on the very next command, and end with `exit "$that_variable"`, with nothing
        in between that reassigns it and nothing that backgrounds the prover. Stated that way
        a swallow of any spelling - `|| true`, `; true`, a trailing `&`, a wrapper that
        discards the status - either loses the capture or fails to exit with it, and both are
        visible to a reader that never models control flow.
      * the step runs on a condition other than the no-SQL branch. Broadened, it would fail on
        every SQL pull request and get switched off; narrowed, it would never run.

    Measured limits, so a reader knows which red they have. Against this function, on a step
    whose run block has the shape above:
      * a prover on its own line inside a branch that never runs is accepted when the capture is
        inside that branch too: `if false; then` on one line, the prover and `rc=$?` on the next
        two, `fi` after, then `exit "$rc"`. Control flow is not modelled, so the condition is
        never read. Put the capture after the `fi` instead and it is refused for the capture
        reason, because the command after the prover is then `fi` and not the capture.
      * a prover that shares a line with a shell keyword or a wrapper is refused, and the message
        names the token it stopped on rather than a bare `if`: `if [ -n "$X" ]; then python3
        tool/check_db_changes.py --prove-no-sql; fi` is refused as an argument to `then`,
        `( python3 ... )` as an argument to `(`, `command python3 ...` as an argument to
        `command`. Reading that red, look for the word the message quotes.
      * a prover inside a subshell written across lines is refused as well, for a different
        reason: the capture has to be the very next command, and the subshell's closing paren
        is not it.
      Those refusals are the wrong answer to a legitimate invocation, and that is the intended
      trade rather than a defect in the step. The block is read one command at a time and a
      wrapper is not modelled, so the guard refuses a shape it cannot follow instead of passing
      one it cannot see through. Two of the three - the one-line `if ...; then ...; fi` and the
      one-line `( ... )` - are shapes nobody writes in a workflow step. On hitting one of these
      reds: read the token the message quotes, put the prover on its own line, and keep the
      capture directly under it.

    What this does not check: the prover's own logic, which is check_db_changes.py's cases,
    and the rest of the job - the block is read on its own, so a state an earlier step leaves
    behind is outside it.
    """
    path = Path(path)
    if not path.exists():
        return 0
    text = path.read_text(encoding="utf-8")
    index = text.find("- name: " + NOOP_STEP)
    if index < 0:
        print(
            "%s: the step %r is not in this workflow. On a diff that touches no SQL the pgTAP "
            "context then reports success with every database step skipped, and nothing has "
            "checked that there was nothing to check." % (str(path), NOOP_STEP),
            file=out,
        )
        return 1
    block = text[index:]
    nxt = block.find("\n      - name: ", 1)
    if nxt > 0:
        block = block[:nxt]
    problems = 0
    guards = [line.strip() for line in block.splitlines() if line.strip().startswith("if:")]
    condition = _normalise_condition(guards[0]) if guards else ""
    if condition != _normalise_condition("if: " + NOOP_CONDITION):
        print(
            "%s: the step %r runs on %r, not on %r. The proof belongs to the no-SQL branch: "
            "broadened it fails on every SQL pull request, narrowed it never runs."
            % (str(path), NOOP_STEP, guards[0] if guards else "no if: at all", NOOP_CONDITION),
            file=out,
        )
        problems += 1
    for problem in _prover_problems(block):
        print("%s: the step %r %s." % (str(path), NOOP_STEP, problem), file=out)
        problems += 1
    return problems


PROVER = "check_db_changes.py"
INTERPRETERS = ("python", "python3", "uv")


def _strip_comment(line):
    """One shell line with any trailing comment removed, respecting quotes."""
    kept = []
    quote = None
    previous = ""
    for char in line:
        if quote:
            kept.append(char)
            if char == quote and previous != "\\":
                quote = None
        elif char in "\"'":
            quote = char
            kept.append(char)
        elif char == "#" and previous in ("", " ", "\t"):
            break
        else:
            kept.append(char)
        previous = char
    return "".join(kept)


def _run_script(block):
    """The body lines of a step's run: block scalar, or None when the step has no run:."""
    lines = block.splitlines()
    for index, line in enumerate(lines):
        stripped = line.strip()
        if stripped in ("run: |", "run: |-", "run: >", "run: >-"):
            indent = len(line) - len(line.lstrip())
            body = []
            for follow in lines[index + 1:]:
                if follow.strip() and (len(follow) - len(follow.lstrip())) <= indent:
                    break
                body.append(follow)
            return body
        if stripped.startswith("run:"):
            inline = stripped[len("run:"):].strip()
            if inline:
                return [inline]
    return None


def _simple_commands(script_lines):
    """A run block as (argv, separator that introduced it) pairs, comments dropped."""
    joined = []
    buffer = ""
    for raw in script_lines:
        line = _strip_comment(raw).rstrip()
        if line.endswith("\\"):
            buffer += line[:-1] + " "
            continue
        joined.append(buffer + line)
        buffer = ""
    if buffer:
        joined.append(buffer)
    parts = []
    separator = None
    argv = []
    for raw in joined:
        line = raw
        if not line.strip():
            continue
        try:
            lexer = shlex.shlex(line, posix=True, punctuation_chars=";&|")
            lexer.whitespace_split = True
            lexer.commenters = ""
            tokens = list(lexer)
        except ValueError:
            tokens = line.split()
        for token in tokens:
            if token and set(token) <= set(";&|"):
                if argv:
                    parts.append((argv, separator))
                    argv = []
                separator = token
                continue
            argv.append(token)
        if argv:
            parts.append((argv, separator))
            argv = []
            separator = None
    return parts


def _errexit_at(parts, index):
    """Whether errexit is in force by the time the command at index runs."""
    errexit = False
    for position in range(index):
        words = parts[position][0]
        if not words or words[0] != "set":
            continue
        flags = words[1:]
        if "+e" in flags or ("+o" in flags and "errexit" in flags):
            errexit = False
        elif any(word.startswith("-") and not word.startswith("--") and "e" in word[1:] for word in flags):
            errexit = True
        elif "o" in flags and "errexit" in flags:
            errexit = True
    return errexit


def _prover_problems(block):
    """Everything wrong with the way this step's run block carries the prover's status."""
    script = _run_script(block)
    if script is None:
        return ["has no run: block, so it runs nothing at all"]
    parts = _simple_commands(script)
    problems = []
    index = None
    for position, (argv, _separator) in enumerate(parts):
        for at, token in enumerate(argv):
            if token.endswith(PROVER) and "--prove-no-sql" in argv[at + 1:]:
                index = position
                break
        if index is not None:
            break
    if index is None:
        problems.append(
            "does not invoke %s --prove-no-sql as a command: the words are there as text - a "
            "comment, an echo, another program's argument - and nothing runs them" % PROVER
        )
        return problems
    argv = parts[index][0]
    interpreter = argv[0].rsplit("/", 1)[-1]
    if interpreter not in INTERPRETERS:
        problems.append(
            "names %s --prove-no-sql as an argument to %r rather than running it as a command"
            % (PROVER, argv[0])
        )
    if index + 1 < len(parts) and parts[index + 1][1] == "&":
        problems.append(
            "backgrounds the prover with '&', so the status the next command captures belongs "
            "to the fork and not to the proof"
        )
    if _errexit_at(parts, index):
        problems.append(
            "runs the prover under errexit, so a refusal exits the shell before its status can "
            "be captured - 'set +e' has to come before it"
        )
    if index + 1 >= len(parts):
        problems.append("has no command after the prover, so its status is never captured")
        return problems
    capture = parts[index + 1][0]
    name = None
    if len(capture) == 1:
        matched = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)=\$\?$", capture[0])
        if matched:
            name = matched.group(1)
    if name is None:
        problems.append(
            "does not capture the prover's status on the very next command (expected "
            "'name=$?'), so whatever the prover returned is discarded"
        )
        return problems
    for position in range(index + 2, len(parts) - 1):
        for token in parts[position][0]:
            if token.startswith(name + "="):
                problems.append(
                    "reassigns %s between the capture and the exit, so the step exits with a "
                    "status the prover did not produce" % name
                )
                break
    last = parts[-1][0]
    if last not in (["exit", "$" + name], ["exit", "${" + name + "}"]):
        problems.append(
            "does not end by exiting with the captured status (expected 'exit \"$%s\"' as the "
            "last command, found %r)" % (name, " ".join(last))
        )
    return problems


def _narrowed_condition(path, what, raw, why, out):
    """1 when the condition is not exactly always(), 0 when it is."""
    condition = _normalise_condition(raw)
    if condition == "always()":
        return 0
    narrowing = [token for token in NARROWING_TOKENS if token in condition]
    print(
        "%s: %s is gated on %r. %s The condition must be exactly always(); %s"
        % (
            str(path),
            what,
            raw,
            why,
            "this one narrows it with %s" % ", ".join(narrowing)
            if narrowing
            else "this one is not always() at all",
        ),
        file=out,
    )
    return 1


def _owning_job_block(text, step_index):
    """(start, end) of the job containing step_index, or None."""
    section = re.search(r"^jobs:\s*$", text, re.M)
    if not section:
        return None
    body_start = section.end()
    after = re.search(r"^\S", text[body_start:], re.M)
    body_end = body_start + after.start() if after else len(text)
    if not (body_start <= step_index < body_end):
        return None
    jobs = list(re.finditer(r"^  ([A-Za-z0-9_.-]+):\s*$", text[body_start:body_end], re.M))
    start = None
    for m in jobs:
        if body_start + m.start() < step_index:
            start = body_start + m.start()
        else:
            break
    if start is None:
        return None
    end = body_end
    for m in jobs:
        if body_start + m.start() > start:
            end = body_start + m.start()
            break
    return (start, end)


def _owning_checkout_if(text, step_index):
    """The `if:` of the checkout step in the job containing step_index, or None.

    None means there is no checkout in that job or it is unconditional: either way this step
    cannot be left treeless by it.
    """
    block = _owning_job_block(text, step_index)
    if block is None:
        return None
    start, end = block
    job_text = text[start:end]
    m = re.search(r"^      - uses: actions/checkout", job_text, re.M)
    if not m:
        return None
    after = job_text[m.end():]
    nxt = re.search(r"^      - ", after, re.M)
    checkout_step = after[:nxt.start()] if nxt else after
    for line in checkout_step.splitlines():
        if re.match(r"^        if:", line):
            return line.strip()
    return None


def _owning_job_if(text, step_index):
    """The `if:` of the job that contains step_index, or None when that job has none."""
    section = re.search(r"^jobs:\s*$", text, re.M)
    if not section:
        return None
    body_start = section.end()
    after = re.search(r"^\S", text[body_start:], re.M)
    body_end = body_start + after.start() if after else len(text)
    if not (body_start <= step_index < body_end):
        return None
    jobs = list(re.finditer(r"^  ([A-Za-z0-9_.-]+):\s*$", text[body_start:body_end], re.M))
    start = None
    for m in jobs:
        if body_start + m.start() < step_index:
            start = body_start + m.start()
        else:
            break
    if start is None:
        return None
    end = body_end
    for m in jobs:
        if body_start + m.start() > start:
            end = body_start + m.start()
            break
    for line in text[start:end].splitlines():
        if re.match(r"^    if:", line):
            return line.strip()
    return None


def run(workflow_dir=".github/workflows", out=sys.stdout):
    problems = 0
    files = sorted(Path(workflow_dir).glob("*.yml")) + sorted(
        Path(workflow_dir).glob("*.yaml")
    )
    if not files:
        print(
            "ci list guard: no workflow file was found under %s, so nothing was "
            "checked. An empty input is not a pass." % workflow_dir,
            file=out,
        )
        return 1
    for path in files:
        problems += check_workflow(path, out=out)
        if path.name == "ci.yml":
            problems += check_required_context_jobs(path, out=out)
            problems += check_ungated_tree_checks(path, out=out)
            problems += check_noop_proof_step(path, out=out)
    if problems:
        print(
            "\nA list several people fold into by hand drifts: the same line gets "
            "appended twice, or the line next to it gets dropped. Fix the list, "
            "not the check.",
            file=out,
        )
        return 1
    print(
        "ci list guard: ok, %d workflow file(s), no array assigned twice and no "
        "duplicate entries" % len(files),
        file=out,
    )
    return 0


def self_test():
    cases = [
        ("clean array", ["x=(", "  a", "  b", ")"], 0),
        ("one duplicate", ["x=(", "  a", "  b", "  a", ")"], 1),
        ("assigned twice", ["x=(", "  a", ")", "x=(", "  b", ")"], 1),
        ("empty arrays are fine", ["x=()", "y=()"], 0),
        ("comment lines are ignored", ["x=(", "  # a", "  a", ")"], 0),
        ("trailing comment ignored", ["x=(", "  a  # a", ")"], 0),
        ("quoted hash is an entry", ["x=(", '  "a#b"', ")"], 0),
        ("three duplicates are three", ["x=(", "  a", "  a", "  a", ")"], 1),
        # A list several people fold into by hand does not always put one entry
        # per line: the opening line can carry entries, the closing paren can
        # sit on the last entry, and an escaped quote must not turn the rest of
        # the line into a comment. Each of these used to hide a duplicate.
        ("entry on the opening line of a multiline array", ["x=(a", "  a", ")"], 1),
        ("duplicate on the closing line", ["x=(", "  a", "  a)"], 1),
        ("escaped quote keeps the rest of the line",
         ["x=(", '  "a\\" # b" dup dup', ")"], 1),
        ("an escaped paren does not end the array", ["x=(", "  \\) dup dup", ")"], 1),
        # Inside single quotes a backslash is a literal character. Skipping the
        # character after it swallowed the closing quote, so the paren was read
        # as text and the entries after it - including this duplicate - went
        # unread.
        ("a backslash in single quotes does not escape the closing quote",
         ["x=(", "  'a\\' b b)"], 1),
        # An array that never closes eats the rest of the file. Reporting the
        # arrays it did read as if that were all of them is the shape this guard
        # exists to end.
        ("an array that never closes is a problem", ["x=(", "  a"], 1),
    ]
    failures = 0
    for label, lines, expected in cases:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "ci.yml"
            path.write_text("\n".join(lines) + "\n", encoding="utf-8")
            got = check_workflow(path, out=open("/dev/null", "w"))
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)"
              % ("ok" if got == expected else "FAIL", label, expected, got))
    total = len(cases)
    if failures:
        print("self-test: %d of %d cases wrong" % (failures, total))
        return 1
    # The required-context guard, in both directions: a job named for a required context must carry
    # always(), and one that carries a condition instead must be reported. Without the second case
    # this would be a rule that cannot fail on the tree it was written for.
    with tempfile.TemporaryDirectory() as td:
        good = Path(td) / "ci.yml"
        good.write_text(
            "jobs:\n"
            "  analyze:\n"
            "    name: Analyze & Format\n"
            "    if: ${{ always() }}\n"
            "    steps:\n"
            "      - run: true\n",
            encoding="utf-8",
        )
        if check_required_context_jobs(good, out=io.StringIO()) == 0:
            total += 1
            print("self-test ok: a required-context job with always() passes")
        else:
            print("self-test FAIL: a required-context job with always() was reported")
            return 1
        for condition in (None, "if: github.event_name == 'pull_request'"):
            bad = Path(td) / "ci.yml"
            body = "jobs:\n  analyze:\n    name: Analyze & Format\n"
            if condition:
                body += "    " + condition + "\n"
            body += "    steps:\n      - run: true\n"
            bad.write_text(body, encoding="utf-8")
            if check_required_context_jobs(bad, out=io.StringIO()) == 1:
                total += 1
                print("self-test ok: a required-context job without always() is reported (%s)"
                      % (condition or "no if at all"))
            else:
                print("self-test FAIL: a required-context job without always() passed (%s)"
                      % (condition or "no if at all"))
                return 1
    # ---- the ungated tree check: gated on the DB detector is a hole, always() is not
    def _wf(body):
        fd, name = tempfile.mkstemp(suffix=".yml")
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(body)
        return name

    def _silent(fn, *a):
        buf = io.StringIO()
        rc = fn(*a, out=buf)
        return rc

    # The checkout's condition is the third one this guard reads, and the case that makes it
    # matter: an unconditional step, an unconditional job, and a gated checkout.
    gated_checkout = _wf(
        "jobs:\n  pgtap-rls:\n    steps:\n"
        "      - uses: actions/checkout@v4\n"
        "        if: ${{ needs.changes.outputs.db != 'false' }}\n"
        "      - name: " + UNGATED_STEP + "\n        if: ${{ always() }}\n        run: true\n")
    if check_ungated_tree_checks(gated_checkout, out=io.StringIO()) == 1:
        total += 1
        print("self-test ok: a gated checkout under an unconditional step is reported")
    else:
        print("self-test FAIL: a gated checkout under an unconditional step passed")
        return 1
    open_checkout = _wf(
        "jobs:\n  pgtap-rls:\n    steps:\n"
        "      - uses: actions/checkout@v4\n"
        "      - name: " + UNGATED_STEP + "\n        if: ${{ always() }}\n        run: true\n")
    if check_ungated_tree_checks(open_checkout, out=io.StringIO()) == 0:
        total += 1
        print("self-test ok: an unconditional checkout passes")
    else:
        print("self-test FAIL: an unconditional checkout was reported")
        return 1

    # ---- the no-SQL proof step: absent, gutted, or gated elsewhere are all the same green
    absent = _wf("jobs:\n  pgtap-rls:\n    steps:\n      - run: true\n")
    if check_noop_proof_step(absent, out=io.StringIO()) == 1:
        total += 1
        print("self-test ok: an absent no-op proof step is reported")
    else:
        print("self-test FAIL: an absent no-op proof step passed")
        return 1
    NL = chr(10)
    shape = (
        "        run: |" + NL +
        "          set -euo pipefail" + NL +
        "          set +e" + NL +
        "          python3 tool/check_db_changes.py --prove-no-sql" + NL +
        "          rc=$?" + NL +
        "          set -e" + NL +
        "          exit \"$rc\"" + NL)

    def noop_case(body, want, label):
        step = _wf("jobs:" + NL + "  pgtap-rls:" + NL + "    steps:" + NL +
                   "      - name: " + NOOP_STEP + NL + "        if: " + NOOP_CONDITION + NL + body)
        return check_noop_proof_step(step, out=io.StringIO()), want, label

    prover_line = "          python3 tool/check_db_changes.py --prove-no-sql" + NL
    cases = [
        (shape, 0, "the shipped shape - prover, capture, exit with the capture - passes"),
        (shape.replace(prover_line, "          true  # python3 tool/check_db_changes.py --prove-no-sql" + NL), 1,
         "a prover replaced by true, with the flag left in a trailing comment, is reported"),
        (shape.replace(prover_line, "          echo \"python3 tool/check_db_changes.py --prove-no-sql\"" + NL), 1,
         "a prover that is only echoed is reported"),
        (shape.replace(prover_line, prover_line.replace("--prove-no-sql", "--prove-no-sql &")), 1,
         "a backgrounded prover is reported"),
        (shape.replace("          rc=$?" + NL, ""), 1, "a prover whose status is never captured is reported"),
        (shape.replace("          exit \"$rc\"" + NL, ""), 1,
         "a shape that never exits with the capture is reported"),
        (shape.replace("          exit \"$rc\"" + NL, "          exit 0" + NL), 1,
         "an exit that ignores the capture is reported"),
        (shape.replace("          set -e" + NL, "          rc=0" + NL + "          set -e" + NL), 1,
         "a reassignment of the capture before the exit is reported"),
        (shape.replace("          set +e" + NL, ""), 1, "a prover left under errexit is reported"),
        (shape.replace(prover_line, "          ( python3 tool/check_db_changes.py --prove-no-sql )" + NL), 1,
         "a prover sharing a line with a subshell wrapper is reported"),
    ]
    for body, want, label in cases:
        got, want, label = noop_case(body, want, label)
        if got == want:
            total += 1
            print("self-test ok: " + label)
        else:
            print("self-test FAIL: " + label + " (got %d, wanted %d)" % (got, want))
            return 1

    # The accepted limit, asserted so that changing it is a decision rather than a drift:
    # a prover inside a branch that never runs passes, because control flow is not modelled.
    dead_branch = (
        "        run: |" + NL +
        "          set +e" + NL +
        "          if false; then" + NL +
        "            python3 tool/check_db_changes.py --prove-no-sql" + NL +
        "            rc=$?" + NL +
        "          fi" + NL +
        "          exit \"$rc\"" + NL)
    got, want, label = noop_case(dead_branch, 0,
                                 "a prover inside a branch that never runs is accepted (a known limit)")
    if got == want:
        total += 1
        print("self-test ok: " + label)
    else:
        print("self-test FAIL: " + label + " (got %d, wanted %d)" % (got, want))
        return 1

    good = _wf("      - name: " + UNGATED_STEP + "\n        if: ${{ always() }}\n        run: true\n")
    bad = _wf("      - name: " + UNGATED_STEP + "\n        if: ${{ needs.changes.outputs.db != 'false' }}\n        run: true\n")
    none = _wf("      - name: something else\n        run: true\n")
    bare = _wf("      - name: " + UNGATED_STEP + "\n        if: always()\n        run: true\n")
    conjunction = _wf(
        "      - name: " + UNGATED_STEP
        + "\n        if: ${{ always() && needs.changes.outputs.db != 'false' }}\n        run: true\n"
    )
    event = _wf(
        "      - name: " + UNGATED_STEP
        + "\n        if: ${{ always() && github.event_name == 'push' }}\n        run: true\n"
    )
    soft = _wf(
        "      - name: " + UNGATED_STEP
        + "\n        if: ${{ always() }}\n        continue-on-error: true\n        run: true\n"
    )
    job_gated = _wf(
        "jobs:\n  pgtap:\n    if: ${{ needs.changes.outputs.db != 'false' }}\n"
        "    steps:\n      - name: " + UNGATED_STEP
        + "\n        if: ${{ always() }}\n        run: true\n"
    )
    job_always = _wf(
        "jobs:\n  pgtap:\n    if: ${{ always() }}\n"
        "    steps:\n      - name: " + UNGATED_STEP
        + "\n        if: ${{ always() }}\n        run: true\n"
    )
    checks = [
        ("always() passes", _silent(check_ungated_tree_checks, good), 0),
        ("always() without the wrapper passes", _silent(check_ungated_tree_checks, bare), 0),
        ("db-gated fails", _silent(check_ungated_tree_checks, bad), 1),
        ("missing step fails", _silent(check_ungated_tree_checks, none), 1),
        # the substring check this replaced passed both of these
        ("always() && the db detector fails", _silent(check_ungated_tree_checks, conjunction), 1),
        ("always() && an event filter fails", _silent(check_ungated_tree_checks, event), 1),
        # the gate on the page and off the build
        ("continue-on-error: true fails", _silent(check_ungated_tree_checks, soft), 1),
        # a step-level always() does not survive a skipped job
        ("a db-gated owning job fails", _silent(check_ungated_tree_checks, job_gated), 1),
        ("an always() owning job passes", _silent(check_ungated_tree_checks, job_always), 0),
    ]
    for label, got, want in checks:
        if got != want:
            print("self-test FAIL: %s (got %d, want %d)" % (label, got, want))
            failures += 1
        else:
            print("self-test ok: %s" % label)
        total += 1
    for f in (good, bad, none, bare, conjunction, event, soft, job_gated, job_always):
        os.unlink(f)

    print("self-test: %d cases ok" % total)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workflow-dir", default=".github/workflows")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    return run(args.workflow_dir)


if __name__ == "__main__":
    sys.exit(main())
