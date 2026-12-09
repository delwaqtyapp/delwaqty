#!/usr/bin/env python3
"""Fail when a changed migration makes an existing call's arity ambiguous.

The class this covers, measured on 9 December: a migration replaced
`captain_report_customer_refused(uuid, text DEFAULT NULL)` with a three-argument
form whose extra arguments also defaulted. Every one-argument call in the test
suite then matched two overloads and Postgres answered "function ... is not
unique" at parse time - the whole file stopped, not one assertion. A grep and a
set comparison would have caught it before the branch was pushed.

It is deliberately narrow. It reads CREATE FUNCTION signatures out of the
migrations and call arity out of supabase/tests, and it reports only the
ambiguities that a diff introduces. It says nothing about behaviour: a changed
body with an unchanged signature is invisible to it, and a function reached only
through a wrapper whose test names neither is invisible too.

    tool/check_function_arity.py --self-test
    tool/check_function_arity.py --base <git ref>

The full pgTAP suite stays the gate on master and on merges. This is a floor on
every pull request push, and its own output says so.
"""

import argparse
import os
import re
import subprocess
import sys

MIGRATIONS = 'supabase/migrations'
TESTS = 'supabase/tests'

LIMIT = ("floor, not a gate: this compares signatures and call arity only. A changed body under an "
         "unchanged signature, or a function reached through a wrapper the tests do not name, is "
         "invisible here. The full pgTAP suite is the gate on master and on merges.")


class Signature:
    def __init__(self, name, params, path, line):
        self.name = name
        self.params = params          # list of (type_text, has_default)
        self.path = path
        self.line = line

    @property
    def min_args(self):
        return sum(1 for _t, d in self.params if not d)

    @property
    def max_args(self):
        return len(self.params)

    def arity_text(self):
        return '%d..%d' % (self.min_args, self.max_args)

    def describe(self):
        return '%s(%d..%d args) at %s:%d' % (self.name, self.min_args, self.max_args, self.path, self.line)


def strip_comments(sql):
    out = []
    i = 0
    n = len(sql)
    while i < n:
        c = sql[i]
        if c == '-' and sql.startswith('--', i):
            j = sql.find('\n', i)
            i = n if j < 0 else j
            continue
        if c == '/' and sql.startswith('/*', i):
            j = sql.find('*/', i + 2)
            i = n if j < 0 else j + 2
            continue
        if c == "'":
            j = i + 1
            while j < n:
                if sql[j] == "'" and not sql.startswith("''", j):
                    break
                if sql.startswith("''", j):
                    j += 1
                j += 1
            out.append(sql[i:j + 1])
            i = j + 1
            continue
        if c == '"':
            j = sql.find('"', i + 1)
            j = n if j < 0 else j + 1
            out.append(sql[i:j])
            i = j
            continue
        out.append(c)
        i += 1
    return ''.join(out)


def split_top_level(text, sep=','):
    parts, depth, cur, i = [], 0, [], 0
    in_str = False
    while i < len(text):
        c = text[i]
        if in_str:
            if c == "'" and text.startswith("''", i):
                cur.append("''")
                i += 2
                continue
            if c == "'":
                in_str = False
            cur.append(c)
            i += 1
            continue
        if c == "'":
            in_str = True
            cur.append(c)
            i += 1
            continue
        if c in '([':
            depth += 1
        elif c in ')]':
            depth -= 1
        if c == sep and depth == 0:
            parts.append(''.join(cur))
            cur = []
            i += 1
            continue
        cur.append(c)
        i += 1
    if ''.join(cur).strip():
        parts.append(''.join(cur))
    return parts


FUNC_RE = re.compile(r'create\s+(?:or\s+replace\s+)?function\s+((?:"?[A-Za-z_][\w$]*"?\.)?"?[A-Za-z_][\w$]*"?)\s*\(', re.I)


def line_of(sql, pos):
    return sql.count('\n', 0, pos) + 1


