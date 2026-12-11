#!/usr/bin/env python3
"""Refuse an `echo` or `printf` in a tool/ shell file that contains a backtick.

Why this exists: `tool/merge_gate.sh` wrote its step-summary header as

    echo "## merge gate: #$n at `$head`"

The backticks were meant as markdown code formatting. Bash reads them as command
substitution, so the gate ran the head sha as a command. Two things followed, and
neither one stopped the gate:

  * the header, which is the one line in that summary that is supposed to name
    the head a verdict was about, printed "#1691 at " with nothing after it, so
    the record of which head was judged was empty in the place a human reads it;
  * a gate that was otherwise passing or refusing correctly wrote
    "line 1264: <sha>: command not found" into its own log, so the only thing
    that revealed the defect was a phantom failure.

The gate went on producing summaries that named no head for as long as nobody
read the log closely. A control whose name is broader than what it does, and a
record that looks complete, is the shape this repository keeps finding; this is
that shape in the thing that writes the record.

What this proves: every line of every `tool/*.sh` that mentions `echo` or
`printf` before an unescaped backtick, with the backtick outside single quotes,
is reported with its file and line, and the run fails. Single quotes are what
makes a backtick literal, so `echo '```'` on the same line as the defect above is
not a hit - the check has to tell those two apart to be worth having.

What this does not prove, and does not claim:

  * It reads one line at a time. An `echo "` whose string continues onto the next
    line, with the backtick on that later line, is not caught.
  * It reads `tool/*.sh` only. The step summaries written from `run:` blocks in
    `.github/workflows/*.yml` (ci.yml, merge-gate.yml, backup-absence-alarm.yml,
    publish-development.yml) are the same class of defect in YAML, and are left
    to their own item rather than half-covered here.
  * It skips the body of a heredoc with a QUOTED delimiter (`<<'EOF'`, `<<"EOF"`), where nothing is
    expanded and a backtick is literal text. It reads the body of a heredoc with an unquoted
    delimiter, where a backtick is expanded and is the same defect as on any other line. Saying it
    did not read heredoc bodies while reading them was worse than either rule: it flagged correct
    code and its own documentation said that code was out of scope.
  * It does not know whether a reported line was meant as markdown or as a real
    command substitution. Both are refused: a real one is written `$(...)`,
    which this check does not look at.

Usage:
    python3 tool/check_echo_backticks.py [--root DIR] [--self-test]

Exit codes:
    0  no echo/printf in a tool/ shell file carries an unescaped backtick
    1  at least one does, each reported with file and line
    2  there was nothing to read: an empty input is not a pass
"""
import argparse
import glob
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

WORD = re.compile(r'[A-Za-z_][\w./-]*')


def strip_comment(line):
    """Drop a trailing # comment that bash would treat as one.

    A # inside a quoted string is not a comment. The quote state is read here so
    that a commented-out line is not reported: a note to a reader is not a line
    the shell runs.
    """
    out = []
    quote = None
    i = 0
    while i < len(line):
        ch = line[i]
        if quote == '"' and ch == '\\' and i + 1 < len(line):
            out.append(ch)
            out.append(line[i + 1])
            i += 2
            continue
        if quote:
            if ch == quote:
                quote = None
        elif ch in ('"', "'"):
            quote = ch
        elif ch == '#' and (i == 0 or line[i - 1].isspace() or line[i - 1] in ';&|()<>'):
            # A # starts a comment where a WORD begins, and bash starts a word at the start of a
            # line, after a blank, and after an operator. Reading only the blank case meant a
            # comment after `;` was read as code: `echo a; # echo "at `$head`"` is prose, and the
            # scanner reported the prose. A hash inside a word (foo#bar) and a hash inside quotes
            # are not comments and are still read as code - the quote state is handled above.
            break
        out.append(ch)
        i += 1
    return ''.join(out)


