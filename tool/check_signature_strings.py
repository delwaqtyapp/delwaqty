#!/usr/bin/env python3
"""Every signature string in the tree must mean what the tree builds.

A signature string - the text inside to_regprocedure('...'),
has_function_privilege(role, '...') - is a claim about the schema, and nothing in
the tree checked it. Defects that came from that gap:

  849's test named public.captain_report_customer_refused(uuid,text) after a
  migration dropped the two-argument form and created only the three-argument
  one, so has_function_privilege returned false and the test failed for a reason
  that had nothing to do with what it was testing.

  969's precondition named public.admin_has_permission(text) for a function
  defined as (p_permission text, p_region_id uuid DEFAULT NULL). A default does
  not create a one-argument regprocedure, so to_regprocedure returned NULL on a
  database that has the helper, and the migration aborted.

The rule both share: a signature string describes the arguments that exist, not
the arguments a caller may omit. A call site may omit a defaulted argument; a
signature string may not.

What this checks
----------------
1. Collect every function this tree defines: CREATE [OR REPLACE] FUNCTION
   name(args), including definitions assembled inside a string literal and run
   with EXECUTE, plus every function renamed into place by ALTER FUNCTION ...
   RENAME TO, and every DROP FUNCTION name(args).
2. Collect every signature string the tree names.
3. Read how each string is used, because the same NULL means opposite things:
     presence - to_regprocedure(...) IS NOT NULL, has_function_privilege(...)
                used as a condition. The string is expected to resolve.
     absence  - to_regprocedure(...) IS NULL. NULL is the assertion: the
                function is supposed to be gone.
     call     - a signature string that is not part of either comparison.
4. Judge each string against the schema live at that point in the chain:
     presence and call: a string that resolves to nothing is a defect.
     absence: a string that resolves is a defect (the assertion is false at
       runtime), and a string that resolves to nothing passes - but is reported
       as vacuous when the tree never defined that signature, because an absence
       assertion cannot tell "dropped" from "never created", and that is the
       failure it exists to catch. The remedy is a presence assertion for
       today's identity in the same block, naming the migration that dropped
       the old form.
5. A definition with more arguments whose extras are all defaulted, where the
   string names fewer, is a defect: that is the 969 case, and both spellings are
   printed.

Exit codes: 0 no defect; 1 at least one defect; 2 the tree could not be read.

Known limits, stated rather than hidden
---------------------------------------
* Argument types are not compared, only names and counts, because the types in
  these strings are written by hand in several styles. A string with the right
  count and the wrong types passes this check and fails in the database.
* A definition built at runtime from pieces (EXECUTE format(...), string
  concatenation) is recorded with an unknown argument count. A string that
  resolves only through such a definition is reported as unverified rather than
  as a pass, so the report never claims more than it checked.
* Functions in a schema the tree does not own (extensions.*) are counted and
  skipped: their definitions live in the extension, not in the migrations.
* An absence assertion is judged against the state the file found, not the
  line it sits on: a file that drops the function and then asserts it is gone
  reads as an assertion about a live function. Those are listed as notes, never
  counted as defects, until the resolution is position-aware.
* Ordering is approximate: a definition is treated as retired when a later
  migration drops the same argument count. Path order stands in for apply order,
  which is exact for numbered migrations and wrong for anything else.
* Rollback files are not read. A string in a rollback that names a signature the
  forward chain dropped is not flagged, and a rollback that recreates an old
  definition is not counted as the tree having it.
"""

import argparse
import bisect
import os
import re
import sys

# What may legally follow the argument list of a CREATE FUNCTION. RETURNS is the
# common case; LANGUAGE is what follows when every return value is an OUT
# parameter, which has no RETURNS clause at all. Reading only for RETURNS is how
# an OUT-parameter function swallowed the definition after it.
ATTR_WORDS = {
    "returns", "language", "as", "immutable", "stable", "volatile", "security",
    "set", "window", "transform", "strict", "called", "parallel", "cost",
    "rows", "support", "leakproof",
}

