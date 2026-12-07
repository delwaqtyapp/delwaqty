#!/usr/bin/env python3
"""Refuse a dump that is empty.

A pg_dump that connects with a role that cannot see rows exits zero, writes a
file, and leaves a backup that restores to an empty database. That failure was
measured on 2026-12-07: a role holding pg_read_all_data but not BYPASSRLS read
zero rows from every RLS-protected table on production, because the policies are
written for authenticated and service_role.

So the artifact is checked, not the exit code. This reads the plain-format dump
and counts the rows each table actually carries.

    tool/check_dump_not_empty.py --file prod.dump [--min-bytes 1048576]
    tool/check_dump_not_empty.py --self-test
"""
import argparse
import re
import sys

# Tables that must never come back empty. A dump with no users, no orders and no
# wallet movements is not a backup of this system, whatever else it contains.
REQUIRED = ("users", "orders", "wallet_transactions")

COPY = re.compile(r'^COPY\s+(?:"?public"?\.)?"?([A-Za-z0-9_]+)"?\s+\(.*\)\s+FROM\s+stdin;', re.M)


def row_counts(text):
    """Rows per table, from the COPY blocks of a plain-format dump."""
    counts = {}
    for match in COPY.finditer(text):
        table = match.group(1)
        start = match.end()
        end = text.find("\n\\.\n", start)
        body = text[start:end] if end >= 0 else text[start:]
        counts[table] = counts.get(table, 0) + sum(
            1 for line in body.split("\n") if line.strip() and line.strip() != "\\.")
    return counts


def custom_row_count(path, table):
    """Rows for one table in a custom-format dump, via pg_restore --data-only.

    A custom dump carries no readable text, so the count has to come from the
    restore path - which is the same path a recovery would take, and therefore
    the one worth testing.
    """
    import subprocess
    try:
        out = subprocess.run(["pg_restore", "--data-only", "--table=public.%s" % table,
                              path], capture_output=True, text=True)
    except OSError as exc:
        return None, "pg_restore is not available (%s)" % exc
    if out.returncode != 0:
        return None, out.stderr.strip().splitlines()[-1][:200] if out.stderr.strip() else \
            "pg_restore exited %d" % out.returncode
    rows = 0
    for line in out.stdout.splitlines():
        if not line or line.startswith("COPY ") or line == "\\." or line.startswith("--"):
            continue
        rows += 1
    return rows, None


def check(path, min_bytes, required=REQUIRED):
    """Return a list of failures, empty when the dump is usable."""
    try:
        raw = open(path, "rb").read()
    except OSError as exc:
        return ["%s: cannot be read (%s)" % (path, exc)]
    problems = []
    if len(raw) < min_bytes:
        problems.append("%s: %d bytes, below the %d-byte floor - the dump is "
                        "probably empty or truncated" % (path, len(raw), min_bytes))
    if raw[:5] == b"PGDMP":
        for table in required:
            rows, why = custom_row_count(path, table)
            if why:
                problems.append("%s: %s could not be counted (%s)" % (path, table, why))
            elif rows == 0:
                problems.append("%s: %s carries 0 rows - the dumping role cannot "
                                "see them, most likely because it does not bypass RLS"
                                % (path, table))
        return problems
    counts = row_counts(raw.decode("utf-8", "replace"))
    for table in required:
        rows = counts.get(table)
        if rows is None:
            problems.append("%s: no COPY block for %s - the table is missing from "
                            "the dump entirely" % (path, table))
        elif rows == 0:
            problems.append("%s: %s copied 0 rows - the dumping role cannot see "
                            "them, most likely because it does not bypass RLS" % (path, table))
    return problems


SELF_TEST_DUMP = """--
-- PostgreSQL database dump
--
COPY public.users (id, email) FROM stdin;
1\ta@example.com
2\tb@example.com
\\.
COPY public.orders (id) FROM stdin;
1
\\.
COPY public.wallet_transactions (id) FROM stdin;
1
\\.
"""

EMPTY_DUMP = """COPY public.users (id, email) FROM stdin;
\\.
COPY public.orders (id) FROM stdin;
\\.
COPY public.wallet_transactions (id) FROM stdin;
\\.
"""


def self_test():
    import os
    import tempfile
    failures = []

    def case(name, body, min_bytes, expect_ok, required=REQUIRED):
        path = os.path.join(tempfile.mkdtemp(), "dump.sql")
        open(path, "w").write(body)
        problems = check(path, min_bytes, required)
        if expect_ok and problems:
            failures.append("%s: expected pass, got %r" % (name, problems))
        if not expect_ok and not problems:
            failures.append("%s: expected failure, got a pass" % name)
        return problems

    case("populated dump passes", SELF_TEST_DUMP, 10, True)
    p = case("empty dump fails", EMPTY_DUMP, 10, False)
    if p and not any("copied 0 rows" in x for x in p):
        failures.append("empty dump: failure did not name the empty tables: %r" % p)
    p = case("truncated dump fails", SELF_TEST_DUMP, 10 ** 6, False)
    if p and not any("below the" in x for x in p):
        failures.append("truncated dump: failure did not name the byte floor: %r" % p)
    p = case("missing table fails", "COPY public.users (id) FROM stdin;\n1\n\\.\n", 5, False)
    if p and not any("missing from the dump" in x for x in p):
        failures.append("missing table: failure did not name it: %r" % p)
    p = case("unreadable file fails", "", 10, False, required=("users",))
    case("one required table, present", "COPY public.users (id) FROM stdin;\n1\n\\.\n", 5,
         True, required=("users",))

    for f in failures:
        print("self-test FAIL %s" % f)
    print("self-test: %d cases, %d failures" % (8, len(failures)))
    return 1 if failures else 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--file", help="the dump to check")
    parser.add_argument("--min-bytes", type=int, default=1024 * 1024,
                        help="a dump smaller than this is refused (default 1 MiB)")
    parser.add_argument("--require", default=",".join(REQUIRED),
                        help="comma-separated tables that must carry rows")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)
    if args.self_test:
        return self_test()
    if not args.file:
        parser.error("--file is required unless --self-test is given")
    required = tuple(t.strip() for t in args.require.split(",") if t.strip())
    problems = check(args.file, args.min_bytes, required)
    for problem in problems:
        print("REFUSED %s" % problem, file=sys.stderr)
    if problems:
        return 1
    counts = row_counts(open(args.file, encoding="utf-8", errors="replace").read())
    print("ok: %s carries %s" % (args.file, ", ".join(
        "%s=%d" % (t, counts[t]) for t in required)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
