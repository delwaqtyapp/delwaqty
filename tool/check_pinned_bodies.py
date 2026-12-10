#!/usr/bin/env python3
"""Check every body pin in supabase/migrations against the body the tree actually supplies.

A pin is a migration's claim about a function body it is about to rewrite:

    IF md5(v_src) <> '1730a88e...' OR length(v_src) <> 10936 THEN
      RAISE EXCEPTION '... is not the body this migration was written against ...'

WHAT THIS IS, AND WHAT IT IS NOT

This is a fast approximation of the chain, not a replacement for it. It reads the bodies
the migration files supply; the database sees the bodies the chain produces, and those
differ wherever a later migration patches a body by string surgery or a file defines a
function more than once. On cashier_return_sale it agreed with the live apply to the
character. On _pos_void_core it did not, and the number that paragraph used to carry was the
wrong way round: the tree resolves to 5d9080e5 / 4959, production returns 5d9080e5 / 4959, and
ff0ca9cb / 3229 was what a replay of the surgery produced - not a body either side holds. A
disagreement means "go and read the chain", never "the pin is stale".

WHY AN APPROXIMATION EXISTS AT ALL

Because the chain cannot be built where this lane runs. The box has PostgreSQL without
postgis, and 000_baseline.sql stops at line 19 on CREATE EXTENSION postgis, so a full
apply has never run there. Every pin number produced on that box came from the files, and
the first set produced that way was wrong in exactly the case this header describes. Keep
the reason: a limitation nobody understands gets removed by the next person who finds it
inconvenient; a limitation with a reason gets kept.

The claim is checked at apply time, which is the worst moment to discover it is stale:
the migration refuses, on production or weeks later, and the person who wrote the pin is
not there. This script makes the same check against the tree, before anything runs.

For every pin it resolves the body from the last CREATE FUNCTION of that name and arity
in a migration that runs before the pinning one - including the series' own files, so a
pin against a sibling migration's function resolves instead of being skipped - and then:

  * body not patched anywhere before this pin: compares md5 and length;
  * body patched by an earlier migration, or defined by the pinning file itself: cannot
    hash the result statically, because pg_get_functiondef does not round-trip file text,
    so it checks the pinning file's own replace() anchors against the resolved body. A
    missing anchor is the same defect one layer down: the rewrite raises at apply time.

It fails closed. A pinned function the tree does not define is a failure, not a skip,
because "not found" is how a guard goes blind.

Usage:
  tool/check_pinned_bodies.py [--migrations-dir supabase/migrations] [--quiet] [--self-test]

Exit status: 0 when every pin resolves and matches or has its anchors present, 1 otherwise.
"""

import argparse
import hashlib
import os
import re
import sys
import tempfile

DEF = re.compile(r'CREATE (?:OR REPLACE )?FUNCTION public\.([A-Za-z_][A-Za-z_0-9]*)\s*\(')
SITE = re.compile(r"to_regprocedure\('public\.([A-Za-z_][A-Za-z_0-9]*)\(([^)]*)\)'\)")
# Every md5 comparison in a file is a pin site, whichever variable it hashes and whether it
# compares with <> or = . The parser below recognises one shape; this counts the shape that
# are actually there, so a file with more sites than rows cannot read as full coverage.
MDSITE = re.compile(r"md5\s*\(\s*[A-Za-z_][A-Za-z_0-9]*\s*\)\s*(?:<>|!=|=)\s*'[0-9a-f]{32}'")

PIN = re.compile(r"md5\(v_src\)\s*<>\s*'([0-9a-f]{32})'\s*OR\s*length\(v_src\)\s*<>\s*(\d+)")
PATCH = re.compile(r"replace\(\s*v_def\s*,\s*\$o\$(.*?)\$o\$\s*,\s*\$n\$(.*?)\$n\$\s*\)", re.S)


def number(filename):
    m = re.match(r'(\d+)_', filename)
    return int(m.group(1)) if m else -1


def arg_count(argtext):
    if not argtext.strip():
        return 0
    depth = 0
    n = 1
    for ch in argtext:
        if ch in '([':
            depth += 1
        elif ch in ')]':
            depth -= 1
        elif ch == ',' and depth == 0:
            n += 1
    return n


def definitions(text):
    out = []
    for m in DEF.finditer(text):
        i = m.end()
        depth = 1
        j = i
        while j < len(text) and depth:
            if text[j] == '(':
                depth += 1
            elif text[j] == ')':
                depth -= 1
            j += 1
        arity = arg_count(text[i:j - 1])
        tag = re.search(r'\nAS \$([A-Za-z_]*)\$', text[j:j + 400])
        if not tag:
            continue
        start = j + tag.end()
        end = text.find('$%s$;' % tag.group(1), start)
        if end == -1:
            end = text.find('$%s$' % tag.group(1), start)
        if end == -1:
            continue
        out.append((m.group(1), arity, text[start:end], m.start()))
    return out


