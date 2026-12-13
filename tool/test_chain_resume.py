"""The refusal-and-resume test for tool/apply_migration_chain.py.

Needs a database. Run it against a scratch one, never a target that matters:

    PGURL=postgresql://postgres@127.0.0.1:5432/scratch python3 tool/test_chain_resume.py

What it proves, and why each half matters:

1. A chain that dies in the middle leaves a prefix, not a half. The three files below
   are applied in order; the second raises after its own BEGIN, so with the splice its
   work and its registry row both roll back. Afterwards file 1 is applied AND recorded,
   file 2 is neither, file 3 has not been attempted.
2. A re-run resumes rather than replays. The gate treats file 1 - recorded with the
   identical text - as a resume, and applies 2 and 3. Without that distinction the
   re-run would refuse at file 1 and the batch could never be finished.

The second half is the one that cannot be tested without a database: the gate's
decision is unit-tested against a stub, but "the work rolled back with the row" is a
claim about PostgreSQL, not about this code.
"""

import os
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import apply_migration as am          # noqa: E402
import apply_migration_chain as ch    # noqa: E402

FILES = {
    "9000_chain_test_first.sql": (
        "CREATE TABLE IF NOT EXISTS public._chain_test_first (i int);\n"
    ),
    "9001_chain_test_second.sql": (
        "BEGIN;\n"
        "CREATE TABLE IF NOT EXISTS public._chain_test_second (i int);\n"
        "DO $$ BEGIN RAISE EXCEPTION 'chain test: deliberate failure'; END $$;\n"
        "COMMIT;\n"
    ),
    "9002_chain_test_third.sql": (
        "CREATE TABLE IF NOT EXISTS public._chain_test_third (i int);\n"
    ),
}

FIXED_SECOND = (
    "BEGIN;\n"
    "CREATE TABLE IF NOT EXISTS public._chain_test_second (i int);\n"
    "COMMIT;\n"
)


def write(directory, second_text):
    paths = []
    for name, text in FILES.items():
        path = Path(directory) / name
        path.write_text(second_text if name.startswith("9001") else text,
                        encoding="utf-8")
        paths.append(path)
    return paths


def apply(paths, url):
    """Run the chain exactly as the tool does: gate, pending list, one script, psql.

    It calls ch.build_run(), the same function main() calls, rather than script_for()
    on the whole chain. The first version of this test built the script itself and
    passed its gate checks while the applier still assembled every file - the test was
    exercising a path the tool does not take.
    """
    transport = am.transport_for(url)
    migrations = [am.Migration(path, check_transactions=False) for path in paths]
    _hw, _to_apply, _divergent, refusals, pending, script, _own = ch.build_run(
        transport, migrations)
    print("  [%d file(s) to apply: %s]"
          % (len(pending), ", ".join(m.name for m in pending) or "none"))
    if refusals:
        return 1, "refused: " + "; ".join("%s: %s" % (m.name, reason)
                                          for m, reason in refusals)
    if not pending:
        return 0, "nothing to apply: every file is already recorded"
    with tempfile.NamedTemporaryFile("w", suffix=".sql", delete=False,
                                     encoding="utf-8") as handle:
        handle.write(script)
        name = handle.name
    try:
        proc = subprocess.run(
            ["psql", url, "-X", "-q", "-v", "ON_ERROR_STOP=1", "-f", name],
            capture_output=True, text=True, timeout=600)
    finally:
        os.unlink(name)
    return proc.returncode, (proc.stderr or "")


def query(url, sql):
    proc = subprocess.run(["psql", url, "-X", "-q", "-t", "-A", "-c", sql],
                          capture_output=True, text=True, timeout=120)
    if proc.returncode != 0:
        raise SystemExit("psql read failed: %s" % (proc.stderr or "").strip()[:400])
    return [line for line in proc.stdout.splitlines() if line.strip()]


