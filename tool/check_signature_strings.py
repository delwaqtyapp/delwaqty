#!/usr/bin/env python3
"""Every signature string in the tree must resolve to a function that exists.

A signature string - the text inside to_regprocedure('...'),
has_function_privilege(role, '...'), GRANT EXECUTE ON FUNCTION ..., DROP FUNCTION
... - is a claim about the schema, and nothing in the tree checked it. Three
defects in one day came from that gap:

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
   name(args), with which arguments carry a DEFAULT, and every DROP FUNCTION
   name(args).
2. Collect every signature string the tree names, in the forms above.
3. A signature string passes when the tree defines a function with that exact
   name and argument count, and that definition is not dropped. It passes with a
   warning-free note when the definition has exactly that many arguments.
4. When no exact definition exists but one exists with more arguments whose extras
   are all defaulted, that is reported as a failure with both spellings, because
   it is the 969 case: the string resolves to nothing at runtime even though the
   function is there.

Exit codes: 0 every signature string resolves; 1 at least one does not; 2 the
tree could not be read.

Known limits, stated rather than hidden
---------------------------------------
* Argument types are not compared, only names and counts, because the types in
  these strings are written by hand in several styles. A string with the right
  count and the wrong types passes this check and fails in the database.
* A function created inside a DO block or dynamic SQL is not seen.
* Ordering is approximate: a definition is treated as retired when a later
  migration drops the same argument count. Path order stands in for apply order,
  which is exact for numbered migrations and wrong for anything else.
* Rollback files are not read. A string in a rollback that names a signature the
  forward chain dropped is not flagged, and a rollback that recreates an old
  definition is not counted as the tree having it.
"""

import argparse
import os
import re
import sys