def load(directory):
    files = []
    for name in sorted(os.listdir(directory)):
        if not name.endswith('.sql'):
            continue
        with open(os.path.join(directory, name), encoding='utf-8', errors='ignore') as fh:
            text = fh.read()
        files.append({'name': name, 'number': number(name), 'text': text,
                      'defs': definitions(text)})
    files.sort(key=lambda f: (f['number'], f['name']))
    return files


def pins_in(f):
    """(name, arity, md5, length, own_anchors, offset) for every pin in one file."""
    sites = [(m.group(1), m.group(2), m.start()) for m in SITE.finditer(f['text'])]
    sites.append(('__end__', '', len(f['text'])))
    out = []
    for k in range(len(sites) - 1):
        name, args, pos = sites[k]
        block = f['text'][pos:sites[k + 1][2]]
        pin = PIN.search(block)
        if not pin:
            continue
        out.append((name, arg_count(args), pin.group(1), int(pin.group(2)),
                    [old for old, _new in PATCH.findall(block)], pos))
    return out


def resolve(files, name, arity, pin_file, pin_offset):
    found = None
    for f in files:
        if f['number'] > pin_file['number']:
            break
        for dname, darity, body, offset in f['defs']:
            if dname != name or darity != arity:
                continue
            if f['name'] == pin_file['name'] and offset >= pin_offset:
                continue
            found = (f['name'], body)
    return found


def patched_before(files, name, arity, pin_file, pin_offset):
    """Was this body rewritten by any replace() that runs before the pin?"""
    for f in files:
        if f['number'] > pin_file['number']:
            break
        for pname, parity, _md5, _len, anchors, pos in pins_in(f):
            if pname != name or parity != arity or not anchors:
                continue
            if f['name'] == pin_file['name'] and pos >= pin_offset:
                continue
            return True
    return False


def check(directory):
    """(rows, lines, failures) for one migrations directory."""
    files = load(directory)
    failures = []
    lines = []
    rows = 0
    for f in files:
        file_pins = pins_in(f)
        present = len(MDSITE.findall(f['text']))
        if present:
            lines.append('%-42s %-28s %-8s %s' % (
                f['name'], '-', 'COVER',
                'pins present %d, rows produced %d' % (present, len(file_pins))))
            if len(file_pins) < present:
                failures.append((f['name'], 'coverage',
                                 '%d md5 comparison(s) in this file, only %d produced a row: %d pin site(s) '
                                 'are in a shape this parser does not read, so they are neither checked nor '
                                 'reported' % (present, len(file_pins), present - len(file_pins))))
        for name, arity, want_md5, want_len, own_anchors, offset in file_pins:
            rows += 1
            label = '%s/%d' % (name, arity)
            resolved = resolve(files, name, arity, f, offset)
            if resolved is None:
                lines.append('%-42s %-28s %-8s %s' % (f['name'], label, 'MISSING',
                                                       'nothing below it defines this body'))
                failures.append((f['name'], label,
                                 'no migration that runs before this pin defines it - the pin points at a body the tree does not have'))
                continue

            source, body = resolved
            self_defined = any(d[0] == name and d[1] == arity and d[3] < offset for d in f['defs'])
            if patched_before(files, name, arity, f, offset) or self_defined:
                missing = [a for a in own_anchors if a not in body]
                lines.append('%-42s %-28s %-8s %s' % (
                    f['name'], label, 'PATCHED' if not missing else 'NOANCHOR',
                    'body from %s, %d own anchor(s), hash not statically derivable'
                    % (source, len(own_anchors))))
                if missing:
                    failures.append((f['name'], label,
                                     'a rewrite targets text the body from %s does not contain: %r'
                                     % (source, missing[0].strip().splitlines()[0][:90])))
                continue

            got_md5 = hashlib.md5(body.encode()).hexdigest()
            ok = got_md5 == want_md5 and len(body) == want_len
            lines.append('%-42s %-28s %-8s %s' % (
                f['name'], label, 'ok' if ok else 'STALE',
                '%s/%d from %s' % (got_md5, len(body), source)))
            if not ok:
                note = ''
                missing = [a for a in own_anchors if a not in body]
                if missing:
                    note = '; and a rewrite targets text that body does not contain: %r' % (
                        missing[0].strip().splitlines()[0][:90])
                failures.append((f['name'], label,
                                 'pin says %s/%d, tree supplies %s/%d from %s%s'
                                 % (want_md5, want_len, got_md5, len(body), source, note)))
            else:
                missing = [a for a in own_anchors if a not in body]
                if missing:
                    failures.append((f['name'], label,
                                     'pin matches but a rewrite targets text the body does not contain: %r'
                                     % missing[0].strip().splitlines()[0][:90]))
    return rows, lines, failures