def parse_signatures(sql, path='<sql>'):
    sql = strip_comments(sql)
    out = []
    for m in FUNC_RE.finditer(sql):
        raw = m.group(1)
        name = raw.split('.')[-1].strip('"').lower()
        start = m.end()
        depth, i = 1, start
        while i < len(sql) and depth:
            if sql[i] == '(':
                depth += 1
            elif sql[i] == ')':
                depth -= 1
            i += 1
        inner = sql[start:i - 1]
        params = []
        for piece in split_top_level(inner):
            p = piece.strip()
            if not p:
                continue
            if re.match(r'^(in|out|inout|variadic)\b', p, re.I) and re.match(r'^(out)\b', p, re.I):
                continue
            has_default = bool(re.search(r'\bdefault\b|=', p, re.I))
            p = re.sub(r'^(in|inout|variadic)\s+', '', p, flags=re.I)
            p = re.split(r'\bdefault\b|=', p, maxsplit=1, flags=re.I)[0].strip()
            type_text = ' '.join(p.split()[1:]).lower() if len(p.split()) > 1 else p.lower()
            params.append((type_text, has_default))
        out.append(Signature(name, params, path, line_of(sql, m.start())))
    return out


CALL_RE = re.compile(r'(?<![\w$])([A-Za-z_][\w$]*)\s*\(')


def blank_strings(sql):
    """Replace the inside of every single-quoted literal with spaces, keeping line numbers."""
    out = []
    i, n = 0, len(sql)
    while i < n:
        c = sql[i]
        if c != "'":
            out.append(c)
            i += 1
            continue
        out.append("'")
        i += 1
        while i < n:
            if sql[i] == "'" and not sql.startswith("''", i):
                out.append("'")
                i += 1
                break
            if sql.startswith("''", i):
                out.append('  ')
                i += 2
                continue
            out.append('\n' if sql[i] == '\n' else ' ')
            i += 1
    return ''.join(out)


def parse_calls(sql):
    """(name, argc, line) for every call-shaped identifier, strings and comments excluded."""
    clean = blank_strings(strip_comments(sql))
    calls = []
    for m in CALL_RE.finditer(clean):
        name = m.group(1).lower()
        if name in {'if', 'while', 'for', 'case', 'when', 'and', 'or', 'not', 'in', 'values',
                    'select', 'from', 'where', 'return', 'returns', 'function', 'create',
                    'alter', 'on', 'using', 'language', 'as', 'then', 'else', 'end'}:
            continue
        start = m.end()
        depth, i = 1, start
        while i < len(clean) and depth:
            if clean[i] == '(':
                depth += 1
            elif clean[i] == ')':
                depth -= 1
            i += 1
        inner = clean[start:i - 1]
        if not inner.strip():
            argc = 0
        else:
            argc = len(split_top_level(inner))
        calls.append((name, argc, line_of(clean, m.start())))
    return calls


def ambiguities(signatures, calls):
    # Two CREATE OR REPLACE statements with the same parameter types are the same function, not two
    # overloads: 849 and 1234 both define captain_report_customer_refused(uuid, text) and that is one
    # function, which the first version of this check counted as a pre-existing ambiguity and then
    # filtered away as "not new". Identity is the parameter type list, nothing else.
    by_name = {}
    for s in signatures:
        by_name.setdefault(s.name, {})[tuple(t for t, _d in s.params)] = s
    found = []
    for name, argc, line in calls:
        sigs = list(by_name.get(name, {}).values())
        matching = [s for s in sigs if s.min_args <= argc <= s.max_args]
        if len(matching) > 1:
            found.append((name, argc, line, matching))
    return found