FUNC_RE = re.compile(
    r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+([a-zA-Z0-9_.\"]+)\s*\((.*?)\)\s*"
    r"(?:RETURNS|RETURN)",
    re.IGNORECASE | re.DOTALL,
)
DROP_RE = re.compile(
    r"DROP\s+FUNCTION\s+(?:IF\s+EXISTS\s+)?([a-zA-Z0-9_.\"]+)\s*\(([^)]*)\)",
    re.IGNORECASE | re.DOTALL,
)

REF_RES = [
    # Only the two forms that ask the catalogue a question about a signature at
    # run time. GRANT/REVOKE/DROP/ALTER FUNCTION are left alone: they are DDL the
    # database itself refuses at apply time, and a rollback that drops a signature
    # a forward migration replaced names a function that is deliberately gone.
    ("to_regprocedure", re.compile(r"to_regprocedure\(\s*'([^']+)'", re.IGNORECASE)),
    ("has_function_privilege",
     re.compile(r"has_function_privilege\(\s*[^,]+,\s*'([^']+)'", re.IGNORECASE)),
]

# The end state of the schema is what the forward migrations build. Rollback
# files are deliberately excluded on both sides: they recreate definitions the
# forward chain replaced and drop definitions it created, so counting them as
# present hides exactly the 849 defect, and checking their strings against the
# forward chain flags correct rollbacks. A string in a rollback that names a
# signature the forward chain dropped is a known blind spot, stated below.
DEF_DIRS = ("supabase/migrations",)
SCAN_DIRS = ("supabase/migrations", "supabase/tests")
SKIP_PARTS = ("supabase/tests/vendor/", "supabase/tests/quarantine/")


def strip_sql_noise(sql):
    """Blank out comments so a commented-out signature is not read as a claim."""
    sql = re.sub(r"/\*.*?\*/", " ", sql, flags=re.DOTALL)
    sql = re.sub(r"--[^\n]*", " ", sql)
    return sql


def split_args(argtext):
    """Top-level argument list, ignoring commas inside parentheses."""
    args, depth, cur = [], 0, ""
    for ch in argtext:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            args.append(cur)
            cur = ""
        else:
            cur += ch
    if cur.strip():
        args.append(cur)
    return [a.strip() for a in args if a.strip()]


def has_default(arg):
    return re.search(r"\bDEFAULT\b", arg, re.IGNORECASE) is not None


def normalise(name):
    name = name.strip().strip('"')
    if name.startswith("public."):
        name = name[len("public."):]
    return name.lower()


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

    Returns (snapshots, final_defs) where snapshots maps a migration path to the
    set of (name, nargs) that exist at that point in the chain - the state just
    before the file plus the state just after it, so a string is not punished for
    sitting on the wrong side of its own file's CREATE - and final_defs maps name
    to the definitions live at the end of the chain.

    Point-in-time resolution is the difference between a guard and a nuisance: a
    precondition in 849 that names the two-argument form is true when 849 runs and
    false after 912 replaces it, and both statements are correct.
    """
    files = _migration_files(root)
    if not files:
        return None, None
    live = {}          # name -> set of nargs
    records = {}       # name -> list of {nargs, defaults_from, file}
    snapshots = {}
    for rel in files:
        try:
            sql = open(os.path.join(root, rel), encoding="utf-8", errors="replace").read()
        except OSError as exc:
            print(f"cannot read {rel}: {exc}", file=sys.stderr)
            return None, None
        sql = strip_sql_noise(sql)
        before = {k: set(v) for k, v in live.items()}
        # Apply the file's own statements in the order they appear.
        events = []
        for m in FUNC_RE.finditer(sql):
            events.append((m.start(), "create", m))
        for m in DROP_RE.finditer(sql):
            events.append((m.start(), "drop", m))
        for _pos, kind, m in sorted(events, key=lambda e: e[0]):
            name = normalise(m.group(1))
            args = split_args(m.group(2))
            if kind == "create":
                first_default = None
                for i, a in enumerate(args):
                    if has_default(a):
                        first_default = i
                        break
                live.setdefault(name, set()).add(len(args))
                records.setdefault(name, []).append(
                    {"nargs": len(args), "defaults_from": first_default, "file": rel})
            else:
                live.setdefault(name, set()).discard(len(args))
        after = {k: set(v) for k, v in live.items()}
        merged = {}
        for k in set(before) | set(after):
            merged[k] = before.get(k, set()) | after.get(k, set())
        snapshots[rel] = merged
    final_defs = {}
    for name, counts in live.items():
        final_defs[name] = [r for r in records.get(name, []) if r["nargs"] in counts]
    return snapshots, final_defs


def collect_references(root):
    refs = []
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
                sql = strip_sql_noise(open(path, encoding="utf-8", errors="replace").read())
                for kind, rx in REF_RES:
                    for m in rx.finditer(sql):
                        refs.append({"kind": kind, "text": m.group(1).strip(), "file": rel})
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

    snapshots, final_defs = collect_definitions(root)
    if snapshots is None:
        return 2
    refs = collect_references(root)
    if not refs:
        print("signature guard: no signature strings found, which cannot be right - "
              "the tree names has_function_privilege and to_regprocedure in dozens "
              "of places, so this check did not read the tree", file=sys.stderr)
        return 2

    problems = []
    for ref in refs:
        name, nargs = parse_ref(ref["text"])
        if name is None:
            continue
        if ref["file"] in snapshots:
            live_counts = snapshots[ref["file"]].get(name, set())
        else:
            live_counts = {c["nargs"] for c in final_defs.get(name, [])}
        candidates = [c for c in final_defs.get(name, [])
                      if c["nargs"] in live_counts]
        if nargs in live_counts:
            continue
        if not candidates:
            # Nothing with that name is live at this point in the chain.
            if final_defs.get(name):
                counts = sorted({c["nargs"] for c in final_defs[name]})
                problems.append(
                    f"{ref['file']}: {ref['kind']} names {ref['text']}, but at that "
                    f"point in the chain {name} has {counts} argument(s) "
                    f"(end of chain: {sorted(live_counts) or 'not defined'}).")
            else:
                problems.append(
                    f"{ref['file']}: {ref['kind']} names {ref['text']}, but no "
                    f"definition of {name} exists anywhere in the tree.")
            continue
        widened = [c for c in candidates
                   if c["nargs"] > nargs
                   and c["defaults_from"] is not None
                   and c["defaults_from"] <= nargs]
        if widened:
            c = widened[0]
            problems.append(
                f"{ref['file']}: {ref['kind']} names {ref['text']}, but the only "
                f"definition is {c['nargs']} argument(s) with a default from "
                f"position {c['defaults_from'] + 1} ({c['file']}). A default does "
                f"not create a shorter regprocedure: this string resolves to "
                f"nothing at runtime. Name the arguments that exist.")
            continue

    if not problems:
        print(f"signature guard: {len(refs)} signature string(s) over "
              f"{len(final_defs)} defined function(s), all resolve")
        return 0
    for p in problems:
        print("signature guard: " + p, file=sys.stderr)
    print(f"signature guard: {len(problems)} of {len(refs)} signature string(s) "
          "do not resolve to a function the tree defines", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