def self_test():
    """Four cases, each in its own directory: match, stale pin, missing function, lost anchor."""
    cases = []

    def make(files):
        d = tempfile.mkdtemp()
        for name, text in files.items():
            with open(os.path.join(d, name), 'w', encoding='utf-8') as fh:
                fh.write(text)
        return d

    body = "\nBEGIN\n  RETURN 1;\nEND;\n"
    md5 = hashlib.md5(body.encode()).hexdigest()
    n = len(body)
    define = ("CREATE OR REPLACE FUNCTION public.f() RETURNS int LANGUAGE plpgsql\nAS $function$"
              + body + "$function$;\n")
    pin = ("DO $$ DECLARE v_oid oid := to_regprocedure('public.f()'); v_src text;\n"
           "BEGIN\n  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;\n"
           "  IF md5(v_src) <> '%s' OR length(v_src) <> %d THEN\n"
           "    RAISE EXCEPTION 'stale';\n  END IF;\nEND $$;\n")

    cases.append(('match', {'001_def.sql': define, '002_pin.sql': pin % (md5, n)}, 0))
    cases.append(('stale', {'001_def.sql': define,
                            '002_pin.sql': pin % ('0' * 32, n)}, 1))
    cases.append(('missing', {'002_pin.sql': pin % (md5, n)}, 1))
    anchor_pin = ("DO $$ DECLARE v_oid oid := to_regprocedure('public.f()'); v_src text; v_def text;\n"
                  "BEGIN\n  SELECT prosrc INTO v_src FROM pg_proc WHERE oid = v_oid;\n"
                  "  IF md5(v_src) <> '%s' OR length(v_src) <> %d THEN\n    RAISE EXCEPTION 'stale';\n  END IF;\n"
                  "  v_def := pg_get_functiondef(v_oid);\n"
                  "  v_def := replace(v_def, $o$  RETURN 1;$o$, $n$  RETURN 2;$n$);\n"
                  "  EXECUTE v_def;\nEND $$;\n")
    cases.append(('anchor present', {'001_def.sql': define, '002_pin.sql': anchor_pin % (md5, n)}, 0))
    lost = anchor_pin.replace('RETURN 1;', 'RETURN 99;')
    cases.append(('anchor lost', {'001_def.sql': define, '002_pin.sql': lost % (md5, n)}, 1))

    bad = 0
    for label, files, want in cases:
        d = make(files)
        _rows, _lines, failures = check(d)
        got = 1 if failures else 0
        print('%-16s exit %d (want %d) %s' % (label, got, want, 'ok' if got == want else 'WRONG'))
        if got != want:
            bad += 1
    print('self-test: %s' % ('ok' if not bad else '%d case(s) wrong' % bad))
    return 1 if bad else 0


def main():
    ap = argparse.ArgumentParser(
        description='Check every body pin in supabase/migrations against the bodies the tree supplies.',
        epilog='LIMITATION, read before trusting a green: this resolves a pin against the tree, and a '
               'migration applies against the chain. They are not the same object. Where the two '
               'disagree the chain is the authority - _pos_void_core is the known case, where the tree '
               'resolves to a body matching the pin and the chain supplies ff0ca9cb/3229 instead. This '
               'is a fast approximation of the chain, not a replacement for it. A chain cannot be built '
               'on this machine at all: 000_baseline.sql dies at line 19 on CREATE EXTENSION postgis, '
               'which is why the approximation exists.')
    ap.add_argument('--migrations-dir', default='supabase/migrations')
    ap.add_argument('--quiet', action='store_true', help='only print problems')
    ap.add_argument('--self-test', action='store_true', help='prove the checker on fixtures, then exit')
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    rows, lines, failures = check(args.migrations_dir)
    for line in lines:
        if args.quiet and ' ok ' in line:
            continue
        print(line)
    print('')
    print('%d pin(s) checked in %s' % (rows, args.migrations_dir))
    if failures:
        print('%d problem(s):' % len(failures))
        for fname, label, why in failures:
            print('  %s pins %s: %s' % (fname, label, why))
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
