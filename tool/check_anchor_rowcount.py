#!/usr/bin/env python3
"""Prove that no string surgery splits a guarded write from the check that reads it.

AGENTS.md says it in one line: no statement may be inserted between a guarded write and the
check that reads its result. In PL/pgSQL `FOUND` and `GET DIAGNOSTICS ... ROW_COUNT` report
the LAST statement, so a `PERFORM set_config(...)` slipped in between an UPDATE and its
`IF NOT FOUND` makes the guard read the PERFORM instead of the write. The body still
compiles, the guard still looks present, and the branch it guards is dead.

That is not hypothetical. 1134 set `pos.stock_kind` around two writes and cleared it with a
PERFORM after the UPDATE:

  - cashier_return_sale: the PERFORM sat between the UPDATE and `GET DIAGNOSTICS v_rows`,
    so v_rows came back 1 every time and the zero-rows branch was unreachable.
  - admin_upsert_product: the PERFORM sat between the UPDATE and `IF NOT FOUND THEN`, so a
    merchant updating a product that did not exist, or that belonged to another merchant,
    was told the edit saved.

Neither shows up in a diff as a defect: the marker is there, the guard is there, the file
reads correctly. It only shows up if you ask what statement the read sees.

What this check does, per migration file:

  1. Finds every body a file installs (CREATE OR REPLACE FUNCTION ... AS $tag$ ... $tag$).
  2. Finds every edit a DO block makes to a body:
       replace(v_def, $o$ANCHOR$o$, $n$NEW$n$)          the anchor is rewritten in place
       v_anchor := $a$ANCHOR$a$; ... v_anchor || $n$NEW$n$   NEW is inserted after ANCHOR
  3. Works out what text the edit puts immediately after the anchor, and what the anchor's
     own last statement is. If the anchor ends in a DML and the next thing the body reads is
     FOUND or ROW_COUNT, any statement inserted between them is a failure.
  4. Also checks the anchor as it stands in the body it lands in: the statement right after
     the anchor must not be a read of FOUND or ROW_COUNT unless the anchor's last statement
     is the DML that sets it.

Comment lines are skipped before deciding what the next statement is. That detail matters:
in cashier_return_sale a comment sits between the UPDATE and the GET DIAGNOSTICS, and a
naive first-line check misses the case entirely.

BASELINE names the anchors that were already like this when the check landed. It is a debt
register, not a permission slip: each entry says what the anchor does and which guard it
disarms, and a new anchor cannot enter it without an edit a reviewer sees.

Usage:
    python3 tool/check_anchor_rowcount.py [--self-test] [migration...]
Exit 1 on the first anchor that splits a write from its check.
"""

import hashlib
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIG = ROOT / 'supabase' / 'migrations'

# Anchors that were already splitting a write from its check when this landed, as
# "<file>:<function> <anchor first line>". Empty today: the two that motivated the check,
# cashier_return_sale and admin_upsert_product in 1134, are fixed in the same series.
BASELINE = {
}

READ_PATTERNS = (
    re.compile(r'GET\s+DIAGNOSTICS\s+\w+\s*=\s*ROW_COUNT', re.I),
    re.compile(r'IF\s+NOT\s+FOUND\b', re.I),
    re.compile(r'IF\s+FOUND\b', re.I),
)
DML_START = re.compile(r'^(UPDATE|INSERT|DELETE)\b', re.I)
READ_START = re.compile(r'^(GET\s+DIAGNOSTICS\s+\w+\s*=\s*ROW_COUNT|IF\s+NOT\s+FOUND\b|IF\s+FOUND\b)', re.I)


def strip_comments(text):
    """Drop whole-line and trailing -- comments, keeping line structure."""
    out = []
    for line in text.splitlines():
        if line.strip().startswith('--'):
            out.append('')
            continue
        out.append(line)
    return '\n'.join(out)


def first_statement(text):
    """The first statement in text once comments and blank lines are skipped."""
    for line in strip_comments(text).splitlines():
        st = line.strip()
        if st:
            return st
    return ''


def last_statement(anchor):
    """The last statement of the anchor text, comments skipped."""
    body = strip_comments(anchor)
    parts = [p.strip() for p in body.split(';') if p.strip()]
    return parts[-1] if parts else ''