def backticks_outside_single_quotes(code):
    """Positions of backticks bash would expand, and whether they are escaped."""
    positions = []
    quote = None
    i = 0
    while i < len(code):
        ch = code[i]
        if quote == '"' and ch == '\\':
            i += 2
            continue
        if quote:
            if ch == quote:
                quote = None
            elif ch == '`' and quote == '"':
                # Inside single quotes a backtick is literal, so it is not a
                # hit. Inside double quotes it is command substitution. Getting
                # this wrong flagged `tr -d '`*'` at merge_gate.sh:121, which is
                # a legitimate line, and `echo '```'` in the self-test.
                positions.append(i)
        elif ch in ('"', "'"):
            quote = ch
        elif ch == '\\' and i + 1 < len(code):
            # An escaped character outside quotes: a backslash-backtick is a literal backtick, not
            # a command substitution. Counting it is a false positive, and a guard with false
            # positives gets switched off.
            i += 2
            continue
        elif ch == '`':
            positions.append(i)
        i += 1
    return positions


HEREDOC_OPEN = re.compile(r"<<(-?)[ \t]*((?:[^\s'\"\\]|'[^']*'|\"[^\"]*\")+)")


def heredoc_openers(code):
    """Every heredoc this line opens, in declaration order.

    A heredoc word is made of quoted and unquoted parts and its delimiter is the word after quote
    removal, so <<'EOF', <<"EOF" and <<E"OF" all open a heredoc ending in EOF. Reading only the
    first quoted form would miss the others and then treat their bodies as code. Quoted means
    literal - nothing in that body is expanded - and `<<-` strips leading TABS from the terminator
    line, not spaces, so both facts are carried per heredoc rather than as one global guess.
    """
    out = []
    for m in HEREDOC_OPEN.finditer(code):
        word = m.group(2)
        delimiter = re.sub(r'\\(.)', r'\1', word.replace("'", '').replace('"', ''))
        if not delimiter:
            continue
        quoted = any(ch in word for ch in ('\'', '"', '\\'))
        out.append((delimiter, quoted, m.group(1) == '-'))
    return out


def scan_file(path):
    """Return [(lineno, line)] for each echo/printf line carrying a backtick.

    Heredocs are tracked across lines and in declaration order, because a line can open more than
    one and their bodies arrive in that order. A quoted delimiter means the body is literal: nothing
    in it is expanded, so a backtick there is text and reporting it is a false positive on correct
    code. An unquoted delimiter is the opposite - the body is expanded, a backtick there really is
    command substitution, and it is read. The opener is looked for in the line AFTER its comment is
    stripped: opener text inside a comment is prose, and treating it as an opener silently skips the
    executable lines that follow it, which is a scanner reporting clean on code it never read.
    """
    hits = []
    pending = []
    try:
        with open(path, encoding='utf-8', errors='replace') as fh:
            lines = fh.readlines()
    except OSError as exc:
        return None, str(exc)
    for n, raw in enumerate(lines, 1):
        line = raw.rstrip('\n')
        if pending:
            delimiter, quoted, strip_tabs = pending[0]
            candidate = line.lstrip('\t') if strip_tabs else line
            if candidate == delimiter:
                pending.pop(0)
                continue
            if quoted:
                continue
            # An unquoted body is expanded, so it is read like any other line below.
        code = strip_comment(line)
        if not code.strip():
            continue
        pending.extend(heredoc_openers(code))
        positions = backticks_outside_single_quotes(code)
        if not positions:
            continue
        words = set(WORD.findall(code[:positions[0]]))
        if 'echo' in words or 'printf' in words:
            hits.append((n, line.strip()))
    return hits, None


def scan(root):
    """Return (discovered, read, hits, problems).

    Discovered and read are counted separately on purpose. Printing a discovered count as if it were
    a read count is worse than printing nothing: it claims coverage the run does not have.
    """
    shell = sorted(glob.glob(os.path.join(root, 'tool', '*.sh')))
    problems = []
    hits = []
    if not os.path.isdir(os.path.join(root, 'tool')):
        # A tree with no tool/ directory is an empty input, not an unreadable file: the difference
        # matters because one is a refusal and the other looks like a partial read.
        return 0, 0, [], ['%s has no tool/ directory, so nothing was read. An empty input is not '
                          'a pass.' % root]
    if not shell:
        return 0, 0, [], ['no tool/*.sh was found under %s, so nothing was read. An empty '
                          'input is not a pass.' % root]
    read = 0
    for path in shell:
        rel = os.path.relpath(path, root)
        found, err = scan_file(path)
        if err is not None:
            problems.append('%s could not be read: %s' % (rel, err))
            continue
        read += 1
        for n, line in found:
            hits.append('%s:%d: %s' % (rel, n, line))
    return len(shell), read, hits, problems


