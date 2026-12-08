#!/usr/bin/env python3
"""Prove the returns-chain hold-out is a transitive closure, not one level deep.

tool/derive_chain_holdout.py holds out the returns-chain roots and everything that
requires a held file. The "everything that requires a held file" part is a loop, and a
loop is the part that regresses: the one-level version passes every single-edge case and
silently leaves a grandchild in the startup set, where it is applied before the file it
depends on. That is not a hypothetical - 1191 declared `1191 requires 1177` and was
applied in the startup set while 1177 was held into the chain, and its own pre-image
guard refused with "this is not the body 1177 installed".

The cases below are run against the real tool, in a temporary tree, so this test cannot
drift from the thing it tests. Every case states the exact set it expects, and the two
transitive cases are the ones that must fail when the loop is replaced by a single pass.

The last case is the honest limit, and it is here on purpose: the walk sees declared
edges only. An undeclared `requires` line is invisible to it, which is exactly what
happened tonight. A future "fix" that infers edges from filenames or from a prefix would
turn this case red, and it should.

Usage: python3 tool/test_derive_chain_holdout.py
Exit 0 when every case behaves, 1 otherwise.
"""
import os
import subprocess
import sys
import tempfile

TOOL = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'derive_chain_holdout.py')


def build(directory, migrations, dependencies):
    mig = os.path.join(directory, 'migrations')
    os.mkdir(mig)
    for name in migrations:
        open(os.path.join(mig, name), 'w').close()
    path = os.path.join(directory, 'DEPENDENCIES.txt')
    with open(path, 'w', encoding='utf-8') as fh:
        fh.write(dependencies)
    return mig, path


def derive(mig, deps, roots):
    p = subprocess.run([sys.executable, TOOL, '--migrations', mig, '--dependencies', deps,
                        '--roots', roots, '--paths-only'],
                       capture_output=True, text=True)
    held = sorted(os.path.basename(line.strip()) for line in p.stdout.splitlines() if line.strip())
    return p.returncode, held, (p.stdout + p.stderr).strip()


def main():
    cases = []

    # One edge: the shape every version of this tool gets right.
    cases.append((
        'a file that requires a held root is held with it',
        ['900_root.sql', '901_requires_root.sql'],
        '901 requires 900\n',
        '900',
        ['900_root.sql', '901_requires_root.sql'],
        None,
    ))

    # Two edges, which is where a single pass stops. 902 is never named beside a root.
    cases.append((
        'a file two edges from a held root is held, not left in the startup set',
        ['900_root.sql', '901_requires_root.sql', '902_requires_901.sql'],
        '901 requires 900\n902 requires 901\n',
        '900',
        ['900_root.sql', '901_requires_root.sql', '902_requires_901.sql'],
        None,
    ))

    # The same graph with the lines the other way round: a one-pass walk that reads the
    # file top to bottom would miss 901 here even though it catches it above.
    cases.append((
        'the closure does not depend on the order the lines are written in',
        ['900_root.sql', '901_requires_root.sql', '902_requires_901.sql'],
        '902 requires 901\n901 requires 900\n',
        '900',
        ['900_root.sql', '901_requires_root.sql', '902_requires_901.sql'],
        None,
    ))

    # A dependent of a dependent of a dependent: three edges, one root.
    cases.append((
        'four levels deep is still the same set',
        ['900_root.sql', '901_a.sql', '902_b.sql', '903_c.sql', '904_free.sql'],
        '901 requires 900\n902 requires 901\n903 requires 902\n',
        '900',
        ['900_root.sql', '901_a.sql', '902_b.sql', '903_c.sql'],
        None,
    ))

    # The honest limit: an edge nobody declared is invisible, and stays invisible.
    cases.append((
        'an undeclared edge is not guessed, and its dependent stays in the startup set',
        ['900_root.sql', '901_requires_root.sql', '902_undeclared.sql'],
        '901 requires 900\n',
        '900',
        ['900_root.sql', '901_requires_root.sql'],
        None,
    ))

    # The refusals, which are the other half of the tool's contract.
    cases.append((
        'a requires cycle is refused and named',
        ['900_root.sql', '901_a.sql', '902_b.sql'],
        '901 requires 902\n902 requires 901\n',
        '900',
        None,
        'cycle',
    ))
    cases.append((
        'a dependency with no file in the tree is refused and named',
        ['900_root.sql', '901_a.sql'],
        '901 requires 999\n',
        '900',
        None,
        '999',
    ))

    bad = 0
    for name, migrations, dependencies, roots, want_held, want_in_output in cases:
        with tempfile.TemporaryDirectory() as d:
            mig, deps = build(d, migrations, dependencies)
            rc, held, out = derive(mig, deps, roots)
        if want_held is None:
            ok = rc != 0 and want_in_output in out
            detail = 'rc=%d (want non-zero)' % rc
            if not ok and rc != 0:
                detail += '; message did not contain %r' % want_in_output
        else:
            ok = rc == 0 and held == sorted(want_held)
            detail = 'held=%s' % (', '.join(held) if held else '(none)')
        print('%-72s %s' % (name, 'ok' if ok else 'FAIL'))
        if not ok:
            bad += 1
            print('   %s' % detail)
            if want_held is not None:
                print('   want=%s' % ', '.join(sorted(want_held)))
            print('   output: %s' % out[:300])
    print('self-test: %s' % ('ok, %d case(s)' % len(cases) if not bad
                             else '%d case(s) failed' % bad))
    return 0 if not bad else 1


if __name__ == '__main__':
    sys.exit(main())
