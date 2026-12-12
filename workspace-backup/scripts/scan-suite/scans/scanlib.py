#!/usr/bin/env python3
"""Shared helpers for the delwaqty scan suite (LESSON-013 / LESSON-015).

Patch-block dialects seen in the live migrations (all three must parse):
  * 749-style:  v_aN constant text := $q$...$q$;  /  v_rN constant text := $q$...$q$;
  * 708-style:  v_anchor constant text := $q$...$q$;  /  v_gate constant text := $q$...$q$;
  * 706-style:  v_old_<x> text := E'...';  /  v_new_<x> text := E'...';
A "patch section" is a `v_def := pg_get_functiondef('public.<func>(...)')`
assignment followed by a replace() statement and an EXECUTE. Guard blocks
(e.g. 708's DO $a0$) have no replace() and are NOT patch sections.
"""
import json
import os
import re
import subprocess
import sys

GH = ['python3', '/home/hatch/workspace/custom-connectors/custom.github/bin/gh.py']
REPO = 'delwaqtyapp/delwaqty'


def gh(path):
    r = subprocess.run(GH + ['GET', path], capture_output=True, text=True,
                       timeout=120)
    assert r.returncode == 0, f'gh {path} failed: {r.stderr[:200]}'
    return json.loads(r.stdout)


def unescape_estring(s):
    """PostgreSQL E'...' unescape — '' and \\n and \\' appear in our
    strings (same function as reanchor-611-r6/verify_anchors2.py, plus
    the \\' that 609's E-strings use for quoted SQL fragments)."""
    return s.replace("\\n", "\n").replace("\\'", "'").replace("''", "'")


def split_do_blocks(text):
    """Split SQL text into DO $tag$ ... END $tag$; blocks (tag, body)."""
    out = []
    for m in re.finditer(r'DO\s+\$(\w+)\$\n(.*?)\nEND\s+\$\1\$;', text, re.S):
        out.append((m.group(1), m.group(2)))
    return out


def collect_constants(block_body):
    """name -> text for $q$-quoted and E-quoted constant assignments."""
    consts = {}
    for m in re.finditer(
            r"(\w+)\s+constant\s+text\s*:=\s*\$q\$(.*?)\$q\$;",
            block_body, re.S):
        consts[m.group(1)] = m.group(2)
    for m in re.finditer(r"(\w+)\s+text\s*:=\s*E'(.*?)';", block_body, re.S):
        consts[m.group(1)] = unescape_estring(m.group(2))
    return consts


def parse_replace_pairs(stmt):
    """(anchor_name, replacement_name) pairs in a replace() statement,
    in left-to-right text order == application order (innermost first)."""
    return re.findall(r"([A-Za-z_]\w*)\s*,\s*([A-Za-z_]\w*)\s*\)", stmt)


def _find_sections(text):
    """Yield (func, sig, section_text) for every patch section in the SQL.

    Two dialects for the section start:
      * 749/708-style: v_def := pg_get_functiondef('public.<sig>'::regprocedure);
      * 609-style:     v_oid oid := 'public.<sig>'::regprocedure;
                       v_def text := pg_get_functiondef(v_oid);
    A section runs from its start to the next section start (or the end
    of its DO block). Guard blocks (e.g. 708's DO $a0$) have no v_def
    assignment at all and are NOT sections.
    """
    for tag, body in split_do_blocks(text):
        # constants live in the block's DECLARE (BEFORE the section
        # start), so collect them from the whole block, not the section.
        consts = collect_constants(body)
        starts = []
        for m in re.finditer(
                r"v_def\s*:=\s*pg_get_functiondef\('public\.([^']+)'::regprocedure\);",
                body):
            starts.append((m.start(), m.group(1)))
        for m in re.finditer(
                r"v_oid\s+oid\s*:=\s*'public\.([^']+)'::regprocedure;",
                body):
            starts.append((m.start(), m.group(1)))
        starts.sort()
        for k, (pos, sig) in enumerate(starts):
            end = starts[k + 1][0] if k + 1 < len(starts) else len(body)
            yield sig.split('(')[0], sig, body[pos:end], consts


def _replace_statements(section):
    """[(start, stmt)] — every `:= replace(...);` statement in the section,
    in source order. A 749-style section has ONE nested statement (many
    pairs); a 609-style section has one statement per pair."""
    return [(m.start(), m.group(1)) for m in re.finditer(
        r":=\s*(replace\(.*?\);\s*$)", section, re.S | re.M)]


def _conditionals(section):
    """[(probe, then_start, else_start, end_if_start)] for each
    `IF position('<probe>' in v_def) > 0 THEN ... ELSE ... END IF;`
    in the section. The probe is the SQL-string literal, ''-unescaped.
    Nesting is tracked so an inner IF/END IF inside a branch does not
    close the outer conditional (609 nests a length-check IF in each
    branch)."""
    out = []
    for m in re.finditer(
            r"IF\s+position\('((?:[^']|'')*)'\s+in\s+v_def\)\s*>\s*0\s+THEN",
            section):
        probe = m.group(1).replace("''", "'")
        # scan tokens after the THEN: IF/ELSE/END IF, tracking depth
        rest = section[m.end():]
        depth = 1
        else_at = None
        end_at = None
        for tm in re.finditer(r"\b(IF\b|ELSE\b|END\s+IF\s*;)", rest):
            tok = re.sub(r"\s+", " ", tm.group(1)).strip()
            if tok.startswith("IF"):
                depth += 1
            elif tok == "ELSE":
                if depth == 1 and else_at is None:
                    else_at = m.end() + tm.start()
            elif tok.startswith("END"):
                depth -= 1
                if depth == 0:
                    end_at = m.end() + tm.start()
                    break
        if else_at is not None and end_at is not None:
            out.append((probe, m.end(), else_at, end_at))
    return out


