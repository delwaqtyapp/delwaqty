#!/usr/bin/env python3
"""Report-only: list every file a workflow `run:` line invokes that is not in the tree.

Prints, per workflow: the number of run lines examined, the number of distinct
paths referenced, and each referenced path that does not exist. Exits 0 always.
A workflow with no run lines is printed as a line, not skipped silently.
"""
import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1] if len(sys.argv) > 1 else '.').resolve()
WF = ROOT / '.github' / 'workflows'
PATH_RE = re.compile(r'(?<![\w/.-])((?:[\w.-]+/)*[\w.-]+\.(?:sh|py|sql|cjs|mjs|js|ts))(?![\w/.-])')

def run_lines(text):
    """Yield each run line, expanding block scalars."""
    lines = text.splitlines()
    out = []
    i = 0
    while i < len(lines):
        line = lines[i]
        m = re.match(r'^(\s*)(?:-\s+)?run:\s*(.*)$', line)
        if not m:
            i += 1
            continue
        indent, rest = m.group(1), m.group(2).strip()
        if rest in ('|', '>', '|-', '>-', '|+', '>+'):
            i += 1
            block_indent = None
            while i < len(lines):
                cur = lines[i]
                if cur.strip() == '':
                    out.append('')
                    i += 1
                    continue
                cur_indent = len(cur) - len(cur.lstrip())
                if block_indent is None:
                    block_indent = cur_indent
                if cur_indent < block_indent:
                    break
                out.append(cur.strip())
                i += 1
            continue
        out.append(rest)
        i += 1
    return out

def main():
    if not WF.is_dir():
        print('no .github/workflows directory under %s' % ROOT)
        return 0
    files = sorted(list(WF.glob('*.yml')) + list(WF.glob('*.yaml')))
    total_runs = 0
    all_refs = set()
    missing_total = 0
    name_total = 0
    no_run = []
    for f in files:
        text = f.read_text(encoding='utf-8', errors='replace')
        runs = run_lines(text)
        total_runs += len(runs)
        if not runs:
            no_run.append(f.name)
            continue
        refs = set()
        for r in runs:
            for m in PATH_RE.finditer(r):
                refs.add(m.group(1))
        refs = {r for r in refs if not r.startswith(('http://', 'https://'))}
        all_refs |= refs
        pathrefs = {r for r in refs if '/' in r}
        namerefs = refs - pathrefs
        name_total += len(namerefs)
        missing = sorted(r for r in pathrefs if not (ROOT / r).exists())
        if missing:
            missing_total += len(missing)
            print('%-58s run-lines=%-3d path-refs=%-3d name-only=%-2d MISSING=%d' % (f.name, len(runs), len(pathrefs), len(namerefs), len(missing)))
            for m in missing:
                print('    not in tree: %s' % m)
        else:
            print('%-58s run-lines=%-3d path-refs=%-3d name-only=%-2d missing=0' % (f.name, len(runs), len(pathrefs), len(namerefs)))
    print('')
    print('TOTAL workflows=%d run-lines=%d distinct-paths=%d name-only-refs=%d missing=%d'
          % (len(files), total_runs, len(all_refs), name_total, missing_total))
    if no_run:
        print('workflows with no run lines parsed (check by hand): %s' % ', '.join(no_run))
    return 0

if __name__ == '__main__':
    sys.exit(main())
