#!/usr/bin/env python3
"""Fail a pgTAP test that asserts on a value it may never have read.

Five separate things went wrong in one night in this repository, and they are one
shape: a check reporting success without checking.

  * a migration patched a function body whose anchor had already been rewritten by
    the migration before it, so the patch matched nothing and said nothing;
  * reviewers read pre-migration bodies, because no database anywhere had the chain
    applied in a form anyone could read;
  * a test asserted `coalesce(v_bal, 0) = 0` on a row the session could not see;
  * this one, the general case: `IF v <> 75 THEN RAISE` is NOT TAKEN when v is
    NULL, because a NULL comparison is NULL and PL/pgSQL treats a NULL IF condition
    as false. The test passes having compared nothing, and it reads exactly like a
    test that compared something;
  * and the one that is hardest to see: `IF NOT FOUND` after a statement that is
    not the one you meant. 904's block ended with a PERFORM, so FOUND described the
    insurance account and the check answered NOT_FOUND for a handoff row that was
    there all along.

The last two are what this file exists for, and they are the same sentence: the
check ran, read a real value, and answered a question about something else. A test
whose assertion is not about the thing it appears to be about is worse than no
test, because it is evidence that someone looked.

The NULL case in detail: a variable filled by `SELECT ... INTO` from a table is
NULL when the row is invisible to the current session - the normal case in these
suites, where the session is switched to `authenticated` and the row is hidden by
RLS. So a read from a table must be followed by a NULL check before any assertion
uses the value, and the check needs its own message: "the row was not visible" is a
different failure from "the balance was wrong", and a test that cannot tell them
apart teaches the next person the wrong lesson.

The baseline is a debt list, not a set of known-good assertions. Each entry names
the file and the line it was taken from, so an entry exempts one finding in one
place: move the code and the finding comes back as new, which is the point. The
list only shrinks. When a file is fixed, delete its lines in the same commit.

Usage:
    python3 tool/test_null_assertion_lint.py [--self-test] [--baseline PATH] [files...]
    python3 tool/test_null_assertion_lint.py --update-baseline

Exit status: 0 clean (or only baselined findings), 1 new findings, 3 the lint
itself could not run.
"""
import re
import sys
from pathlib import Path

TESTS = Path("supabase/tests")
BASELINE = Path("tool/null_assertion_baseline.txt")

# SELECT <expr> INTO <var> FROM <table>. count()/array_agg()/json_agg() always return
# a row, so they are not this shape and are skipped: a count of zero is not a NULL.
READ = re.compile(
    r"^\s*SELECT\s+(?P<expr>.+?)\s+INTO\s+(?P<var>[a-z_][a-z0-9_]*)\s+"
    r"FROM\s+(?:public\.)?(?P<table>[a-z_][a-z0-9_]*)\b",
    re.I,
)
AGGREGATES = ("count(", "array_agg(", "json_agg(", "jsonb_agg(", "string_agg(", "sum(", "max(", "min(")

# An assertion, not any mention: the value has to be asserted on in an IF/RAISE,
# an ASSERT, or a pgTAP ok()/is()/isnt() call. A use inside a WHERE clause is a
# lookup key, not an assertion, and flagging it was the lint's main false positive.
ASSERTION = re.compile(r"^\s*(IF\b.*\bTHEN\b.*RAISE|ASSERT\b|.*?\b(ok|is|isnt)\s*\()", re.I)
USE = r"\b{var}\b[^;]*?(<>|!=|(?<!<)(?<![<>!])=(?!=)|IS\s+NOT\s+DISTINCT\s+FROM)"
NULL_SAFE = r"\b{var}\b\s+IS\s+(NOT\s+)?NULL|coalesce\s*\(\s*{var}\b|\b{var}\b\s+IS\s+(NOT\s+)?DISTINCT\s+FROM"

WINDOW = 12  # how far after the read the check has to appear


def scan(path):
    """Return (findings, reads) for one file."""
    lines = path.read_text(errors="replace").splitlines()
    findings, reads = [], 0
    for i, line in enumerate(lines):
        m = READ.match(line)
        if not m:
            continue
        expr, var, table = m.group("expr"), m.group("var"), m.group("table")
        if any(a in expr.lower() for a in AGGREGATES):
            continue
        reads += 1
        window = lines[i + 1: i + 1 + WINDOW]
        checked = any(re.search(NULL_SAFE.format(var=re.escape(var)), w, re.I) for w in window)
        used = [w for w in window
                if ASSERTION.match(w) and re.search(USE.format(var=re.escape(var)), w, re.I)]
        if used and not checked:
            findings.append({
                "file": str(path), "line": i + 1, "var": var, "table": table,
                "used_at": i + 1 + window.index(used[0]) + 1,
                "text": used[0].strip()[:110],
            })
    return findings, reads