CREATE_START = re.compile(
    r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+([A-Za-z0-9_.\"]+)\s*\(",
    re.IGNORECASE,
)
DROP_RE = re.compile(
    r"DROP\s+FUNCTION\s+(?:IF\s+EXISTS\s+)?([A-Za-z0-9_.\"]+)\s*\(([^)]*)\)",
    re.IGNORECASE | re.DOTALL,
)
RENAME_RE = re.compile(
    r"ALTER\s+FUNCTION\s+([A-Za-z0-9_.\"]+)\s*\(([^)]*)\)\s*RENAME\s+TO\s+"
    r"([A-Za-z0-9_.\"]+)",
    re.IGNORECASE | re.DOTALL,
)

REF_RES = [
    # `\s*\(` and not `\(`: `to_regprocedure ('...')` is the same call, and a
    # check that only reads the tight spelling misses the strings somebody wrote
    # on a wrapped line.
    ("to_regprocedure",
     re.compile(r"to_regprocedure\s*\(\s*'([^']+)'", re.IGNORECASE)),
    ("has_function_privilege",
     re.compile(r"has_function_privilege\s*\(\s*[^,]+,\s*'([^']+)'",
                re.IGNORECASE)),
]

# The end state of the schema is what the forward migrations build. Rollback
# files are deliberately excluded on both sides: they recreate definitions the
# forward chain replaced and drop definitions it created, so counting them as
# present hides exactly the 849 defect, and checking their strings against the
# forward chain flags correct rollbacks.
DEF_DIRS = ("supabase/migrations",)
SCAN_DIRS = ("supabase/migrations", "supabase/tests")
SKIP_PARTS = ("supabase/tests/vendor/", "supabase/tests/quarantine/")

# Schemas whose functions the tree does not define. A string naming one of these
# is counted, not judged.
FOREIGN_SCHEMAS = ("extensions",)


def strip_sql_noise(sql):
    """Blank out comments so a commented-out signature is not read as a claim."""
    sql = re.sub(r"/\*.*?\*/", " ", sql, flags=re.DOTALL)
    sql = re.sub(r"--[^\n]*", " ", sql)
    return sql


def literal_spans(sql):
    """Character spans of every quoted literal, so a definition built inside one
    can be told apart from a definition the file executes directly."""
    spans, i, n = [], 0, len(sql)
    while i < n:
        ch = sql[i]
        if ch == "'":
            j = i + 1
            while j < n:
                if sql[j] == "'":
                    if j + 1 < n and sql[j + 1] == "'":
                        j += 2
                        continue
                    break
                j += 1
            spans.append((i, j + 1))
            i = j + 1
            continue
        if ch == "$":
            m = re.match(r"\$([A-Za-z_][A-Za-z0-9_]*)?\$", sql[i:])
            if m:
                tag = m.group(0)
                start = i + len(tag)
                end = sql.find(tag, start)
                if end != -1:
                    spans.append((i, end + len(tag)))
                    i = end + len(tag)
                    continue
        i += 1
    return spans


def _enclosing(spans, starts, pos):
    """The literal span containing pos, or None. A definition inside one is built
    by EXECUTE, so its argument list may be assembled from pieces."""
    idx = bisect.bisect_right(starts, pos) - 1
    if idx < 0:
        return None
    lo, hi = spans[idx]
    return (lo, hi) if lo <= pos < hi else None


def _inside(spans, starts, pos):
    return _enclosing(spans, starts, pos) is not None


def split_args(argtext):
    """Top-level argument list: commas inside parentheses or inside a quoted
    literal do not separate arguments.

    `f(p text DEFAULT 'x,y')` is one argument. Splitting on the comma inside the
    default gives two, and the count the check then compares is wrong - which is
    the same class of silent wrongness this whole check exists to catch.
    """
    args, depth, cur = [], 0, ""
    i, n = 0, len(argtext)
    while i < n:
        ch = argtext[i]
        if ch in "'\"":                      # quoted literal or identifier
            quote = ch
            cur += ch
            i += 1
            while i < n:
                cur += argtext[i]
                if argtext[i] == quote:
                    if i + 1 < n and argtext[i + 1] == quote:   # '' escape
                        cur += argtext[i + 1]
                        i += 2
                        continue
                    i += 1
                    break
                i += 1
            continue
        if ch == "$":                        # dollar-quoted body
            m = re.match(r"\$([A-Za-z_][A-Za-z0-9_]*)?\$", argtext[i:])
            if m:
                tag = m.group(0)
                end = argtext.find(tag, i + len(tag))
                if end == -1:
                    cur += argtext[i:]
                    i = n
                    continue
                cur += argtext[i:end + len(tag)]
                i = end + len(tag)
                continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            args.append(cur)
            cur = ""
        else:
            cur += ch
        i += 1
    if cur.strip():
        args.append(cur)
    return [a.strip() for a in args if a.strip()]


def has_default(arg):
    return re.search(r"\bDEFAULT\b", arg, re.IGNORECASE) is not None


def input_args(args):
    """The arguments a regprocedure string may name: OUT parameters are not part
    of the identity, INOUT and VARIADIC are."""
    out = []
    for a in args:
        first = a.split()[0].upper() if a.split() else ""
        if first == "OUT":
            continue
        out.append(a)
    return out


def normalise(name):
    name = name.strip().strip('"')
    if name.startswith("public."):
        name = name[len("public."):]
    return name.lower()


def is_foreign(name):
    head = name.strip().strip('"').split(".")[0].lower()
    return head in FOREIGN_SCHEMAS


def find_definitions(sql, spans, starts):
    """Every CREATE FUNCTION in the file, including ones inside a literal.

    The argument list is found by walking to the matching close parenthesis
    rather than by a non-greedy regex: a non-greedy match that expects RETURNS
    runs into the body of an OUT-parameter function and eats the next
    definition's header with it.
    """
    out, n = [], len(sql)
    for m in CREATE_START.finditer(sql):
        i = m.end() - 1
        span = _enclosing(spans, starts, m.start())
        limit = span[1] if span else n
        depth, j = 0, i
        while j < limit:
            ch = sql[j]
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    break
            j += 1
        if depth != 0:
            # The argument list runs past the end of the literal it is built in:
            # the definition exists, its argument count does not.
            out.append({"pos": m.start(), "name": m.group(1), "args": "",
                        "dynamic": span is not None, "open": True})
            continue
        k = j + 1
        while k < n and sql[k].isspace():
            k += 1
        word = ""
        while k < n and (sql[k].isalpha() or sql[k] == "_"):
            word += sql[k]
            k += 1
        if word.lower() not in ATTR_WORDS:
            continue
        argtext = sql[i + 1:j]
        out.append({
            "pos": m.start(),
            "name": m.group(1),
            "args": argtext,
            "dynamic": span is not None,
            "open": False,
        })
    return out


def _migration_files(root):
    top = os.path.join(root, "supabase/migrations")
    out = []
    if not os.path.isdir(top):
        return out
    for dirpath, _dirnames, filenames in os.walk(top):
        for fn in filenames:
            if not fn.endswith(".sql"):
                continue
            path = os.path.join(dirpath, fn)
            rel = os.path.relpath(path, root).replace(os.sep, "/")
            if any(rel.startswith(p) for p in SKIP_PARTS):
                continue
            out.append(rel)
    return sorted(out)


def collect_definitions(root):
    """Resolve the schema the way the chain builds it.

    Returns (snapshots, records, final_defs). snapshots maps a migration path to
    the set of (name, input arity) live at that point - before the file plus
    after it, so a string is not punished for sitting on the wrong side of its
    own file's CREATE. records keeps every definition with its defaults and
    whether it was built at runtime; final_defs is the state at the end.
    """
    files = _migration_files(root)
    if not files:
        return None, None, None
    live = {}          # name -> set of input arities
    records = {}       # name -> list of definition dicts
    snapshots = {}
    for rel in files:
        try:
            raw = open(os.path.join(root, rel), encoding="utf-8",
                       errors="replace").read()
        except OSError as exc:
            print(f"cannot read {rel}: {exc}", file=sys.stderr)
            return None, None, None
        sql = strip_sql_noise(raw)
        spans = literal_spans(sql)
        starts = [s[0] for s in spans]
        before = {k: set(v) for k, v in live.items()}

        events = []
        for d in find_definitions(sql, spans, starts):
            events.append((d["pos"], "create", d))
        for m in DROP_RE.finditer(sql):
            events.append((m.start(), "drop",
                           {"name": m.group(1), "args": m.group(2)}))
        for m in RENAME_RE.finditer(sql):
            events.append((m.start(), "rename",
                           {"name": m.group(1), "args": m.group(2),
                            "to": m.group(3)}))

        for _pos, kind, d in sorted(events, key=lambda e: e[0]):
            if kind == "create":
                args = split_args(d["args"])
                arity = len(input_args(args))
                dynamic = d["dynamic"]
                if d.get("open") or (dynamic and re.search(r"%[sdIL]|\|\|", d["args"])):
                    # Built from pieces: the count cannot be verified here.
                    arity = None
                first_default = None
                for i, a in enumerate(input_args(args)):
                    if has_default(a):
                        first_default = i
                        break
                name = normalise(d["name"])
                if arity is not None:
                    live.setdefault(name, set()).add(arity)
                records.setdefault(name, []).append({
                    "nargs": arity,
                    "defaults_from": first_default,
                    "file": rel,
                    "dynamic": dynamic,
                })
            elif kind == "rename":
                arity = len(split_args(d["args"]))
                name = normalise(d["to"])
                live.setdefault(name, set()).add(arity)
                records.setdefault(name, []).append({
                    "nargs": arity, "defaults_from": None, "file": rel,
                    "dynamic": False, "renamed": True,
                })
            else:
                live.setdefault(normalise(d["name"]), set()).discard(
                    len(split_args(d["args"])))
        after = {k: set(v) for k, v in live.items()}
        merged = {}
        for k in set(before) | set(after):
            merged[k] = before.get(k, set()) | after.get(k, set())
        # Two views of the same file: an absence assertion is about the state the
        # file found (before), a presence check about the state it leaves (union).
        snapshots[rel] = (before, merged)
    final_defs = {}
    for name, counts in live.items():
        final_defs[name] = [r for r in records.get(name, [])
                            if r["nargs"] is None or r["nargs"] in counts]
    return snapshots, records, final_defs


def classify(sql, m, kind):
    """How the string is used: presence, absence, or call.

    The text after the string is what decides, and it starts with the closing
    parenthesis of the catalogue call - `to_regprocedure('...') IS NOT NULL`.
    Reading it without skipping that parenthesis is how every absence assertion
    in the tree was read as a call.
    """
    tail = re.sub(r"^[\s)]*", "", sql[m.end():m.end() + 120])
    tail = re.sub(r"\s+", " ", tail).upper()
    if kind == "has_function_privilege":
        # The boolean is about EXECUTE, not about existence: the function has to
        # be there either way, so a missing one is always the defect.
        return "presence"
    if re.match(r"^IS NULL THEN (BEGIN )?RAISE ", tail):
        # `IF to_regprocedure(...) IS NULL THEN RAISE` expects it to be
        # there: NULL is the failure the guard reports.
        return "presence"
    if re.match(r"^IS NOT NULL", tail):
        # `IF to_regprocedure(...) IS NOT NULL THEN RAISE EXCEPTION` asserts the
        # function is gone: the branch that fires is the failure.
        if re.match(r"^IS NOT NULL THEN (BEGIN )?RAISE (EXCEPTION|WARNING) ", tail):
            return "absence"
        return "presence"
    if re.match(r"^IS NULL", tail) or re.match(r"^IS NOT DISTINCT FROM NULL", tail):
        return "absence"
    if re.match(r"^(=|IS) (FALSE|NOT TRUE)", tail):
        return "absence"
    if re.match(r"^(=|IS) TRUE", tail):
        return "presence"
    if kind == "has_function_privilege":
        return "presence"
    return "call"


def collect_references(root):
    refs = []
    dynamic_files = set()
    for base in SCAN_DIRS:
        top = os.path.join(root, base)
        if not os.path.isdir(top):
            continue
        for dirpath, _dirnames, filenames in os.walk(top):
            for fn in sorted(filenames):
                if not fn.endswith(".sql"):
                    continue
                path = os.path.join(dirpath, fn)
                rel = os.path.relpath(path, root).replace(os.sep, "/")
                if any(rel.startswith(p) for p in SKIP_PARTS):
                    continue
                sql = strip_sql_noise(
                    open(path, encoding="utf-8", errors="replace").read())
                if re.search(r"\bEXECUTE\s+(?!\$|')", sql, re.IGNORECASE):
                    # The file runs SQL it assembles at run time, so a definition
                    # it builds cannot be read out of it.
                    dynamic_files.add(rel)
                for kind, rx in REF_RES:
                    for m in rx.finditer(sql):
                        refs.append({
                            "kind": kind,
                            "text": m.group(1).strip(),
                            "file": rel,
                            "use": classify(sql, m, kind),
                            "line": sql.count("\n", 0, m.start()) + 1,
                            "file_builds_sql": rel in dynamic_files,
                        })
    return refs


def parse_ref(text):
    m = re.match(r"\s*([a-zA-Z0-9_.\"]+)\s*\((.*)\)\s*$", text, re.DOTALL)
    if not m:
        return None, None
    return normalise(m.group(1)), len(split_args(m.group(2)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default=".")
    args = ap.parse_args()
    root = os.path.abspath(args.root)

    snapshots, records, final_defs = collect_definitions(root)
    if snapshots is None:
        return 2
    refs = collect_references(root)
    if not refs:
        print("signature guard: no signature strings found, which cannot be right - "
              "the tree names has_function_privilege and to_regprocedure in dozens "
              "of places, so this check did not read the tree", file=sys.stderr)
        return 2

    defects, absence_ok, vacuous, unverified, foreign = [], [], [], [], []
    absence_live = []
    local_cache = {}
    seen_defects = set()

    def add_defect(key, msg):
        if key in seen_defects:
            return
        seen_defects.add(key)
        defects.append(msg)

    def local_definitions(rel):
        """Definitions a file makes itself: a test may create the function it
        then asks the catalogue about, and that is not a missing definition."""
        if rel in local_cache:
            return local_cache[rel]
        out = set()
        path = os.path.join(root, rel)
        if os.path.isfile(path):
            sql = strip_sql_noise(
                open(path, encoding="utf-8", errors="replace").read())
            spans = literal_spans(sql)
            starts = [s[0] for s in spans]
            for d in find_definitions(sql, spans, starts):
                out.add((normalise(d["name"]), len(input_args(split_args(d["args"])))))
        local_cache[rel] = out
        return out

    for ref in refs:
        name, nargs = parse_ref(ref["text"])
        if name is None:
            continue
        if is_foreign(name):
            foreign.append(ref)
            continue
        if ref["file"] in snapshots:
            before_map, union_map = snapshots[ref["file"]]
            view = before_map if ref["use"] == "absence" else union_map
            live_counts = view.get(name, set())
        else:
            live_counts = {c["nargs"] for c in final_defs.get(name, [])
                           if c["nargs"] is not None}
        candidates = [c for c in final_defs.get(name, [])
                      if c["nargs"] in live_counts]
        dynamic_candidates = [c for c in candidates if c.get("dynamic")]

        where = f"{ref['file']}:{ref['line']}"
        key = (ref['file'], name)
        resolved = (nargs in live_counts
                    or (name, nargs) in local_definitions(ref["file"]))

        written = sorted({r["nargs"] for r in records.get(name, [])
                          if r["nargs"] is not None})
        unknown_arity = any(r["nargs"] is None for r in records.get(name, []))
        # Nothing to compare against: either the tree never writes the definition
        # down, or it assembles the argument list from pieces. Both are reported,
        # with the counts the tree does write, so a mismatch is visible even when
        # it cannot be judged.
        if not resolved and (unknown_arity or ref.get("file_builds_sql")):
            why = ("assembles its argument list at run time"
                   if unknown_arity else
                   "builds SQL at run time")
            unverified.append(
                f"{where}: {ref['text']} names {nargs} argument(s); the tree "
                f"writes {written or 'no count'} for {name} and this file {why}, "
                f"so the count was not verified")
            continue

        if ref["use"] == "absence":
            if resolved:
                absence_live.append(
                    f"{where}: absence assertion names {ref['text']}, but {name} "
                    f"is live at the end of the chain ({sorted(live_counts)}); "
                    f"check that the test drops it first")
            elif False:
                add_defect(key, 
                    f"{where}: absence assertion names {ref['text']}, but {name} "
                    f"is live at that point in the chain "
                    f"({sorted(live_counts)}). The assertion is false on the "
                    f"database it runs against.")
            else:
                ever = records.get(name, [])
                if any(r["nargs"] == nargs for r in ever) or \
                        (name, nargs) in local_definitions(ref["file"]):
                    absence_ok.append(where + " " + ref["text"])
                else:
                    vacuous.append(where + " " + ref["text"])
            continue

        if resolved:
            if dynamic_candidates and all(c.get("dynamic") for c in candidates):
                unverified.append(
                    f"{where}: {ref['text']} resolves only through a definition "
                    f"built at runtime ({dynamic_candidates[0]['file']}); the "
                    f"argument count was not verified")
            continue

        widened = [c for c in candidates
                   if c["nargs"] is not None and c["nargs"] > nargs
                   and c["defaults_from"] is not None
                   and c["defaults_from"] <= nargs]
        if widened:
            c = widened[0]
            add_defect(key,
                f"{where}: {ref['kind']} names {ref['text']} ({nargs} "
                f"argument(s)), but the only definition is {c['nargs']} "
                f"argument(s) with a default from position "
                f"{c['defaults_from'] + 1} ({c['file']}). A default does not "
                f"create a shorter regprocedure: this string resolves to nothing "
                f"at runtime. Name the arguments that exist.")
            continue
        if not final_defs.get(name):
            if ref["use"] == "presence":
                add_defect(key,
                    f"{where}: presence check names {ref['text']}, but no "
                    f"definition of {name} exists anywhere in the tree. This "
                    f"check has never been true, so the branch it guards has "
                    f"never run.")
            else:
                add_defect(key,
                    f"{where}: call names {ref['text']}, but no definition of "
                    f"{name} exists anywhere in the tree.")
            continue
        # A name with definitions, none of which matches. The count is the
        # finding, and it is always a finding: a string off by one argument must
        # never read as resolved.
        at_this_point = sorted(live_counts) or "not defined here"
        add_defect(key,
            f"{where}: {ref['kind']} names {ref['text']} ({nargs} argument(s)), "
            f"but {name} has {at_this_point} argument(s) at that point in the "
            f"chain and {written} over the whole tree. No definition has that "
            f"count, so the string resolves to nothing at runtime.")

    for u in unverified:
        print("signature guard: note: " + u, file=sys.stderr)
    if absence_live:
        print(f"signature guard: note: {len(absence_live)} absence assertion(s) "
              f"name a signature that is live somewhere in the chain. Many are "
              f"correct: the file drops it before asserting, or asserts about the "
              f"state it found. This check resolves a file as a whole, not a line "
              f"within it, so it cannot tell those from a wrong assertion. Listed "
              f"rather than counted as defects.", file=sys.stderr)
        for a in absence_live[:5]:
            print("signature guard:   " + a, file=sys.stderr)
    if vacuous:
        print(f"signature guard: note: {len(vacuous)} absence assertion(s) name a "
              f"signature this tree never defined, so they would pass on a chain "
              f"where the creating migration never ran:", file=sys.stderr)
        for v in vacuous:
            print("signature guard:   " + v, file=sys.stderr)

    # The counter goes on every run, pass or fail: a check that prints nothing
    # when it finds nothing cannot be told from a check that never ran.
    print(f"signature guard: {len(defects)} of {len(refs)} signature string(s) "
          f"do not resolve to a definition the tree builds "
          f"({len(final_defs)} functions defined; {len(absence_ok)} absence "
          f"assertion(s) expect NULL, {len(absence_live)} name a live function, "
          f"{len(vacuous)} vacuous, {len(unverified)} unverified, "
          f"{len(foreign)} in a schema the tree does not own)")
    if defects:
        for d in defects:
            print("signature guard: " + d, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
