#!/usr/bin/env python3
"""A postcheck that is already satisfied by the pre-image cannot detect a no-op.

What it asks, per assertion: is the property this postcheck tests already true of the
body the migration is about to write? If it is, the postcheck passes whether the
migration did its work or did nothing at all.

Five classes per assertion, printed separately because they answer different questions:

  detects a change   the property is false of the pre-image, so the assertion can only
                     pass if the file changed the body. This is what a postcheck is for.
  own output         the property is already true, but the file emits this function or
                     patches its body with replace(), so the assertion is checking the
                     body it just wrote (1166 re-asserting the search_path it carries
                     forward is this case). Not a refusal. A function the file creates
                     outright also lands here: there is no earlier body to be satisfied by.
  satisfied before   the property is already true and the file does not touch this body
                     at all, so the assertion cannot distinguish this file doing its work
                     from this file doing nothing. This is the refusal.
  out of reach       the token, the target or the pre-image cannot be resolved. Reported
                     and never passed: a check that cannot answer must not report clean.
  precondition       the block raises when a PRIOR state is missing ("655 aborted: ...
                     apply 648 first"), which is meant to be satisfied before the file
                     runs. Not a postcheck, and not a refusal.

Every comparison is read with the polarity of the construct it sits in. ASSERT passes
when its condition is true; IF <cond> THEN RAISE passes when it is false, so the same
comparison text means opposite things in the two. A classifier that reads every
comparison as a failure condition certifies an ASSERT that was already satisfied as
one that detects a change, which is the false clean this check exists to catch.

Exit 0 when every assertion detects a change, checks the file's own output, or is a
precondition; 1 when any assertion is satisfied before its file ran, or a file's only
postcheck asserts what that file itself writes; 2 when the check could not answer.

A file with no assertion that can fail and one it could not answer is neither: it is
unresolved, and it exits 2. Saying "not one of them can fail" about an assertion the
check never read is the same false clean in a smaller place.

Known limitation, deliberate: a token that appears in the pre-image for an unrelated
reason, in a body the file does not touch, still reads as "satisfied before". The tool
cannot tell that from a real no-op. The fix is an exemption list (file, line, reason,
date) reviewed like code, not a flag on the migration - until that exists, exit 2 on
anything unresolvable is the honest answer rather than a quiet pass.

Usage:
    check_postcheck_tokens.py --tree DIR [--file PATH] [--verbose] [--discover named|all]
    check_postcheck_tokens.py --self-test

The self-test runs the fixture files this check ships with and requires the two refusal
classes to be refused. It is not a demonstration that the check is right about a real tree:
see the known limitation above, which no fixture can settle.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile

MIGRATION_RE = re.compile(r"^(\d+)_[^/]*\.sql$")

# An exemption is a false refusal this check cannot resolve: the token is in the
# pre-image for a reason that has nothing to do with the migration, in a body the
# migration does not touch. Every one is printed on every run, with its date,
# whether or not it was hit - an exemption nobody sees is a rule nobody remembers,
# and the date is what makes it expire. Reviewed like code: a new one is a diff.
EXEMPTIONS = [
    # {"file": "000_example.sql", "line": 12, "reason": "why this is a false refusal",
    #  "date": "2026-12-08"},
]


def migration_files(root):
    out = []
    d = os.path.join(root, "supabase", "migrations")
    if not os.path.isdir(d):
        return out
    for name in os.listdir(d):
        m = MIGRATION_RE.match(name)
        if m:
            out.append((int(m.group(1)), os.path.join(d, name)))
    return sorted(out)


def emitted_functions(text):
    """{function name: body text} for every CREATE [OR REPLACE] FUNCTION in the file."""
    out = {}
    for m in re.finditer(r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([A-Za-z0-9_]+)\s*\(", text, re.I):
        name = m.group(1)
        # body starts at the AS $tag$ that follows the signature
        as_m = re.compile(r"\bAS\s+(\$[A-Za-z0-9_]*\$)", re.I).search(text, m.end())
        if not as_m:
            continue
        tag = as_m.group(1)
        end = text.find(tag, as_m.end())
        if end == -1:
            continue
        out.setdefault(name, text[as_m.end():end])
    return out


def balanced(text, start):
    """text[start] == '('; return (inner, index after the closing paren)."""
    depth = 0
    i = start
    while i < len(text):
        c = text[i]
        if c == "'":
            i += 1
            while i < len(text):
                if text[i] == "'":
                    if i + 1 < len(text) and text[i + 1] == "'":
                        i += 2
                        continue
                    break
                i += 1
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return text[start + 1:i], i + 1
        i += 1
    raise ValueError("unbalanced")


def split_in(inner):
    """Split the inside of position(X IN Y) on the top-level IN."""
    depth = 0
    i = 0
    while i < len(inner):
        c = inner[i]
        if c == "'":
            i += 1
            while i < len(inner):
                if inner[i] == "'":
                    if i + 1 < len(inner) and inner[i + 1] == "'":
                        i += 2
                        continue
                    break
                i += 1
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        elif depth == 0 and inner[i:i + 3].upper() == " IN":
            return inner[:i].strip(), inner[i + 3:].strip()
        i += 1
    return None, None


def unquote(s):
    s = s.strip()
    if len(s) >= 2 and s[0] == "'" and s[-1] == "'":
        return s[1:-1].replace("''", "'")
    m = re.match(r"^\$([A-Za-z0-9_]*)\$(.*)\$\1\$$", s, re.S)
    if m:
        return m.group(2)
    return None


def loop_tables(text):
    """{alias column: [(sig, frag)]} for SELECT * FROM (VALUES ('sig','frag'), ...) AS t(a,b)."""
    out = {}
    for m in re.finditer(r"FROM\s*\(\s*VALUES", text, re.I):
        seg_start = m.end()
        close = text.find(")", seg_start)
        tail = text[seg_start:seg_start + 4000]
        rows = re.findall(r"\(\s*'([^']*)'\s*,\s*'((?:[^']|'')*)'\s*\)", tail)
        if not rows:
            continue
        alias = re.search(r"\)\s*AS\s+t\s*\(\s*([A-Za-z0-9_]+)\s*,\s*([A-Za-z0-9_]+)\s*\)", tail)
        if not alias:
            continue
        rows = [(sig, frag.replace("''", "'")) for sig, frag in rows]
        out[alias.group(2)] = rows
        out["v_" + alias.group(2)] = rows
    return out


# A body can be fetched two ways and the census has to see both, or it undercounts the
# population it claims to have examined: `SELECT prosrc INTO v` and the parenthesised
# subquery form `v := (SELECT prosrc FROM pg_proc WHERE oid = ...)`, which is what 674
# uses and what a pattern requiring INTO missed. Any SELECT of prosrc is a fetch here,
# whether or not the tool can then name the function it came from - naming is the
# attribution step's problem, and a block it cannot name is reported as out of reach
# rather than left out of the census.
FETCHES_BODY_RE = re.compile(r"pg_get_functiondef|SELECT\s+prosrc", re.I)


def postcheck_blocks(text, discover="named"):
    """DO blocks to consider, plus the census of blocks that fetch a body.

    Discovery is the literal word "postcheck" by default: a block that names
    itself. discover="all" widens it to every DO block that fetches a function
    body. The census is returned either way, because a summary that reads like a
    census of the tree when it examined a fraction of it is a lie in a small place.
    """
    blocks = []
    total = fetching = considered_fetching = 0
    for m in re.finditer(r"DO\s+(\$[A-Za-z0-9_]*\$)", text, re.I):
        tag = m.group(1)
        end = text.find(tag, m.end())
        if end == -1:
            continue
        total += 1
        seg = text[m.end():end]
        fetches = bool(FETCHES_BODY_RE.search(seg))
        if fetches:
            fetching += 1
        named = bool(re.search(r"post-?check", seg, re.I)) or "postcheck" in tag.lower()
        take = fetches if discover == "all" else named
        if take:
            blocks.append((m.end(), end, seg))
            if fetches:
                considered_fetching += 1
    return blocks, total, fetching, considered_fetching


def mask_sql(text):
    """`text` with the insides of comments and single-quoted literals blanked.

    Same length, so offsets still line up. A token like 'IF v_uid IS NOT NULL THEN'
    is a string a postcheck looks for, not the construct the comparison sits in, and
    an apostrophe in a comment ("the file's own postcheck") otherwise opens a literal
    that swallows the rest of the block. A literal with no closing quote is left
    alone rather than swallowing everything after it.
    """
    out = list(text)
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        if c == "-" and text[i:i + 2] == "--":
            while i < n and text[i] != "\n":
                out[i] = " "
                i += 1
            continue
        if c == "/" and text[i:i + 2] == "/*":
            close = text.find("*/", i + 2)
            if close == -1:
                i += 2
                continue
            while i < close + 2:
                if text[i] != "\n":
                    out[i] = " "
                i += 1
            continue
        if c == "'":
            j = i + 1
            while j < n:
                if text[j] == "'":
                    if j + 1 < n and text[j + 1] == "'":
                        j += 2
                        continue
                    break
                j += 1
            if j < n:
                for k in range(i + 1, j):
                    if text[k] != "\n":
                        out[k] = " "
                i = j + 1
                continue
            i += 1
            continue
        i += 1
    return "".join(out)


def construct_of(seg, pos):
    """The construct the comparison at `pos` sits in: "assert", "if", or "unknown".

    ASSERT and IF ... THEN RAISE have opposite truth conditions, so which one a
    comparison belongs to decides what it requires of the body. The statement it is
    in starts after the last ; THEN BEGIN LOOP or ELSE before it, and the last of
    ASSERT or IF in that statement names it. Comments and literals are blanked
    first: a token a postcheck searches for can contain the word IF or THEN, and a
    comment can contain either.
    """
    flat = mask_sql(seg)
    cut = 0
    for m in re.finditer(r";|\bTHEN\b|\bBEGIN\b|\bLOOP\b|\bELSE\b", flat[:pos], re.I):
        cut = m.end()
    head = flat[cut:pos]
    kw = None
    for m in re.finditer(r"\b(ASSERT|IF)\b", head, re.I):
        kw = m.group(1).upper()
    return {"ASSERT": "assert", "IF": "if"}.get(kw, "unknown")


def requirement(construct, op, value):
    """What the assertion requires of the body: "presence", "absence", or None.

    Inside IF <cond> THEN RAISE the comparison is the FAILURE condition: "= 0"
    fails when the token is absent, so the assertion requires its presence. Inside
    ASSERT the comparison is the condition that must HOLD, so the same "= 0"
    requires the token's absence. Reading both as failure conditions is how a
    satisfied ASSERT gets reported as one that detects a change.
    """
    if construct == "assert":
        if op == "=" and value == 0:
            return "absence"
        if op == ">" and value == 0:
            return "presence"
        return None
    if construct == "if":
        if op == "=" and value == 0:
            return "presence"
        if op in (">", ">=") and value == 0:
            return "absence"
        return None
    return None


def assertions(seg, tables, offset=0, whole=None):
    """Every position(X IN pg_get_functiondef(...)) comparison in a postcheck block."""
    out = []
    for m in re.finditer(r"position\s*\(", seg, re.I):
        try:
            inner, _ = balanced(seg, m.end() - 1)
        except ValueError:
            continue
        first, second = split_in(inner)
        if first is None:
            continue
        op_m = re.match(r"\s*(>=|<=|<>|!=|=|>|<)\s*(\d+)", seg[seg.index(inner, m.end() - 1) + len(inner) + 1:])
        if not op_m:
            continue
        op, value = op_m.group(1), int(op_m.group(2))
        target = second or ""
        fname = None
        lit = re.search(r"pg_get_functiondef\s*\(\s*'public\.([A-Za-z0-9_]+)\s*\(", target, re.I)
        if lit:
            fname = lit.group(1)
        loop_sig = "v_sig" in target or "v_def" in target
        rpos = seg.find("RAISE", m.start())
        raise_text = seg[rpos:rpos + 240] if rpos != -1 else ""
        probe = bool(re.search(r":=\s*$", seg[max(0, m.start() - 40):m.start()]))
        if_pos = seg.rfind("IF", 0, m.start())
        then_pos = seg.find("THEN", m.end()) if if_pos != -1 else -1
        cond = seg[if_pos:then_pos] if (if_pos != -1 and then_pos != -1) else ""
        cu = cond.upper()
        either_or = (len(re.findall(r"position\s*\(", cond, re.I)) >= 2
                     and " AND " in cu and " OR " not in cu)
        then_body = ""
        if then_pos != -1:
            end_if = seg.find("END IF", then_pos)
            then_body = seg[then_pos:end_if if end_if != -1 else then_pos + 400]
        idempotent = bool(re.search(r"\bRETURN\b", then_body, re.I)) and not re.search(r"RAISE\s+EXCEPTION", then_body, re.I)
        out.append({"first": first, "op": op, "value": value, "fname": fname, "raise": raise_text,
                    "construct": construct_of(seg, m.start()),
                    "probe": probe, "either_or": either_or, "idempotent": idempotent,
                    "target": second, "off": m.start(),
                    "loop_sig": loop_sig, "line": (whole[:offset + m.start()].count("\n") + 1) if whole else 0})
    return out




def block_locals(seg):
    """Values a block gives its variables: DECLARE'd literals and body fetches.

    A postcheck that asserts on v_def is asserting about whichever function the
    block last fetched into v_def, so the assertion is attributed to that
    function. A token held in a DECLARE'd text constant is resolved to its value.
    Anything still unresolved stays out of reach: this check does not guess.
    """
    consts = []
    for m in re.finditer(r"(v_[A-Za-z0-9_]+)(?:\s+(?:constant\s+)?text)?\s*:=\s*(\$([A-Za-z0-9_]*)\$(.*?)\$\3\$|'(?:[^']|'')*')",
                         seg, re.I | re.S):
        val = m.group(2)
        if val.startswith("$"):
            consts.append((m.start(), m.group(1), m.group(4)))
        else:
            consts.append((m.start(), m.group(1), val[1:-1].replace("''", "'")))
    fetches = []
    for m in re.finditer(r"(v_[A-Za-z0-9_]+)(?:\s+text)?\s*:=\s*pg_get_functiondef\s*\([^;]*?'public\.([A-Za-z0-9_]+)\s*\(", seg, re.I | re.S):
        fetches.append((m.start(), m.group(1), m.group(2)))
    for m in re.finditer(r"SELECT\s+prosrc\s+INTO\s+(v_[A-Za-z0-9_]+)\s+FROM\s+pg_proc[^;]*?public\.([A-Za-z0-9_]+)",
                         seg, re.I | re.S):
        fetches.append((m.start(), m.group(1), m.group(2)))
    for m in re.finditer(r"SELECT\s+prosrc\s+INTO\s+(v_[A-Za-z0-9_]+)\s+FROM\s+pg_proc[^;]*?proname\s*=\s*'([A-Za-z0-9_]+)'",
                         seg, re.I | re.S):
        fetches.append((m.start(), m.group(1), m.group(2)))
    # the parenthesised subquery form: v_src := (SELECT prosrc FROM pg_proc WHERE oid = ...)
    for m in re.finditer(r"(v_[A-Za-z0-9_]+)(?:\s+text)?\s*:=\s*\(\s*SELECT\s+prosrc\s+FROM\s+pg_proc[^;]*?public\.([A-Za-z0-9_]+)",
                         seg, re.I | re.S):
        fetches.append((m.start(), m.group(1), m.group(2)))
    regprocs = {}
    for m in re.finditer(r"(v_[A-Za-z0-9_]+)(?:\s+oid)?\s*:=\s*'public\.([A-Za-z0-9_]+)\s*\(", seg, re.I):
        regprocs[m.group(1)] = m.group(2)
    for m in re.finditer(r"(v_[A-Za-z0-9_]+)\s*:=\s*pg_get_functiondef\s*\(\s*(?:to_regprocedure\s*\(\s*)?(v_[A-Za-z0-9_]+)",
                         seg, re.I):
        if m.group(2) in regprocs:
            fetches.append((m.start(), m.group(1), regprocs[m.group(2)]))
    return consts, fetches

def patched_functions(text):
    """Functions whose body this file rewrites with replace(), not only re-emits.

    A file that patches a body by anchored replacement is as responsible for the
    result as one that emits it, so an assertion about a body it patched is an
    assertion about its own output. A file that only READS a body to assert on it
    is not, and that distinction is the whole point of this check.
    """
    out = set()
    for m in re.finditer(r"DO\s+(\$[A-Za-z0-9_]*\$)", text, re.I):
        tag = m.group(1)
        end = text.find(tag, m.end())
        if end == -1:
            continue
        seg = text[m.end():end]
        if "replace(" not in seg.lower():
            continue
        for f in re.finditer(r"(?:pg_get_functiondef|to_regprocedure)\s*\(\s*'public\.([A-Za-z0-9_]+)", seg, re.I):
            out.add(f.group(1))
        _consts, fetches = block_locals(seg)
        for _off, _var, fname in fetches:
            out.add(fname)
    return out

def pre_image(files, number, name):
    """Body of `name` as emitted by the highest-numbered migration below `number`."""
    for num, path in reversed(files):
        if num >= number:
            continue
        text = open(path, encoding="utf-8").read()
        if not re.search(r"FUNCTION\s+public\." + re.escape(name) + r"\s*\(", text, re.I):
            continue
        bodies = emitted_functions(text)
        if name in bodies:
            return bodies[name], path
    return None, None


def _run(argv):
    p = subprocess.run([sys.executable, os.path.abspath(__file__)] + argv,
                       capture_output=True, text=True)
    return p.returncode, (p.stdout or "") + (p.stderr or "")


def self_test():
    """The cases this check ships with, including two that must be refused.

    A self-test that only walks the clean case is a note: it passes whether the
    classifier works or reports every assertion as detecting a change. Two cases here
    require exit 1 on a fixture built to be refused, so a check that went silent fails
    its own self-test before it can report a clean run on a real tree.
    """
    here = os.path.dirname(os.path.abspath(__file__))
    tree = os.path.join(here, "fixtures", "postcheck_tokens")
    empty = tempfile.mkdtemp(prefix="postcheck-selftest-empty-")
    cases = [
        ("an ASSERT already true of the pre-image is refused",
         ["--tree", tree, "--file", "1008_assert_satisfied_before.sql", "--verbose"],
         1, ["SATISFIED BEFORE", "1008_assert_satisfied_before.sql"], None),
        ("an ASSERT on a token the file introduces is not refused",
         ["--tree", tree, "--file", "1009_assert_detects.sql", "--verbose"],
         0, [], "CANNOT FAIL"),
        ("own output beside an unanswerable assertion is unresolved, not cannot-fail",
         ["--tree", tree, "--file", "1010_own_output_and_unresolved.sql", "--verbose"],
         2, ["UNRESOLVED", "1010_own_output_and_unresolved.sql"], "CANNOT FAIL"),
        ("an unanswerable assertion alone exits 2",
         ["--tree", tree, "--file", "1006_out_of_reach.sql", "--verbose"],
         2, ["OUT OF REACH", "1006_out_of_reach.sql"], None),
        ("the fixture tree as a whole is still refused",
         ["--tree", tree, "--verbose"],
         1, ["CANNOT FAIL", "1004_nothing_can_fail.sql"], None),
        ("a tree with no migrations refuses instead of passing",
         ["--tree", empty],
         2, ["no migrations under"], None),
    ]
    failures = 0
    try:
        for label, argv, want, must, forbid in cases:
            code, out = _run(argv)
            ok = code == want
            for m in must:
                ok = ok and m in out
            if forbid and forbid in out:
                ok = False
            if ok:
                print("  ok    %s" % label)
                continue
            failures += 1
            print("  FAIL  %s: exit %d, wanted %d" % (label, code, want))
            for line in out.splitlines()[:12]:
                print("        | %s" % line)
    finally:
        shutil.rmtree(empty, ignore_errors=True)
    if failures:
        print("check_postcheck_tokens --self-test: %d of %d case(s) failed"
              % (failures, len(cases)))
        return 1
    print("check_postcheck_tokens --self-test: %d case(s), all as expected" % len(cases))
    print("check_postcheck_tokens --self-test: this shows the two refusal classes are refused on "
          "the fixtures this check ships with. It does not show that a refusal on a real tree is "
          "right: a token already in a pre-image for an unrelated reason still reads as "
          "satisfied before, and the fix for that is the exemption list, not a flag here.")
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tree", help="repository tree to read migrations from")
    ap.add_argument("--file")
    ap.add_argument("--verbose", action="store_true")
    ap.add_argument("--discover", choices=("named", "all"), default="named",
                    help="which DO blocks to consider: those naming themselves a postcheck "
                         "(default), or every block that fetches a function body")
    ap.add_argument("--self-test", action="store_true",
                    help="run the cases this check ships with and exit")
    a = ap.parse_args()

    if a.self_test:
        return self_test()

    if not a.tree:
        print("postcheck check: refused: no --tree was given, so no migration was read",
              file=sys.stderr)
        return 2

    files = migration_files(a.tree)
    if not files:
        print("postcheck check: no migrations under %s/supabase/migrations" % a.tree, file=sys.stderr)
        return 2

    targets = [(n, p) for n, p in files if a.file is None or os.path.basename(p) == a.file]

    # A run that examined a fraction of the blocks that could hold this defect has to say so
    # before it says anything else. The census at the bottom is complete and misleading: a
    # reader who does not already know the arithmetic reads "no findings" as "clean tree".
    pre = {"blocks": 0, "fetching": 0, "considered": 0, "considered_fetching": 0}
    for _n, _p in targets:
        _b, _t, _f, _cf = postcheck_blocks(open(_p, encoding="utf-8").read(), a.discover)
        pre["blocks"] += _t
        pre["fetching"] += _f
        pre["considered"] += len(_b)
        pre["considered_fetching"] += _cf
    skipped = pre["fetching"] - pre["considered_fetching"]
    print("scope: %s discovery examined %d of the %d DO block(s) here, and %d of the %d that fetch "
          "a function body. %d block(s) that fetch a body were NOT examined%s"
          % (a.discover, pre["considered"], pre["blocks"], pre["considered_fetching"],
             pre["fetching"], skipped,
             "" if not skipped else
             " - nothing below is a statement about them; --discover all examines every one"))
    counts = {"detects a change": 0, "own output": 0, "satisfied before": 0, "out of reach": 0,
              "precondition": 0, "probe": 0, "idempotency": 0}
    refusals, unreached, notes, preconditions, cannot_fail, exempt = [], [], [], [], [], []
    unresolved_files = []
    census = {"blocks": 0, "fetching": 0, "considered": 0, "considered_fetching": 0, "unparsed": 0}

    for number, path in targets:
        text = open(path, encoding="utf-8").read()
        blocks, total_blocks, fetching_blocks, cf = postcheck_blocks(text, a.discover)
        census["blocks"] += total_blocks
        census["fetching"] += fetching_blocks
        census["considered"] += len(blocks)
        census["considered_fetching"] += cf
        if not blocks:
            continue
        tables = loop_tables(text)
        own = emitted_functions(text)
        own.update({n: 'patched-by-replace' for n in patched_functions(text)})
        snap = dict(counts)
        emit_pos = {}
        for em in re.finditer(r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+public\.([A-Za-z0-9_]+)", text, re.I):
            emit_pos.setdefault(em.group(1), em.start())
        for start, end, seg in blocks:
            block_assertions = assertions(seg, tables, start, text)
            if not block_assertions:
                census["unparsed"] += 1
                counts["out of reach"] += 1
                unreached.append((os.path.basename(path), text[:start].count("\n") + 1,
                                  "postcheck block", "no assertion parsed in this block"))
                continue
            for ass in block_assertions:
                # A block that refuses when a PRIOR state is missing is a
                # precondition: it is meant to be satisfied before the file runs.
                # Only a postcheck has to be produced by the file itself.
                if ass["probe"]:
                    counts["probe"] += 1
                    continue
                if ass["idempotent"]:
                    counts["idempotency"] += 1
                    preconditions.append((os.path.basename(path), ass["line"], ass["fname"] or "?",
                                          "idempotency: " + (unquote(ass["first"]) or ass["first"])[:50]))
                    continue
                if ass["either_or"]:
                    counts["precondition"] += 1
                    preconditions.append((os.path.basename(path), ass["line"], ass["fname"] or "?",
                                          "either/or: " + (unquote(ass["first"]) or ass["first"])[:50]))
                    continue
                if re.search(r"abort|is not the \d+ body|apply \d+ first|must be applied|"
                             r"changed since review|re-review", ass["raise"], re.I) \
                   and not re.search(r"postcheck", ass["raise"], re.I):
                    counts["precondition"] += 1
                    preconditions.append((os.path.basename(path), ass["line"], ass["fname"] or "?",
                                          (unquote(ass["first"]) or ass["first"])[:60]))
                    continue
                consts, fetches = block_locals(seg)
                # v_def is the loop variable only when the block really loops over
                # a VALUES table; otherwise it is just the body fetched above.
                ass["loop_sig"] = bool(ass["loop_sig"] and tables.get("v_frag"))
                token = unquote(ass["first"])
                if token is None:
                    cands = [c for c in consts if c[0] < ass["off"] and c[1] == ass["first"].strip()]
                    if cands:
                        token = cands[-1][2]
                if ass["fname"] is None and not ass["loop_sig"]:
                    tgt = (ass["target"] or "").strip()
                    before = [f for f in fetches if f[0] < ass["off"] and f[1] == tgt]
                    if before:
                        ass["fname"] = before[-1][2]
                pairs = []
                if token is not None:
                    if ass["loop_sig"]:
                        frags = tables.get("v_frag")
                        if not frags:
                            counts["out of reach"] += 1
                            unreached.append((os.path.basename(path), ass["line"], "loop table",
                                              "v_frag values list not parsed"))
                            continue
                        pairs = [(sig.split("(")[0], token) for sig, _ in frags]
                    elif ass["fname"]:
                        pairs = [(ass["fname"], token)]
                    else:
                        counts["out of reach"] += 1
                        unreached.append((os.path.basename(path), ass["line"], "?",
                                          "no function resolved for this assertion: " + token[:40]))
                        continue
                else:
                    var = ass["first"].strip()
                    frags = tables.get(var)
                    if not frags:
                        counts["out of reach"] += 1
                        unreached.append((os.path.basename(path), ass["line"], var,
                                          "loop table not parsed"))
                        continue
                    pairs = [(sig.split("(")[0], frag) for sig, frag in frags]
                for fname, tok in pairs:
                    body, src = pre_image(files, number, fname)
                    if body is None:
                        if fname in emitted_functions(text):
                            counts["own output"] += 1
                            notes.append((os.path.basename(path), ass["line"], fname, tok[:60]))
                        else:
                            counts["out of reach"] += 1
                            unreached.append((os.path.basename(path), ass["line"], fname, tok[:40]))
                        continue
                    present = tok in body
                    # Which construct the comparison sits in decides what it requires:
                    # in IF <cond> THEN RAISE the comparison is the failure condition,
                    # in ASSERT it is the condition that must hold.
                    requires = requirement(ass["construct"], ass["op"], ass["value"])
                    if requires is None:
                        counts["out of reach"] += 1
                        unreached.append((os.path.basename(path), ass["line"], fname,
                                          "unhandled comparison %s %d in %s"
                                          % (ass["op"], ass["value"], ass["construct"])))
                        continue
                    true_now = present if requires == "presence" else (not present)
                    if not true_now:
                        counts["detects a change"] += 1
                    elif fname in own:
                        emit_at = emit_pos.get(fname)
                        if emit_at is not None and (start + ass["off"]) < emit_at:
                            counts["precondition"] += 1
                            preconditions.append((os.path.basename(path), ass["line"], fname,
                                                  "guards the body it is about to replace"))
                        else:
                            counts["own output"] += 1
                            notes.append((os.path.basename(path), ass["line"], fname, tok[:60]))
                    else:
                        counts["satisfied before"] += 1
                        refusals.append((os.path.basename(path), ass["line"], fname, tok[:80], os.path.basename(src)))
        d = {k: counts[k] - snap[k] for k in counts}
        # out-of-reach assertions are not a verdict on the file: a file the check
        # cannot read must exit 2, not be told its postcheck cannot fail.
        total = d["detects a change"] + d["own output"] + d["satisfied before"]
        # A file already refused for a satisfied-before assertion is refused; saying
        # its postcheck also cannot fail adds a second name for one finding.
        if total and not d["detects a change"] and not d["satisfied before"]:
            if d["out of reach"]:
                unresolved_files.append((os.path.basename(path), total, d["out of reach"],
                                         d["own output"], d["satisfied before"]))
            else:
                cannot_fail.append((os.path.basename(path), total, d["own output"], d["satisfied before"]))

    # exemptions are applied by file and line, and printed either way
    kept = []
    for r in refusals:
        hit = [e for e in EXEMPTIONS if e["file"] == r[0] and e.get("line", r[1]) == r[1]]
        if hit:
            exempt.append((r, hit[0]))
        else:
            kept.append(r)
    refusals = kept

    for e in EXEMPTIONS:
        print("exemption         %s:%d  %s  (added %s)"
              % (e["file"], e.get("line", 0), e["reason"], e["date"]))
    for r, e in exempt:
        print("EXEMPTED          %s:%d  %s  [%s]  %s" % (r[0], r[1], r[2], r[3], e["reason"]))
    for r in cannot_fail:
        print("CANNOT FAIL       %s: %d assertion(s), not one of them can fail "
              "(own output %d, satisfied before %d)" % r)
    for r in unresolved_files:
        print("UNRESOLVED        %s: %d assertion(s), none of them can fail, and %d could "
              "not be answered (own output %d, satisfied before %d)" % r)

    for r in refusals:
        print("SATISFIED BEFORE  %s:%d  %s  [%s]  already true of the body in %s" % r)
    if a.verbose:
        for n in notes:
            print("own output       %s:%d  %s  [%s]" % n)
        for u in unreached:
            print("OUT OF REACH     %s:%d  %s  [%s]" % u)
    if a.verbose:
        for r in preconditions:
            print("precondition      %s:%d  %s  [%s]" % r)
    print("coverage: %d DO block(s) in the tree, %d fetch a body, %d considered (%s discovery), "
          "%d not considered, %d considered block(s) yielded no assertion"
          % (census["blocks"], census["fetching"], census["considered"], a.discover,
             census["fetching"] - census["considered_fetching"], census["unparsed"]))
    print("postcheck tokens: %d assertion(s) - detects a change %d, own output %d, satisfied before %d, "
          "out of reach %d, precondition %d, probe %d, idempotency %d"
          % (sum(counts.values()), counts["detects a change"], counts["own output"],
             counts["satisfied before"], counts["out of reach"], counts["precondition"],
             counts["probe"], counts["idempotency"]))
    if refusals or cannot_fail:
        return 1
    if unresolved_files or counts["out of reach"]:
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