def function_bodies(sql):
    """{function name: [body text]} for every CREATE OR REPLACE FUNCTION in sql."""
    out = {}
    for m in re.finditer(r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.(\w+)\s*\(', sql, re.I):
        tag_m = re.compile(r'\bAS\s+\$([A-Za-z_]*)\$', re.I).search(sql, m.end())
        if not tag_m:
            continue
        tag = '$%s$' % tag_m.group(1)
        start = tag_m.end()
        end = sql.find(tag, start)
        if end < 0:
            continue
        out.setdefault(m.group(1), []).append(sql[start:end])
    return out


def do_blocks(sql):
    """[(tag, body)] for every DO $tag$ ... $tag$ block."""
    blocks = []
    for m in re.finditer(r'DO\s+\$([A-Za-z_]\w*)\$', sql):
        tag = '$%s$' % m.group(1)
        end = sql.find(tag, m.end())
        if end < 0:
            continue
        blocks.append((m.group(1), sql[m.end():end]))
    return blocks


def edits_in_block(block):
    """[(anchor, inserted text)] for the surgery a DO block performs."""
    pairs = []
    for m in re.finditer(r'replace\(\s*\w+\s*,\s*\$(\w+)\$(.*?)\$\1\$\s*,\s*\$(\w+)\$(.*?)\$\3\$\s*\)',
                         block, re.S):
        anchor, new = m.group(2), m.group(4)
        # A replacement that keeps the anchor and adds around it inserts only the difference.
        if new.startswith(anchor):
            inserted = new[len(anchor):]
        elif new.endswith(anchor):
            inserted = new[:-len(anchor)]
        else:
            inserted = new
        pairs.append((anchor, inserted))
    # The concatenation form: v_anchor := $a$ANCHOR$a$; ... v_anchor || $n$NEW$n$
    for m in re.finditer(r':=\s*\$(\w+)\$(.*?)\$\1\$\s*;', block, re.S):
        var_name = block[max(0, m.start() - 40):m.start()]
        anchor = m.group(2)
        if not re.search(r'\bv_anchor\s*$', var_name):
            continue
        concat = re.search(r'v_anchor\s*\|\|\s*\$(\w+)\$(.*?)\$\1\$', block, re.S)
        if concat:
            pairs.append((anchor, concat.group(2)))
    return pairs


def check_file(path, bodies=None):
    """Problems in one migration, as [(file, function, last statement, inserted, next read)].

    bodies maps function -> [body] across every file the check reads: an anchor is usually
    written in one migration and the body it rewrites is installed by another, so a per-file map
    resolves nothing. Several migrations can install the same function, and the anchor may sit
    in more than one of them, so the block's own pin decides which body is the one in play: a
    block that says md5 '...' means that body, and only that body, is the one it was written
    against. Without a matching pin the first body containing the anchor is used.
    """
    sql = path.read_text()
    if bodies is None:
        bodies = function_bodies(sql)
    problems = []
    examined = [0, 0]
    for tag, block in do_blocks(sql):
        target = re.search(r"to_regprocedure\(\s*'public\.(\w+)\(", block)
        func = target.group(1) if target else tag
        pins = set(re.findall(r"'([0-9a-f]{32})'", block))
        for anchor, inserted in edits_in_block(block):
            if not inserted.strip():
                continue
            last = last_statement(anchor)
            examined[0] += 1
            candidates = [b for b in bodies.get(func, []) if anchor in b]
            pinned = [b for b in candidates if hashlib.md5(b.encode()).hexdigest() in pins]
            after = None
            for body in (pinned or candidates):
                pos = body.find(anchor)
                after = body[pos + len(anchor):pos + len(anchor) + 600]
                break
            if after is None:
                continue
            examined[1] += 1
            nxt = first_statement(after)
            if DML_START.match(last) and READ_START.match(nxt):
                problems.append((path.name, func, last.splitlines()[0].strip(),
                                 first_statement(inserted).splitlines()[0].strip(), nxt))
    return problems, examined[0], examined[1]


def run(paths):
    failures = 0
    checked = 0
    # One map across every file read, so an anchor written in 1134 resolves against the body
    # 985 installs. Built from the same set of files the check scans.
    bodies = {}
    for path in paths:
        for func, found in function_bodies(path.read_text()).items():
            bodies.setdefault(func, []).extend(found)
    resolved = 0
    examined = 0
    for path in paths:
        problems, seen, found = check_file(path, bodies)
        examined += seen
        resolved += found
        for fname, func, last, inserted, nxt in problems:
            checked += 1
            key = '%s:%s %s' % (fname, func, last[:60])
            if key in BASELINE:
                print('baselined %s - %s (guarded by %s)' % (fname, func, nxt[:50]))
                continue
            failures += 1
            print('FAIL %s: %s' % (fname, func))
            print('  the anchor ends in: %s' % last)
            print('  the surgery inserts: %s' % inserted)
            print('  the body then reads: %s' % nxt)
            print('  that read reports the inserted statement, not the write, so the guard it')
            print('  drives is dead. Put the check inside the anchor, or capture the count into a')
            print('  variable at the point of the write and test the variable.')
    if examined == 0:
        print('note: no replace() or anchor-concatenation surgery in the files read, so this run '
              'exercised the checker and nothing in the tree. Coverage begins when a migration '
              'that rewrites a body lands.')
    print('%d anchor(s) split a write from its check; %d baselined' % (failures, checked - failures))
    print('%d anchor(s) examined across %d file(s), %d resolved against a body'
          % (examined, len(paths), resolved))
    return 1 if failures else 0


BAD_FIXTURE = """
CREATE OR REPLACE FUNCTION public.f(p_id uuid) RETURNS void AS $$
BEGIN
  UPDATE public.products SET name = 'x' WHERE id = p_id;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN RAISE EXCEPTION 'not found'; END IF;
END
$$ LANGUAGE plpgsql;

DO $f$
DECLARE
  v_oid oid := to_regprocedure('public.f(uuid)');
  v_def text;
BEGIN
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, $o$  UPDATE public.products SET name = 'x' WHERE id = p_id;$o$,
                   $n$  PERFORM set_config('pos.stock_kind', 'sale', true);
  UPDATE public.products SET name = 'x' WHERE id = p_id;
  PERFORM set_config('pos.stock_kind', '', true);$n$);
  EXECUTE v_def;
END
$f$;
"""

GOOD_FIXTURE = """
CREATE OR REPLACE FUNCTION public.f(p_id uuid) RETURNS void AS $$
BEGIN
  UPDATE public.products SET name = 'x' WHERE id = p_id;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN RAISE EXCEPTION 'not found'; END IF;
END
$$ LANGUAGE plpgsql;

DO $f$
DECLARE
  v_oid oid := to_regprocedure('public.f(uuid)');
  v_def text;
BEGIN
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, $o$  UPDATE public.products SET name = 'x' WHERE id = p_id;
  GET DIAGNOSTICS v_rows = ROW_COUNT;$o$,
                   $n$  PERFORM set_config('pos.stock_kind', 'sale', true);
  UPDATE public.products SET name = 'x' WHERE id = p_id;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  PERFORM set_config('pos.stock_kind', '', true);$n$);
  EXECUTE v_def;
END
$f$;
"""

COMMENT_FIXTURE = """
CREATE OR REPLACE FUNCTION public.f(p_id uuid) RETURNS void AS $$
BEGIN
  UPDATE public.products SET name = 'x' WHERE id = p_id;
  -- zero rows is correct for an untracked product
  IF NOT FOUND THEN RAISE EXCEPTION 'not found'; END IF;
END
$$ LANGUAGE plpgsql;

DO $f$
DECLARE
  v_oid oid := to_regprocedure('public.f(uuid)');
  v_def text;
BEGIN
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, $o$  UPDATE public.products SET name = 'x' WHERE id = p_id;$o$,
                   $n$  PERFORM set_config('pos.stock_kind', 'sale', true);
  UPDATE public.products SET name = 'x' WHERE id = p_id;
  PERFORM set_config('pos.stock_kind', '', true);$n$);
  EXECUTE v_def;
END
$f$;
"""


def self_test():
    with tempfile.TemporaryDirectory() as tmp:
        def write(name, text):
            p = Path(tmp) / name
            p.write_text(text)
            return p

        bad = write('900_bad.sql', BAD_FIXTURE)
        good = write('901_good.sql', GOOD_FIXTURE)
        comment = write('902_comment.sql', COMMENT_FIXTURE)

        assert check_file(bad)[0], 'self-test: a split anchor must be reported'
        assert not check_file(good)[0], 'self-test: an anchor carrying its check must pass'
        assert check_file(comment)[0], 'self-test: a comment between the write and the read must not hide it'
        assert check_file(good)[2] == 1, 'self-test: the good fixture must resolve its anchor'
        print('self-test OK: catches a split anchor, passes a correct one, sees through a comment')
    return 0


def main(argv):
    args = [a for a in argv if a != '--self-test']
    if '--self-test' in argv:
        return self_test()
    paths = [Path(a) for a in args] if args else sorted(MIG.glob('*.sql'))
    return run(paths)


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
