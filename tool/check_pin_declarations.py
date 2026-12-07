#!/usr/bin/env python3
"""Check that a migration which pins a function body declares the file that supplies it.

A pin is a claim about a body the migration is about to rewrite. The body arrives from
some other file, and on this repository the file that supplies it is not always applied
before the pinning one: the returns-gap chain holds 984/985/999/1000/1001, 1057 and
anything that requires them out of the startup set, so those files apply AFTER the main
chain. A pin written against the numeric order therefore measures a body that production
never had at that point.

1134 is the case that cost a night. It pins _pos_void_core, 985 installs it, 985 is held
out of the startup set, and 1134 declared only `requires 1131 1132`. So the derivation
never held 1134 out, 1134 ran before 985, and its pin described 442's body. The pin was
changed twice to match runs that were measuring the harness instead of the database.

This check makes that impossible: for every pin, find the file that supplies the body,
and if that file is in the hold-out set, require a DIRECT requires edge from the pinning
file to it. Direct, not transitive - a transitive dependency is true and invisible, and
tonight's failure was a reader being unable to see why an order was what it was.

Usage:
  tool/check_pin_declarations.py [--migrations-dir supabase/migrations]
                                 [--dependencies supabase/migrations/DEPENDENCIES.txt]
                                 [--held-file PATH | --no-held] [--self-test]

The hold-out set is read from `tool/derive_chain_holdout.py --allow-absent-roots
--paths-only`, the same derivation the workflow uses, so this check and the harness
cannot disagree about which files are held.

Fails closed: a pin whose supplying file cannot be determined is a failure, not a skip.
Exit status 0 when every pin declares its supplier, 1 otherwise.
"""

import argparse
import os
import re
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import check_pinned_bodies as cpb  # noqa: E402  the resolver lives there, and must be one


def parse_dependencies(path):
    """{migration number: set of required numbers} from DEPENDENCIES.txt."""
    edges = {}
    with open(path, encoding='utf-8', errors='ignore') as fh:
        for raw in fh:
            line = raw.split('#', 1)[0].strip()
            if ' requires ' not in line:
                continue
            left, right = line.split(' requires ', 1)
            m = re.match(r'\s*(\d+)', left)
            if not m:
                continue
            nums = set()
            for token in re.split(r'[,\s]+', right):
                if token.strip().isdigit():
                    nums.add(int(token.strip()))
            edges.setdefault(int(m.group(1)), set()).update(nums)
    return edges