def load_tree(root, base=None):
    def read(path):
        if base:
            r = subprocess.run(['git', '-C', root, 'show', '%s:%s' % (base, path)],
                               capture_output=True, text=True)
            return r.stdout if r.returncode == 0 else ''
        p = os.path.join(root, path)
        if not os.path.exists(p):
            return ''
        with open(p, encoding='utf-8', errors='replace') as fh:
            return fh.read()

    def listing(directory):
        if base:
            r = subprocess.run(['git', '-C', root, 'ls-tree', '-r', '--name-only', base, '--', directory],
                               capture_output=True, text=True)
            return [p for p in r.stdout.split() if p.endswith('.sql')]
        p = os.path.join(root, directory)
        if not os.path.isdir(p):
            return []
        return sorted(os.path.join(directory, f) for f in os.listdir(p) if f.endswith('.sql'))

    sigs, calls = [], []
    for path in sorted(listing(MIGRATIONS)):
        sigs.extend(parse_signatures(read(path), path))
    for path in sorted(listing(TESTS)):
        for name, argc, line in parse_calls(read(path)):
            calls.append((name, argc, line, path))
    return sigs, calls


def report(found, sigs, label):
    out = []
    for name, argc, line, matching in found:
        where = next((c[3] for c in CALLS_FOR.get((name, argc, line), [])), '')
        out.append('AMBIGUOUS CALL: %s with %d argument(s) at %s:%d matches %d overloads: %s' % (
            name, argc, where, line, len(matching), '; '.join(s.describe() for s in matching)))
    return out


CALLS_FOR = {}


def check(root, base):
    global CALLS_FOR
    sigs, calls = load_tree(root, None)
    CALLS_FOR = {}
    for name, argc, line, path in calls:
        CALLS_FOR.setdefault((name, argc, line), []).append((name, argc, line, path))
    head = ambiguities(sigs, [(n, a, l) for n, a, l, _p in calls])
    base_sigs, base_calls = load_tree(root, base) if base else ([], [])
    before = set()
    if base:
        for name, argc, line, matching in ambiguities(base_sigs, [(n, a, l) for n, a, l, _p in base_calls]):
            before.add((name, argc))
    new = [f for f in head if (f[0], f[1]) not in before]
    lines = []
    for name, argc, line, matching in new:
        path = next((c[3] for c in CALLS_FOR.get((name, argc, line), [])), '<call>')
        lines.append('AMBIGUOUS CALL: %s with %d argument(s) at %s:%d matches %d overloads: %s' % (
            name, argc, path, line, len(matching), '; '.join(s.describe() for s in matching)))
    return new, lines


SELF_TEST_MIGRATIONS = {
    'a.sql': """
create or replace function public.captain_report_customer_refused(p_order uuid, p_note text default null)
returns jsonb language plpgsql as $$ begin return '{}'::jsonb; end $$;
""",
    'b.sql': """
-- a second overload that also covers one argument
create or replace function public.captain_report_customer_refused(
  p_order uuid,
  p_note text default null,
  p_fee_collected text default null
) returns jsonb language plpgsql as $$ begin return '{}'::jsonb; end $$;
""",
    'c.sql': """
create or replace function public.wallet_topup(p_amount numeric, p_ref text)
returns jsonb language plpgsql as $$ begin return '{}'::jsonb; end $$;
create or replace function public.wallet_topup(p_amount numeric, p_ref text, p_note text)
returns jsonb language plpgsql as $$ begin return '{}'::jsonb; end $$;
""",
}

SELF_TEST_TESTS = {
    't.sql': """
select public.captain_report_customer_refused('11111111-1111-1111-1111-111111111111');
select public.captain_report_customer_refused('11111111-1111-1111-1111-111111111111', 'note');
-- a call in a comment must not count: select public.captain_report_customer_refused(x);
select public.wallet_topup(10, 'r');
select public.wallet_topup(10, 'r', 'n');
select 'captain_report_customer_refused(1)'::text;
""",
}


