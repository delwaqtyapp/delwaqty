#!/usr/bin/env python3
"""LESSON-013 anchor-freshness scan (generalized from
reanchor-611-r6/verify_anchors.py + verify_anchors2.py).

Every anchor in the 749 SQL (the v_a*/v_anchor/v_old_* constant texts in
its patch blocks) must occur EXACTLY ONCE in the LIVE (effective) body of
the function it patches, after ALL prior migrations.

Effective body = the prosrc of the LAST full CREATE OR REPLACE FUNCTION
definition of the target function among migrations numbered < 749, with
every subsequent anchor-patch block targeting that function applied in
migration order (706's E-string patches, 708's $q$ patches, ...). Each
prior patch is itself asserted to find its anchor exactly once at apply
time — the same guard the SQL uses at runtime — so a reconstruction that
diverges from what the migrations expected FAILs loudly instead of
silently passing.

Usage: python3 scan_lesson013.py [--sql PATH] [--migrations-dir DIR]
Prints a table per anchor + TOTAL FAIL. Exit 0 iff TOTAL FAIL == 0.
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import scanlib  # noqa: E402

SQL = os.environ.get('SCAN_SQL',
                     '/home/hatch/workspace/delwaqty-settlement-fix/build/749_settlement_fix.sql')
MIG_DIR = os.environ.get('SCAN_LIVE_MIGRATIONS',
                         '/home/hatch/workspace/reanchor-611-r10/live/migrations')

for i, a in enumerate(sys.argv[1:]):
    if a == '--sql' and i + 2 < len(sys.argv):
        SQL = sys.argv[i + 2]
    if a == '--migrations-dir' and i + 2 < len(sys.argv):
        MIG_DIR = sys.argv[i + 2]

fails = []


def fail(msg):
    fails.append(msg)
    print('  FAIL:', msg)


def build_indexes(mig_dir, funcs):
    """One pass over the migration cache.
    Returns (definitions, patches):
      definitions: func -> [(number, basename, prosrc)] in migration order
      patches: func -> [(number, basename, steps)] where steps are
          ('pair', anchor, repl) or ('choice', probe, then_pairs,
          else_pairs) — see scanlib.patch_steps.
    """
    definitions = {f: [] for f in funcs}
    patches = {f: [] for f in funcs}
    for num, base, path in scanlib.load_migration_cache(mig_dir):
        if num >= 749:
            continue
        text = open(path, encoding='utf-8', errors='replace').read()
        for func in funcs:
            for m in re.finditer(
                    r"CREATE OR REPLACE FUNCTION public\." + re.escape(func) +
                    # NOTE: RETURNS is optional — OUT-param functions (e.g.
                    # _mwallet_limits) omit it; requiring it made the
                    # non-greedy args capture run on to the NEXT function.
                    r"\((.*?)\)\s*(?:RETURNS\b.*?)?\s*LANGUAGE \w+",
                    text, re.S):
                try:
                    body = scanlib.extract_prosrc(
                        text, func + '(' + m.group(1) + ')')
                except AssertionError:
                    continue
                definitions[func].append((num, base, body))
        for f, sig, steps in scanlib.patch_steps(text):
            if f in patches and steps:
                patches[f].append((num, base, steps))
    return definitions, patches


def apply_steps(body, steps, func, num, base):
    """Apply a patch section's steps to a body. Returns (new_body, fails).
    A 'pair' must find its anchor exactly once (fail-closed). A 'choice'
    takes the branch matching the body's current state (609's idempotency
    probe) and each pair in the taken branch must find its anchor once."""
    fails = []
    for step in steps:
        if step[0] == 'pair':
            _, anchor, repl = step
            n = scanlib.count_occurrences(body, anchor)
            if n != 1:
                fails.append(f'{func}: prior patch from migration {num} '
                             f'({base}) anchor occurs {n}x in the effective '
                             f'body (expected exactly 1) — reconstruction '
                             f'diverged; anchor={anchor[:80]!r}')
                continue
            body = body.replace(anchor, repl)
        else:
            _, probe, then_ps, else_ps = step
            branch = then_ps if probe in body else else_ps
            for anchor, repl in branch:
                n = scanlib.count_occurrences(body, anchor)
                if n != 1:
                    fails.append(f'{func}: prior patch from migration {num} '
                                 f'({base}) conditional-branch anchor occurs '
                                 f'{n}x (expected exactly 1) — reconstruction '
                                 f'diverged; anchor={anchor[:80]!r}')
                    continue
                body = body.replace(anchor, repl)
    return body, fails


def main():
    sql = open(SQL, encoding='utf-8').read()
    sections = list(scanlib.patch_sections(sql))
    print(f'749 SQL patch sections: {len(sections)}')
    anchors_total = 0
    for func, sig, pairs in sections:
        print(f'  {func} ({sig}): {len(pairs)} anchor(s)')
        anchors_total += len(pairs)
    print(f'anchors total: {anchors_total}')
    if anchors_total != 17:
        fail(f'expected 17 anchors in the 749 SQL, got {anchors_total} '
             f'(patch blocks added/removed — update this scan\'s expectation)')

    funcs = sorted({f for f, _, _ in sections})
    definitions, patches = build_indexes(MIG_DIR, funcs)
    print(f'\nmigration cache: {len(scanlib.load_migration_cache(MIG_DIR))} files')

    bodies = {}
    for func in funcs:
        defs = definitions[func]
        if not defs:
            fail(f'{func}: no full definition found in any migration < 749')
            bodies[func] = None
            continue
        base_num, base_name, body = defs[-1]
        print(f'\n{func}: base = migration {base_num} ({base_name}), '
              f'{len(defs)} full definition(s) total')
        for num, base, steps in patches[func]:
            if num <= base_num:
                continue
            n_pairs = sum(1 if s[0] == 'pair' else len(s[2]) + len(s[3])
                          for s in steps)
            print(f'  applying prior patch from migration {num} ({base}): '
                  f'{n_pairs} pair(s)')
            body, step_fails = apply_steps(body, steps, func, num, base)
            for sf in step_fails:
                fail(sf)
        bodies[func] = body

    print('\n--- anchor check vs effective live bodies ---')
    for func, sig, pairs in sections:
        body = bodies.get(func)
        if body is None:
            continue
        for k, (anchor, repl) in enumerate(pairs, 1):
            n = scanlib.count_occurrences(body, anchor)
            status = 'OK' if n == 1 else 'FAIL'
            print(f'  {func} A{k}: occurs {n}x in effective body [{status}]')
            if n != 1:
                fail(f'{func} A{k}: anchor occurs {n}x in the effective live '
                     f'body (expected exactly 1) — anchor drifted; '
                     f'anchor={anchor[:100]!r}')

    print(f'\nTOTAL FAIL: {len(fails)}')
    sys.exit(1 if fails else 0)


if __name__ == '__main__':
    main()