def _section_steps(section, consts):
    """[(kind, ...)] steps for a patch section, in application order:
      ('pair', anchor_text, repl_text) — unconditional replace
      ('choice', probe, then_pairs, else_pairs) — apply then_pairs if
          the probe is already in the body, else else_pairs (609's
          idempotency: the ON CONFLICT backstop is added by whichever
          branch matches the body's current state; both branches land
          the same text).
    A replace statement inside a THEN/ELSE branch becomes part of that
    branch; one outside any conditional is a plain 'pair' step.
    """
    stmts = _replace_statements(section)
    conds = _conditionals(section)

    def pairs_of(stmt):
        ps = []
        for aname, rname in parse_replace_pairs(stmt):
            if aname in consts and rname in consts:
                ps.append((consts[aname], consts[rname]))
        return ps

    # steps in source order: plain pairs at their statement position,
    # choices at their IF position.
    ordered = []
    # which statements belong to a conditional branch
    branched = set()
    for ci, (probe, t_start, e_start, end_start) in enumerate(conds):
        then_ps, else_ps = [], []
        for i, (spos, stmt) in enumerate(stmts):
            if t_start <= spos < e_start:
                then_ps.extend(pairs_of(stmt))
                branched.add(i)
            elif e_start <= spos < end_start:
                else_ps.extend(pairs_of(stmt))
                branched.add(i)
        if then_ps or else_ps:
            ordered.append((t_start, ('choice', probe, then_ps, else_ps)))
    for i, (spos, stmt) in enumerate(stmts):
        if i in branched:
            continue
        for p in pairs_of(stmt):
            ordered.append((spos, ('pair', p[0], p[1])))
    ordered.sort(key=lambda t: t[0])
    return [step for _, step in ordered]


def patch_steps(text):
    """Yield (func_name, func_sig, steps) for every patch section.
    Steps are ('pair', anchor, repl) or ('choice', probe, then_pairs,
    else_pairs) — see _section_steps. Sections with no replace() (guard
    blocks) yield nothing."""
    for func, sig, section, consts in _find_sections(text):
        steps = _section_steps(section, consts)
        if steps:
            yield func, sig, steps


def patch_sections(text):
    """Yield (func_name, func_sig, [(anchor_text, replacement_text), ...])
    for every patch section in the SQL text — the FLAT pair list (both
    branches of a conditional, in source order). For FUNCTION LISTING
    only (which functions a migration patches): do NOT apply the flat
    list of a conditional section naively — use patch_steps() for that,
    or the two branches will both land and duplicate text."""
    for func, sig, steps in patch_steps(text):
        pairs = []
        for step in steps:
            if step[0] == 'pair':
                pairs.append((step[1], step[2]))
            else:
                pairs.extend(step[2])
                pairs.extend(step[3])
        if pairs:
            yield func, sig, pairs


def extract_prosrc(text, func_sig):
    """Body between AS <tag> and <tag>; for a CREATE OR REPLACE FUNCTION
    public.<sig> definition (same as verify_anchors.py, but the dollar-quote
    tag is any tag — $function$, $$, $func$, ... — and the closing tag may
    sit on its own line: `$function$\\n;` as in 000_baseline.sql.
    The first occurrence of the SAME tag after AS terminates the body
    (PostgreSQL semantics — a nested different tag does not)."""
    m = re.search(r"CREATE OR REPLACE FUNCTION public\." + re.escape(func_sig) +
                  r".*?\nAS (\$[A-Za-z_0-9]*\$)\n", text, re.S)
    assert m, f"definition not found: {func_sig}"
    tag = m.group(1)
    start = m.end()
    end = text.find(tag, start)
    assert end != -1, f"closing tag not found for: {func_sig}"
    after = text[end + len(tag):end + len(tag) + 8]
    assert re.match(r"\s*;", after), \
        f"closing tag for {func_sig} not followed by ';': {after!r}"
    return text[start:end]


def count_occurrences(hay, needle):
    if not needle:
        return 0
    return (len(hay) - len(hay.replace(needle, ''))) // len(needle)


def mig_number(basename):
    m = re.match(r'(\d+)', basename)
    return int(m.group(1)) if m else 10 ** 9


def load_migration_cache(cache_dir):
    """[(number, basename, full_path)] for every *.sql in the cache dir,
    sorted by (number, basename).

    NOTE: the cache is keyed by basename, but migration NUMBERS are not
    unique — supabase/migrations/ and supabase/migrations_archive/ share
    numbers 2, 3, 32 and 424 (two files each). A dict keyed by number would
    silently drop one of each pair, so this returns a LIST: both files are
    processed, in (number, basename) order.
    """
    out = []
    for name in sorted(os.listdir(cache_dir)):
        if not name.endswith('.sql'):
            continue
        out.append((mig_number(name), name, os.path.join(cache_dir, name)))
    out.sort(key=lambda t: (t[0], t[1]))
    return out