def self_test():
    passed = failed = 0

    def case(name, ok, detail=''):
        nonlocal passed, failed
        if ok:
            passed += 1
            print('PASS  %s' % name)
        else:
            failed += 1
            print('FAIL  %s %s' % (name, detail))

    sigs = []
    for path, sql in SELF_TEST_MIGRATIONS.items():
        sigs.extend(parse_signatures(sql, path))
    names = sorted({s.name for s in sigs})
    case('two signatures parsed for the refusal function', names.count('captain_report_customer_refused') == 1 and
         sum(1 for s in sigs if s.name == 'captain_report_customer_refused') == 2,
         str([s.describe() for s in sigs]))
    calls = parse_calls(SELF_TEST_TESTS['t.sql'])
    arities = [(n, a) for n, a, _l in calls if n == 'captain_report_customer_refused']
    case('one-argument and two-argument calls are both read', (('captain_report_customer_refused', 1) in arities and
                                                               ('captain_report_customer_refused', 2) in arities), str(arities))
    case('a call inside a comment is not read', ('captain_report_customer_refused', 1) in arities and
         len([a for a in arities if a[1] == 1]) == 1, str(arities))
    case('a call inside a string literal is not read', not any(n == 'captain_report_customer_refused' and a == 1
                                                               for n, a in [(n, a) for n, a, _ in calls][2:]), str(arities))
    found = ambiguities(sigs, [(n, a, l) for n, a, l in calls])
    got = {(n, a) for n, a, _l, _m in found}
    case('the one-argument call is ambiguous after the third parameter is added',
         ('captain_report_customer_refused', 1) in got, str(sorted(got)))
    case('the two-argument call is ambiguous too', ('captain_report_customer_refused', 2) in got, str(sorted(got)))
    case('a call whose arity only one overload covers is not ambiguous',
         ('wallet_topup', 3) not in got, str(sorted(got)))

    dup = parse_signatures(SELF_TEST_MIGRATIONS['a.sql'], 'a.sql') + parse_signatures(SELF_TEST_MIGRATIONS['a.sql'], 'copy.sql')
    case('the same signature in two files is one overload, not two',
         ambiguities(dup, parse_calls("select public.captain_report_customer_refused('x');")) == [],
         'duplicate definition counted as an overload')

    # the diff scope: an ambiguity that exists in the base as well is not new
    base_sigs = parse_signatures(SELF_TEST_MIGRATIONS['a.sql'], 'a.sql')
    base_found = ambiguities(base_sigs, [(n, a, l) for n, a, l in calls])
    case('with only the base signature there is no ambiguity',
         not any(n == 'captain_report_customer_refused' for n, _a, _l, _m in base_found), str(base_found))

    # and the guard has to be able to pass: one signature, one arity, no finding
    clean_sigs = parse_signatures("create function public.only_one(p_a int) returns int language sql as $$ select 1 $$;", 'x.sql')
    clean_calls = parse_calls("select public.only_one(1);")
    case('a single signature cannot be ambiguous', ambiguities(clean_sigs, clean_calls) == [], 'unexpected finding')

    print('\nself-test: %d passed, %d failed' % (passed, failed))
    return 0 if failed == 0 else 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--base', help='git ref to compare against; only ambiguities the diff introduces fail')
    ap.add_argument('--root', default='.')
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    new, lines = check(args.root, args.base)
    # Coverage before the verdict, and on both paths. A check that prints its own blind spot but not
    # what it read invites the reader to assume the coverage, which is the same defect as a green
    # that cannot see the thing it is named after.
    read_migrations = len([p for p in os.listdir(os.path.join(args.root, MIGRATIONS))
                           if p.endswith('.sql')]) if os.path.isdir(os.path.join(args.root, MIGRATIONS)) else 0
    read_tests = len([p for p in os.listdir(os.path.join(args.root, TESTS))
                      if p.endswith('.sql')]) if os.path.isdir(os.path.join(args.root, TESTS)) else 0
    print('read %d migration file(s) and %d test file(s) at this tree%s' % (
        read_migrations, read_tests, ', compared against %s' % args.base if args.base else ''))
    print(LIMIT)
    if not lines:
        print('\nno new ambiguous call')
        return 0
    for line in lines:
        print('\n' + line)
    print('\nREFUSED: %d call site(s) match more than one overload after this change. Postgres answers '
          '"function is not unique" at parse time and the whole file stops.' % len(lines))
    return 1


if __name__ == '__main__':
    sys.exit(main())
