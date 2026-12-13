#!/usr/bin/env python3
"""The CI job for tool/check_extension_function_qualification.py.

WHY THIS IS A SCRIPT AND NOT THE CHECKER ITSELF IN THE WORKFLOW. The checker reports every
unqualified extension-function reference in the tree, and one of them is
`supabase/migrations/340_cashier_core.sql:156` - in a file that is applied on production and
cannot be edited. A job that runs the checker directly is red on its first run and stays red, and
a gate that is always red is a gate nobody reads. This script keeps the gate red for everything
that is NOT on the accepted list, and keeps the list honest in both directions:

  * a finding on the accepted list     -> printed as accepted, does not fail the job
  * a finding NOT on the list          -> fails, naming the file, the line and the fix
  * an accepted entry with no finding  -> fails, because a list that is never pruned stops
                                          describing the tree and starts hiding it
  * the checker refusing (exit 2)      -> fails, whatever the list says
  * an unreadable accepted-list line   -> fails, because a baseline that cannot be parsed is a
                                          baseline that silently accepts everything

EVERY RUN SAYS WHAT IT LOOKED AT, including a green one. A green gate that does not say what it
examined cannot be told from one that examined nothing.

WORKFLOW STEPS THIS SCRIPT EXPECTS (the CI lane wires them; the tool dir owns neither):

    - name: Self-test the extension qualification check
      run: python3 tool/check_extension_function_qualification.py --self-test
    - name: No unqualified extension function in DDL
      run: python3 tool/check_extension_qualification_ci.py --root .

Exit codes: 0 pass, 1 fail, 2 refused (could not check, so it will not answer clean).
"""

import argparse
import importlib.util
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CHECKER = os.path.join(HERE, 'check_extension_function_qualification.py')
ACCEPTED = os.path.join(HERE, 'extension_qualification_accepted.txt')

# A finding line, as the checker prints it: two spaces, path, colon, line number, colon, why.
FINDING_RE = re.compile(r'^\s+(\S+\.sql):(\d+):\s*(.+)$')


def load_checker():
    spec = importlib.util.spec_from_file_location('_ext_qual', CHECKER)
    if spec is None or spec.loader is None:
        raise RuntimeError('cannot load %s' % CHECKER)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def parse_accepted(text):
    """`path:line  # reason` per line. Returns (entries, problems). A reason is required."""
    entries, problems = {}, []
    for n, raw in enumerate(text.splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith('#'):
            continue
        body, sep, reason = line.partition('#')
        key = body.strip()
        if not sep or not reason.strip():
            problems.append('line %d: no reason after "#": %s' % (n, raw))
            continue
        if not re.match(r'^\S+\.sql:\d+$', key):
            problems.append('line %d: not `path.sql:line`: %s' % (n, raw))
            continue
        entries[key] = reason.strip()
    return entries, problems


def judge(findings, accepted, checker_code):
    """Pure decision function, so the self-test can drive it without a tree.

    findings: list of `path.sql:line` keys the checker reported.
    Returns (code, lines).
    """
    lines = []
    if checker_code == 2:
        return 2, ['check_extension_qualification_ci: REFUSED - the checker could not read the '
                   'tree, so this job will not answer clean']
    if checker_code not in (0, 1):
        return 2, ['check_extension_qualification_ci: REFUSED - unexpected checker exit %d'
                   % checker_code]

    new = [f for f in findings if f not in accepted]
    stale = [k for k in accepted if k not in findings]
    for f in findings:
        if f in accepted:
            lines.append('check_extension_qualification_ci: accepted  %s  (%s)'
                         % (f, accepted[f]))
    for f in new:
        lines.append('check_extension_qualification_ci: FAIL  %s is not on the accepted list; '
                     'qualify the call as <schema>.<fn>() - see the reason in the checker header'
                     % f)
    for k in stale:
        lines.append('check_extension_qualification_ci: FAIL  %s is on the accepted list and the '
                     'checker no longer reports it; delete that line, a list that is not pruned '
                     'stops describing the tree' % k)
    return (1 if (new or stale) else 0), lines


def run(root, accepted_path):
    mod = load_checker()
    with open(accepted_path, encoding='utf-8') as fh:
        accepted_text = fh.read()
    accepted, problems = parse_accepted(accepted_text)
    if problems:
        for p in problems:
            print('check_extension_qualification_ci: FAIL  accepted list %s' % p)
        print('check_extension_qualification_ci: %d problem(s) in %s'
              % (len(problems), accepted_path))
        return 1

    code, out = mod.check(root)
    findings = []
    for line in out:
        m = FINDING_RE.match(line)
        if m:
            findings.append('%s:%s' % (m.group(1), m.group(2)))

    jcode, lines = judge(findings, accepted, code)
    for line in lines:
        print(line)
    if jcode == 2:
        # A refused run examined nothing usable; a summary of "0 findings" beside it would read
        # like a clean answer.
        return 2
    print('check_extension_qualification_ci: %d finding(s) in the tree, %d accepted, %d new, '
          '%d stale (root %s, accepted list %s)'
          % (len(findings), len(findings) - len([f for f in findings if f not in accepted]),
             len([f for f in findings if f not in accepted]),
             len([k for k in accepted if k not in findings]), root, accepted_path))
    return jcode


def self_test():
    cases = []
    A = {'supabase/migrations/1_old.sql:10': 'applied and uneditable'}
    cases.append(('nothing found, nothing accepted, green',
                  judge([], {}, 0)[0], 0))
    cases.append(('one finding, not accepted, red',
                  judge(['supabase/migrations/2_new.sql:5'], {}, 1)[0], 1))
    cases.append(('one finding, accepted, green',
                  judge(['supabase/migrations/1_old.sql:10'], A, 1)[0], 0))
    cases.append(('one new beside one accepted, red',
                  judge(['supabase/migrations/1_old.sql:10',
                         'supabase/migrations/2_new.sql:5'], A, 1)[0], 1))
    cases.append(('accepted entry that is gone, red',
                  judge([], A, 0)[0], 1))
    cases.append(('checker refused, refuses even with an accepted entry',
                  judge(['supabase/migrations/1_old.sql:10'], A, 2)[0], 2))
    cases.append(('accepted line without a reason, red',
                  parse_accepted('supabase/migrations/1_old.sql:10\n')[1] != [], True))
    cases.append(('accepted line with a reason, parses',
                  parse_accepted('supabase/migrations/1_old.sql:10  # why\n')[0],
                  {'supabase/migrations/1_old.sql:10': 'why'}))
    cases.append(('comment and blank lines are ignored',
                  parse_accepted('# hi\n\n')[0], {}))
    cases.append(('a finding line is parsed the way the checker prints it',
                  bool(FINDING_RE.match(
                      "  supabase/migrations/340_cashier_core.sql:156: gen_random_bytes() is "
                      "installed into schema extensions")), True))

    failures = [(n, got, want) for n, got, want in cases if got != want]
    for name, got, want in cases:
        print('  %-62s got %-6r want %r' % (name, got, want))
    if failures:
        print('check_extension_qualification_ci --self-test: %d of %d cases failed'
              % (len(failures), len(cases)))
        return 1
    print('check_extension_qualification_ci --self-test: %d cases, all as expected' % len(cases))
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default='.')
    ap.add_argument('--accepted', default=ACCEPTED)
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    try:
        return run(args.root, args.accepted)
    except Exception as exc:                      # noqa: BLE001 - refuse, never answer clean
        print('check_extension_qualification_ci: REFUSED - %s: %s' % (type(exc).__name__, exc))
        return 2


if __name__ == '__main__':
    sys.exit(main())