def derive_held(repo_root):
    """The hold-out set as basenames, from the derivation the workflow uses."""
    tool = os.path.join(repo_root, 'tool', 'derive_chain_holdout.py')
    if not os.path.exists(tool):
        raise SystemExit('check_pin_declarations: %s is missing, so the hold-out set is '
                         'unknown and this check cannot pass' % tool)
    out = subprocess.run([sys.executable, tool, '--allow-absent-roots', '--paths-only'],
                         cwd=repo_root, capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit('check_pin_declarations: the hold-out derivation refused (exit %d); '
                         'DEPENDENCIES.txt is the thing to fix\n%s%s'
                         % (out.returncode, out.stdout, out.stderr))
    held = set()
    for line in out.stdout.splitlines():
        line = line.strip()
        if line:
            held.add(os.path.basename(line))
    return held


def check(migrations_dir, deps_path, held):
    files = cpb.load(migrations_dir)
    by_number = {}
    for f in files:
        by_number.setdefault(f['number'], set()).add(f['name'])
    edges = parse_dependencies(deps_path)
    failures = []
    rows = 0
    for f in files:
        for name, arity, _md5, _length, _anchors, offset in cpb.pins_in(f):
            rows += 1
            label = '%s/%d' % (name, arity)
            resolved = cpb.resolve(files, name, arity, f, offset)
            if resolved is None:
                failures.append((f['name'], label,
                                 'nothing below it supplies this body, so the pin measures '
                                 'something the tree does not have'))
                continue
            source = resolved[0]
            if source == f['name']:
                # the pinning file defines the body itself, so no other file supplies it
                continue
            src_number = cpb.number(source)
            if src_number > f['number']:
                failures.append((f['name'], label,
                                 'the body is supplied by %s, which is numbered above this file '
                                 '(%d > %d): at this point in the sequence that body does not '
                                 'exist yet' % (source, src_number, f['number'])))
                continue
            if source not in held:
                continue
            declared = edges.get(f['number'], set())
            if src_number in declared:
                continue
            failures.append((f['name'], label,
                             '%s supplies this body and is held out of the startup set, but this '
                             'file does not declare it. Add it to DEPENDENCIES.txt as: '
                             '%d requires %d %s'
                             % (source, f['number'], src_number,
                                ' '.join(str(n) for n in sorted(declared)))))
    return rows, failures


def self_test():
    """Six fixtures, two of them the night this check exists for."""
    body = "\nBEGIN\n  RETURN 1;\nEND;\n"
    import hashlib
    md5 = hashlib.md5(body.encode()).hexdigest()
    n = len(body)
    define = ("CREATE OR REPLACE FUNCTION public.f() RETURNS int LANGUAGE plpgsql\n"
              "AS $function$" + body + "$function$;\n")
    pin = ("DO $$ DECLARE v_oid oid := to_regprocedure('public.f()'); v_src text;\n"
           "BEGIN\n  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;\n"
           "  IF md5(v_src) <> '%s' OR length(v_src) <> %d THEN\n"
           "    RAISE EXCEPTION 'stale';\n  END IF;\nEND $$;\n" % (md5, n))

    cases = [
        # name, files, dependencies text, held set, want exit
        ('held and declared', {'985_producer.sql': define, '1134_pinner.sql': pin},
         '1134 requires 985 1131\n', {'985_producer.sql'}, 0),
        # the night itself: held, and only the neighbours declared
        ('held and undeclared', {'985_producer.sql': define, '1134_pinner.sql': pin},
         '1134 requires 1131 1132\n', {'985_producer.sql'}, 1),
        ('not held, no edge needed', {'985_producer.sql': define, '1134_pinner.sql': pin},
         '', set(), 0),
        ('producer unknown', {'1134_pinner.sql': pin}, '', set(), 1),
        ('transitive only is not enough', {'985_producer.sql': define,
                                           '1130_middle.sql': '-- a migration between them\n',
                                           '1134_pinner.sql': pin},
         '1134 requires 1130\n1130 requires 985\n', {'985_producer.sql'}, 1),
        ('producer numbered above', {'1134_pinner.sql': pin, '1140_producer.sql': define},
         '', set(), 1),
    ]
    bad = 0
    for label, files, deps, held, want in cases:
        d = tempfile.mkdtemp()
        mig = os.path.join(d, 'migrations')
        os.makedirs(mig)
        for fname, text in files.items():
            with open(os.path.join(mig, fname), 'w', encoding='utf-8') as fh:
                fh.write(text)
        dep_path = os.path.join(mig, 'DEPENDENCIES.txt')
        with open(dep_path, 'w', encoding='utf-8') as fh:
            fh.write(deps)
        _rows, failures = check(mig, dep_path, held)
        got = 1 if failures else 0
        print('%-28s exit %d (want %d) %s' % (label, got, want, 'ok' if got == want else 'WRONG'))
        if got != want:
            bad += 1
    print('self-test: %s' % ('ok' if not bad else '%d case(s) wrong' % bad))
    return 1 if bad else 0


def main():
    ap = argparse.ArgumentParser(
        description='Check that a migration pinning a function body declares the file that '
                    'supplies it, whenever that file is held out of the startup set.',
        epilog='THE RULE, and why it is the direct edge: a pin measures a body that another '
               'file supplies, so the edge has to be in the file that reads the body. A '
               'transitive edge is not enough. 1138 requires 1137 and 1137 requires 985 does '
               'reach 985, and it is true and invisible - nobody reading 1138 could have known '
               'why its order was what it was. The closure derives the hold-out set for the '
               'harness; the human reads the file. Do not relax this to a transitive check: the '
               'line costs one line per dependency, and the cost of invisibility was a night.\n\n'
               'LIMITATION, read before trusting a green: this reads declared edges and file '
               'text. It cannot see a body produced by a file that is not in the tree, ordering '
               'imposed outside DEPENDENCIES.txt, or a definition built by dynamic SQL the parser '
               'cannot read. Where it cannot see, it fails rather than passing.')
    ap.add_argument('--migrations-dir', default='supabase/migrations')
    ap.add_argument('--dependencies', default=None)
    ap.add_argument('--held-file', default=None,
                    help='file of held migration paths, one per line (default: derive them)')
    ap.add_argument('--no-held', action='store_true', help='treat nothing as held')
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    deps = args.dependencies or os.path.join(args.migrations_dir, 'DEPENDENCIES.txt')
    if not os.path.exists(deps):
        print('check_pin_declarations: %s is missing, so no pin can be shown to declare its '
              'supplier' % deps)
        return 1
    if args.no_held:
        held = set()
    elif args.held_file:
        held = {os.path.basename(l.strip()) for l in open(args.held_file) if l.strip()}
    else:
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(args.migrations_dir)))
        held = derive_held(repo_root)

    rows, failures = check(args.migrations_dir, deps, held)
    print('%d pin(s) checked in %s, %d held file(s)' % (rows, args.migrations_dir, len(held)))
    if failures:
        print('%d problem(s):' % len(failures))
        for fname, label, why in failures:
            print('  %s pins %s: %s' % (fname, label, why))
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