def self_test():
    """Prove the scan fails on the defect and passes on the three look-alikes."""
    cases = [
        # label, file body, expected hit count
        ('a backtick in a double-quoted echo', 'echo "at `$head`"\n', 1),
        ('the defect as it shipped, with literal backticks beside it',
         "{ echo \"## merge gate: #$n at `$head`\"; echo '```'; } >> \"$SUMMARY\"\n", 1),
        ('a single-quoted backtick is literal', "echo '```'\n", 0),
        ('an escaped backtick inside double quotes is literal', 'echo "a \\`b\\` c"\n', 0),
        # Outside quotes too: a backslash-backtick is a literal backtick, and counting it is a false
        # positive on a line that does nothing wrong. A guard with false positives gets switched off.
        ('an escaped backtick outside quotes is literal', 'echo \\`not-a-sub\\`\n', 0),
        # And the escape must not swallow the rest of the line: a real substitution after it still counts.
        ('an escaped backtick does not hide a later substitution', 'echo \\`a\\` `b`\n', 1),
        ('a commented-out echo is not run', '# echo "at `$head`"\n', 0),
        ('command substitution on purpose is not an echo', 'head=`git rev-parse HEAD`\n', 0),
        ('a printf carries the same defect', 'printf "at `%s`\\n" "$head"\n', 1),
        ('two lines, two hits', 'echo "`a`"\necho "`b`"\n', 2),
        ('a backtick in a # inside a string is not a comment',
         'echo "issue #1 at `$head`"\n', 1),
        # A # starts a comment where a word begins, and an operator starts a word. Reading only the
        # blank case made the scanner read prose as code - the same manufactured finding as the
        # escaped backtick, on ordinary shell.
        ('a comment after a semicolon is prose, not code',
         'echo ok; # echo "at `$head`"\n', 0),
        ('a comment after && is prose too', 'true && # printf "`x`"\n', 0),
        ('a hash inside a word is not a comment', 'echo foo#bar `baz`\n', 1),
        # A quoted heredoc body is literal: nothing in it is expanded, so a backtick there is text.
        # Reporting it was a false positive on correct code, and this file said it did not read
        # heredoc bodies while it did.
        ('a quoted heredoc body is literal',
         "cat <<'EOF'\necho \"at `$head`\"\nEOF\n", 0),
        # An unquoted heredoc body IS expanded, so the same line there is the defect.
        ('an unquoted heredoc body is expanded',
         "cat <<EOF\necho \"at `$head`\"\nEOF\n", 1),
        # The terminator is the complete delimiter line. A line that merely starts with it is body.
        ('a line that only starts with the delimiter is still body',
         "cat <<'EOF'\nEOF but not really\necho \"at `$head`\"\nEOF\n", 0),
        # <<- strips leading TABS from the terminator, not spaces, so a tab-indented one closes.
        ('a tab-indented terminator closes a <<- heredoc',
         "cat <<-'EOF'\n\techo \"at `$head`\"\n\tEOF\n", 0),
        # A space-indented terminator does not close it, so the line after it is still body.
        ('a space-indented terminator does not close a <<- heredoc',
         "cat <<-'EOF'\n\techo \"at `$head`\"\n    EOF\n\tEOF\necho \"at `$head`\"\n", 1),
        # The delimiter is the whole word after quote removal, not just its first quoted part.
        ('a delimiter split across quoted and unquoted parts still closes',
         "cat <<E\"O\"F\necho \"at `$head`\"\nEOF\n", 0),
        # A line can open more than one heredoc, and their bodies arrive in declaration order.
        ('two heredocs on one line take their bodies in order',
         "cat <<'A' <<'B'\necho \"at `$a`\"\nA\necho \"at `$b`\"\nB\n", 0),
        # Opener text inside a comment is prose. Reading it as an opener skips the executable lines
        # below it, which is a scanner reporting clean on code it never read.
        ('an opener inside a comment does not suppress the next finding',
         "echo ok # cat <<'EOF'\necho \"at `$head`\"\n", 1),
    ]
    failures = []
    for label, body, want in cases:
        root = tempfile.mkdtemp(prefix='echo-backtick-selftest-')
        os.makedirs(os.path.join(root, 'tool'))
        with open(os.path.join(root, 'tool', 'a.sh'), 'w', encoding='utf-8') as fh:
            fh.write(body)
        _, _, hits, problems = scan(root)
        if problems or len(hits) != want:
            failures.append('%s: expected %d hit(s), got %d hit(s), %d problem(s): %s'
                            % (label, want, len(hits), len(problems),
                               '; '.join(problems + hits)[:200] or 'none'))

    # A .py file is not a shell file: the population is tool/*.sh, and a check
    # that read everything would report its own source.
    root = tempfile.mkdtemp(prefix='echo-backtick-selftest-')
    os.makedirs(os.path.join(root, 'tool'))
    with open(os.path.join(root, 'tool', 'a.py'), 'w', encoding='utf-8') as fh:
        fh.write('echo "`x`"\n')
    _, _, hits, problems = scan(root)
    if hits:
        failures.append('a tool/*.py should be out of scope, got: %s' % '; '.join(hits))
    if not problems:
        failures.append('a tree with no tool/*.sh should refuse, got a pass')

    # Nothing to read is a refusal, not a pass.
    empty = tempfile.mkdtemp(prefix='echo-backtick-empty-')
    _, _, hits, problems = scan(empty)
    if hits or not problems:
        failures.append('an empty tree should refuse with no hits, got %d hit(s), %d problem(s)'
                        % (len(hits), len(problems)))

    # The exit code is part of the contract, and it was the part the code did not keep: the docstring
    # promised 2 for an empty input and the code returned 1. Run the command, because the status
    # lives in main and not in scan.
    import subprocess
    script = os.path.abspath(__file__)
    bare = tempfile.mkdtemp(prefix='echo-backtick-exit-')
    r = subprocess.run([sys.executable, script, '--root', bare], capture_output=True, text=True)
    if r.returncode != 2 or 'REFUSED' not in r.stdout:
        failures.append('an empty input should exit 2 with REFUSED, got rc=%d out=%r'
                        % (r.returncode, r.stdout[-200:]))
    one = tempfile.mkdtemp(prefix='echo-backtick-exit-')
    os.makedirs(os.path.join(one, 'tool'))
    with open(os.path.join(one, 'tool', 'a.sh'), 'w', encoding='utf-8') as fh:
        fh.write('echo "at `$head`"\n')
    r = subprocess.run([sys.executable, script, '--root', one], capture_output=True, text=True)
    if r.returncode != 1:
        failures.append('a finding should exit 1, got rc=%d' % r.returncode)

    if failures:
        for f in failures:
            sys.stderr.write('check_echo_backticks --self-test: %s\n' % f)
        return 1
    print('check_echo_backticks --self-test: %d case(s), all as expected' % (len(cases) + 4))
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--root', default=None)
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    root = args.root or ROOT
    discovered, files, hits, problems = scan(root)
    for h in hits:
        print('echo_backticks: %s' % h)
    for p in problems:
        print('echo_backticks: %s' % p)
    # Two different things were being reported as "problem(s)", and the sentence read as
    # "found something, no problems" - which is what fooled the first reader of this output. The
    # hits ARE the problems; an unreadable file is a separate failure of the check itself.
    print('echo_backticks: %d shell file(s) discovered, %d read, %d finding(s): %d unescaped '
          'backtick line(s), %d unreadable file(s)'
          % (discovered, files, len(hits) + len(problems), len(hits), len(problems)))
    print('echo_backticks: this reads one line at a time, tool/*.sh only, skips quoted heredoc '
          'bodies and reads unquoted ones, and does not read the run: blocks in '
          '.github/workflows. A backtick in those places is the same defect and is not covered '
          'here.')
    if discovered == 0:
        # The contract in this file's docstring has said 2 for an empty input since it was written,
        # and the code returned 1 - a documented contract the code does not follow is the same defect
        # as a case that cannot fail. The refusal keeps its own status so a caller can tell "nothing
        # was read" from "something was found": both are failures, and they are not the same failure.
        print('echo_backticks: REFUSED - there was nothing to read, so a clean result would be a '
              'claim about nothing (exit 2)')
        return 2
    return 1 if (hits or problems) else 0


if __name__ == '__main__':
    sys.exit(main())
