#!/usr/bin/env python3
"""Fail a pgTAP test that asserts on a value it may never have read.

Four separate things went wrong in one night in this repository, and they are one
shape: a check reporting success without checking.

  * a migration patched a function body whose anchor had already been rewritten by
    the migration before it, so the patch matched nothing and said nothing;
  * reviewers read pre-migration bodies, because no database anywhere had the chain
    applied in a form anyone could read;
  * a test asserted `coalesce(v_bal, 0) = 0` on a row the session could not see;
  * and this one, the general case: `IF v <> 75 THEN RAISE` is NOT TAKEN when v is
    NULL, because a NULL comparison is NULL and PL/pgSQL treats a NULL IF condition
    as false. The test passes having compared nothing, and it reads exactly like a
    test that compared something.

The last one is what this file catches. A variable filled by `SELECT ... INTO` from
a table is NULL when the row is invisible to the current session - which is the normal
case in these suites, where the session is switched to `authenticated` and the row is
hidden by RLS. So a read from a table must be followed by a NULL check before any
assertion uses the value, and the check needs its own message: "the row was not
visible" is a different failure from "the balance was wrong", and a test that cannot
tell them apart teaches the next person the wrong lesson.

Usage:
    python3 tool/test_null_assertion_lint.py [--self-test] [files...]

Exit status: 0 clean, 1 findings, 3 the lint itself could not run.
"""
import re
import sys
from pathlib import Path

TESTS = Path("supabase/tests")

# SELECT <expr> INTO <var> FROM <table>. count()/array_agg()/json_agg() always return
# a row, so they are not this shape and are skipped: a count of zero is not a NULL.
READ = re.compile(
    r"^\s*SELECT\s+(?P<expr>.+?)\s+INTO\s+(?P<var>[a-z_][a-z0-9_]*)\s+"
    r"FROM\s+(?:public\.)?(?P<table>[a-z_][a-z0-9_]*)\b",
    re.I,
)
AGGREGATES = ("count(", "array_agg(", "json_agg(", "jsonb_agg(", "string_agg(", "sum(", "max(", "min(")

# A use of the variable in a comparison. `IS DISTINCT FROM` is NULL-safe and is a
# correct assertion on its own, so it is not a finding.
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
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        for name, text, want in (("bad", bad, 1), ("good", good, 0),
                                 ("count", count_ok, 0), ("distinct", distinct_ok, 0)):
            p = Path(tmp) / f"{name}.sql"
            p.write_text(text)
            got = len(scan(p)[0])
            if got != want:
                failures += 1
                print(f"  SELF-TEST FAIL {name}: {got} findings, want {want}")
            else:
                print(f"  self-test ok: {name} -> {got} finding(s)")
    if failures:
        print(f"SELF-TEST FAILED: {failures} of 4")
        return 1
    print("self-test: 4 of 4 behaved as intended")
    return 0


def main(argv):
    if "--self-test" in argv:
        return self_test()
    files = [Path(a) for a in argv if not a.startswith("-")] or sorted(TESTS.glob("*.sql"))
    findings, reads = [], 0
    for path in files:
        f, r = scan(path)
        findings += f
        reads += r
    for f in findings:
        print(f"{f['file']}:{f['line']}: {f['var']} is read from {f['table']} and compared at "
              f"line {f['used_at']} with no NULL check: {f['text']}")
    print(f"reads from a table into a variable: {reads}; findings: {len(findings)}")
    return 1 if findings else 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Exception as err:  # noqa: BLE001 - a lint that cannot run must not report clean
        print(f"FAIL: the lint could not run: {type(err).__name__}: {err}", file=sys.stderr)
        sys.exit(3)
