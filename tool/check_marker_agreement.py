#!/usr/bin/env python3
"""Refuse a migration whose marker check names a marker the file never writes.

Why this exists. 1274 carried a guard, a postcheck and a rollback precheck that
each asked whether the body carried `/* 1274 A */`, while the text it inserted was
`/* 1274 A: where he was ... */`. Nothing in the file made the two ends of that
contract agree, so:

  * the guard could never fire, and a second run would have inserted the block
    twice;
  * the postcheck raised on a correct chain, which is how it was found - in CI,
    after the code review had already passed;
  * the rollback's precheck refused every time, so the undo path could not run at
    all, and it would only have been discovered by whoever needed to undo this
    under pressure.

A marker is a contract between two places in the same file: the place that
inserts it and the place that looks for it. This check is the thing that makes
the two ends agree, and it can do it without Postgres because both ends are
literals in the same text.

The rule, deliberately narrow: for every `position('<literal>' in ...)` in a
migration or a rollback, if the literal begins with `/*` then the same literal
must appear in the file outside the position() calls - in the text the file
inserts, or in the body it patches. Nothing else is checked. A wider lint would
fire on things nobody cares about, and a check that fires on things nobody cares
about gets allowlisted, and an allowlist is how a check dies.

Usage:
    python3 tool/check_marker_agreement.py [--root DIR] [--self-test]

Exit codes:
    0  every marker check names a marker its own file writes
    1  a marker check names a marker nothing in the file writes
"""
import argparse
import glob
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

POSITION = re.compile(r'\bposition\s*\(', re.I)
# A plain SQL literal, doubled quotes for an embedded quote. Dollar-quoted strings
# are not considered: every marker check in this repository is written as a plain
# literal, and guessing at the other form would report shapes nobody uses.
LITERAL = re.compile(r"'((?:[^']|'')*)'")


def literal_spans(text):
    """Every plain string literal in the file, as (start, end) of the whole token."""
    return [(m.start(), m.end(), m.group(1).replace("''", "'")) for m in LITERAL.finditer(text)]


def marker_checks(text):
    """The literals a position() call looks for, with the span of each literal.

    Returns a list of (literal, span_start, span_end). A position() call whose
    first argument is not a plain literal - a column, a variable, a concatenation -
    is skipped: there is no second end to compare against.
    """
    out = []
    spans = literal_spans(text)
    for m in POSITION.finditer(text):
        after = [s for s in spans if s[0] >= m.end()]
        if not after:
            continue
        start, end, value = after[0]
        # the literal has to be the first argument: nothing but whitespace between
        if text[m.end():start].strip():
            continue
        out.append((value, start, end))
    return out


def violations(path, text):
    """Marker literals a position() call looks for and the file never writes.

    Every position() literal is masked out before the search, not just the one
    under test. The 1274 shape has the same marker in a guard and in a postcheck,
    so removing one span leaves the other in the text and the marker looks
    written when it is not - the first version of this check did exactly that and
    passed the bug it was written for.
    """
    checks = marker_checks(text)
    masked_parts = []
    last = 0
    for start, end in sorted({(s, e) for _v, s, e in checks}):
        masked_parts.append(text[last:start])
        last = end
    masked_parts.append(text[last:])
    masked = ''.join(masked_parts)

    found, seen = [], set()
    for value, _start, _end in checks:
        if not value.startswith('/*') or value in seen:
            continue
        seen.add(value)
        if value not in masked:
            found.append(value)
    return found


def scan(root):
    problems = []
    paths = sorted(glob.glob(os.path.join(root, 'supabase', 'migrations', '*.sql')) +
                   glob.glob(os.path.join(root, 'supabase', 'rollback', '*.sql')))
    for path in paths:
        with open(path, encoding='utf-8', errors='replace') as fh:
            text = fh.read()
        for value in violations(path, text):
            problems.append((os.path.relpath(path, root), value))
    return problems


# --- self-test ---------------------------------------------------------------
# Each case is a small file whose marker contract holds or does not. The check has
# to go red on the ones that do not, and it has to stay quiet on the two shapes
# that look wrong and are not: a marker from an earlier migration (the file that
# patches it writes it again) and a position() on something that is not a marker.
CASES = [
    ('marker written by the same file', """
DO $x$ BEGIN
  IF position('/* 12 A */' in v_def) > 0 THEN RETURN; END IF;
  v_add := $p$  /* 12 A */
  UPDATE t SET x = 1;$p$;
END $x$;
""", []),
    ('marker with the explanation inside it, the 1274 shape', """
DO $x$ BEGIN
  IF position('/* 12 A */' in v_def) > 0 THEN RETURN; END IF;
  v_add := $p$  /* 12 A: where he was when he accepted */$p$;
END $x$;
""", ['/* 12 A */']),
    ('a rollback that looks for the marker it removes', """
DO $x$ BEGIN
  IF position('/* 12 A */' in v_def) = 0 THEN RAISE EXCEPTION 'no marker'; END IF;
  EXECUTE replace(v_def, '  /* 12 A */' || v_anchor, v_anchor);
END $x$;
""", []),
    ('a rollback that looks for a marker the migration wrote with a colon', """
DO $x$ BEGIN
  IF position('/* 12 A */' in v_def) = 0 THEN RAISE EXCEPTION 'no marker'; END IF;
  EXECUTE replace(v_def, '  /* 12 A:' || v_anchor, v_anchor);
END $x$;
""", ['/* 12 A */']),
    ('the same missing marker in a guard and a postcheck, the 1274 shape', """
DO $x$ BEGIN
  IF position('/* 12 A */' in v_def) > 0 THEN RETURN; END IF;
  v_add := $p$  /* 12 A: where he was when he accepted */$p$;
  IF position('/* 12 A */' in v_def) = 0 THEN RAISE EXCEPTION 'postcheck'; END IF;
END $x$;
""", ['/* 12 A */']),
    ('a position() on a body fragment is not a marker and is left alone', """
DO $x$ BEGIN
  IF position('_driver_accept_state(p_driver_id)' in v_def) = 0 THEN RAISE EXCEPTION 'no'; END IF;
END $x$;
""", []),
]


def self_test():
    ok = True
    for name, body, want in CASES:
        with tempfile.TemporaryDirectory() as tmp:
            os.makedirs(os.path.join(tmp, 'supabase', 'migrations'))
            path = os.path.join(tmp, 'supabase', 'migrations', '000_case.sql')
            with open(path, 'w', encoding='utf-8') as fh:
                fh.write(body)
            got = [v for _p, v in scan(tmp)]
        if got == want:
            print('PASS  %s' % name)
        else:
            ok = False
            print('FAIL  %s: wanted %r, got %r' % (name, want, got))
    print('self-test: %s' % ('ok' if ok else 'FAILED'))
    return 0 if ok else 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=ROOT)
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    problems = scan(args.root)
    for path, value in problems:
        print('marker_agreement: %s checks for %s, which nothing in the file writes' % (path, value))
    if problems:
        print('marker_agreement: %d marker check(s) name a marker their own file never writes. '
              'A check that cannot match fails closed on a correct chain and open on a second run.'
              % len(problems))
        return 1
    print('marker_agreement: every marker a position() looks for is written by the same file')
    return 0


if __name__ == '__main__':
    sys.exit(main())