def key(f):
    return f"{f['file']}:{f['line']} {f['var']}"


def read_baseline(path):
    entries = set()
    if not path.exists():
        return entries
    for line in path.read_text().splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            entries.add(line)
    return entries


def self_test():
    """Prove the lint both ways: it flags the shape, and it accepts the fix."""
    import tempfile
    bad = """do $$
declare bal numeric;
begin
  select balance into bal from public.wallets where user_id = u;
  if bal <> 75 then raise exception 'balance %', bal; end if;
end $$;"""
    good = """do $$
declare bal numeric;
begin
  select balance into bal from public.wallets where user_id = u;
  if bal is null then raise exception 'the wallet row was not visible'; end if;
  if bal <> 75 then raise exception 'balance %', bal; end if;
end $$;"""
    count_ok = """do $$
declare n bigint;
begin
  select count(*) into n from public.wallets where user_id = u;
  if n <> 0 then raise exception 'count %', n; end if;
end $$;"""
    distinct_ok = """do $$
declare bal numeric;
begin
  select balance into bal from public.wallets where user_id = u;
  if bal is distinct from 75 then raise exception 'balance %', bal; end if;
end $$;"""
    where_ok = """do $$
declare r2 uuid;
begin
  select id into r2 from public.rides where id = p;
  perform 1 from public.ride_requests where ride_id = r2;
end $$;"""
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        cases = (("bad", bad, 1), ("good", good, 0), ("count", count_ok, 0),
                 ("distinct", distinct_ok, 0), ("where", where_ok, 0))
        for name, text, want in cases:
            p = Path(tmp) / f"{name}.sql"
            p.write_text(text)
            got = len(scan(p)[0])
            if got != want:
                failures += 1
                print(f"  SELF-TEST FAIL {name}: {got} findings, want {want}")
            else:
                print(f"  self-test ok: {name} -> {got} finding(s)")
    if failures:
        print(f"SELF-TEST FAILED: {failures} of {len(cases)}")
        return 1
    print(f"self-test: {len(cases)} of {len(cases)} behaved as intended")
    return 0


def write_baseline(path, findings):
    header = "\n".join([
        "# Null-assertion lint baseline - a debt list with a date, not a set of",
        "# known-good assertions. Every entry below is a test that reads a value from a",
        "# table and then asserts on it without checking it is not NULL; each one passes",
        "# silently when the row was invisible to the session. Taken 2026-12-06.",
        "#",
        "# Format: <file>:<line> <variable>, exactly as the lint reports it. An entry",
        "# exempts that one finding in that one place: move the code and the finding",
        "# returns as new, which is intended. The list only shrinks - fix a file and",
        "# delete its lines in the same commit.",
    ])
    body = "\n".join(sorted(key(f) for f in findings))
    path.write_text(header + "\n" + body + "\n")


def main(argv):
    if "--self-test" in argv:
        return self_test()

    baseline_path = BASELINE
    rest = []
    skip = False
    for i, a in enumerate(argv):
        if skip:
            skip = False
            continue
        if a == "--baseline":
            baseline_path = Path(argv[i + 1])
            skip = True
        elif not a.startswith("-"):
            rest.append(a)

    files = [Path(a) for a in rest] or sorted(TESTS.glob("*.sql"))
    findings, reads = [], 0
    for path in files:
        f, r = scan(path)
        findings += f
        reads += r

    if "--update-baseline" in argv:
        write_baseline(baseline_path, findings)
        print(f"wrote {len(findings)} entries to {baseline_path}")
        return 0

    baseline = read_baseline(baseline_path)
    known = [f for f in findings if key(f) in baseline]
    new = [f for f in findings if key(f) not in baseline]
    stale = sorted(baseline - {key(f) for f in findings})

    for f in new:
        print(f"{f['file']}:{f['line']}: {f['var']} is read from {f['table']} and compared at "
              f"line {f['used_at']} with no NULL check: {f['text']}")
    if stale:
        print(f"note: {len(stale)} baseline entry(ies) no longer match a finding "
              f"(code moved or was fixed):")
        for s in stale[:10]:
            print(f"  {s}")
    print(f"reads from a table into a variable: {reads}; findings: {len(findings)}; "
          f"baselined: {len(known)}; new: {len(new)}")
    return 1 if new else 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Exception as err:  # noqa: BLE001 - a lint that cannot run must not report clean
        print(f"FAIL: the lint could not run: {type(err).__name__}: {err}", file=sys.stderr)
        sys.exit(3)