def main(argv):
    url = os.environ.get("PGURL") or (argv[0] if argv else "")
    if not url:
        raise SystemExit("set PGURL to a scratch database, e.g. "
                         "PGURL=postgresql://postgres@127.0.0.1:5432/scratch")

    # The shared harness cluster is SQL_ASCII, where length() counts bytes and on a
    # UTF8 cluster it counts characters - the same md5, a different number, and nothing
    # in the output says which. This test does not compare lengths, but a cluster that
    # is not UTF8 is still not the cluster a pin should be measured on, so it refuses
    # rather than run and look fine.
    encoding = query(url, "SELECT pg_encoding_to_char(encoding) FROM pg_database "
                          "WHERE datname = current_database()")
    if encoding != ["UTF8"]:
        raise SystemExit("this target's encoding is %r, not UTF8. Pins measured here "
                         "would be byte counts. Create a cluster with initdb -E UTF8 "
                         "and point PGURL at that." % (encoding,))

    failures = []

    def check(name, ok, detail=""):
        print("%s %s%s" % ("ok  " if ok else "FAIL", name,
                           "" if ok else "  [%s]" % detail))
        if not ok:
            failures.append(name)

    for table in ("_chain_test_first", "_chain_test_second", "_chain_test_third"):
        query(url, "DROP TABLE IF EXISTS public.%s" % table)
    query(url, "CREATE SCHEMA IF NOT EXISTS supabase_migrations")
    query(url, "CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations "
               "(version text PRIMARY KEY, name text, statements text[])")
    query(url, "DELETE FROM supabase_migrations.schema_migrations "
               "WHERE version LIKE '900%'")

    with tempfile.TemporaryDirectory() as directory:
        # 1. The chain dies in the middle.
        paths = write(directory, FILES["9001_chain_test_second.sql"])
        rc, err = apply(paths, url)
        check("a chain whose second file raises exits non-zero", rc != 0, err[-300:])
        recorded = query(url, "SELECT version FROM supabase_migrations.schema_migrations "
                              "WHERE version LIKE '900%' ORDER BY version")
        check("the first file is recorded", recorded == ["9000"], str(recorded))
        tables = query(url, "SELECT to_regclass('public._chain_test_second') IS NULL")
        check("the failed file's work rolled back with its row",
              tables == ["t"], str(tables))
        tables = query(url, "SELECT to_regclass('public._chain_test_third') IS NULL")
        check("the third file was not attempted", tables == ["t"], str(tables))

        # 2. The same chain, with the failing file fixed, resumes.
        paths = write(directory, FIXED_SECOND)

        # The decision is captured HERE - the registry holds 9000 and not 9001 or 9002 -
        # and asserted before the apply consumes it. An assertion that reads a decision
        # after the decision has been used is testing the state it created: the first
        # version of this check ran after the resume, found nothing pending because the
        # resume had applied everything, and failed on its own success.
        migrations = [am.Migration(path, check_transactions=False) for path in paths]
        _hw2, _ta2, _d2, _r2, pending2, script2, _o2 = ch.build_run(
            am.transport_for(url), migrations)
        check("the resume script contains only the files still owed",
              "9000_chain_test_first" not in script2
              and "9001_chain_test_second" in script2,
              "pending=%s" % [m.name for m in pending2])

        rc, err = apply(paths, url)
        check("the resumed chain exits zero", rc == 0, err[-300:])
        recorded = query(url, "SELECT version FROM supabase_migrations.schema_migrations "
                              "WHERE version LIKE '900%' ORDER BY version")
        check("every file is recorded after the resume",
              recorded == ["9000", "9001", "9002"], str(recorded))

        # 3. The gate calls the already-applied file a resume, not a refusal.
        transport = am.transport_for(url)
        migrations = [am.Migration(path, check_transactions=False) for path in paths]
        _hw, to_apply, divergent, refusals = ch.gate(transport, migrations)
        reasons = [reason or "" for _m, reason in to_apply]
        check("the gate refuses nothing on a fully applied chain", not refusals,
              str([(m.name, r) for m, r in refusals]))
        # all() over an empty list is True, so the count is asserted too: without it
        # this check would pass on a gate that returned nothing at all, which is the
        # one failure it exists to catch.
        check("the gate reports the applied files as a resume",
              len(reasons) == 3 and all("recorded" in reason for reason in reasons),
              str(reasons))

    for table in ("_chain_test_first", "_chain_test_second", "_chain_test_third"):
        query(url, "DROP TABLE IF EXISTS public.%s" % table)
    query(url, "DELETE FROM supabase_migrations.schema_migrations "
               "WHERE version LIKE '900%'")

    if failures:
        print("\n%d of the checks failed: %s" % (len(failures), ", ".join(failures)),
              file=sys.stderr)
        return 1
    print("\nall checks passed against %s" % url)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
