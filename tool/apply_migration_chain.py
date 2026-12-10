#!/usr/bin/env python3
"""Apply the whole migration directory in numeric order, one transaction per file.

`supabase db start` applies migrations by walking supabase/migrations in filename
order, and that walk is text, not arithmetic: `1000_x.sql` sorts between
`000_baseline.sql` and `215_y.sql`, so a four-digit number is applied before every
three-digit one. The failure that produces names a precondition deep inside
whichever migration it should have followed - job 146305204308 applied
000_baseline.sql, then 1004_admin_upsert_product_nullable_stock.sql, then
215_accept_order_ride_propagation.sql, and stopped at 967 on a policy pin that
1004 had moved.

This is the other half of that. tool/start_local_db.sh boots the stack with the
directory staged away, puts it back, and calls this. The order here is the number,
then the name, never the filename.

Each file gets the batch tool/apply_migration.py writes for production - the
advisory lock, the in-transaction re-check of the registry, the file, the registry
row, COMMIT - because the database CI tests has to be the database the applier
builds, or the tests are evidence about a different database.

The exception is the files that carry their own BEGIN/COMMIT: 58 of them, the
baseline among them, and the applier refuses them by design, because it cannot put
the registry row inside a transaction the file closes itself. The CLI applied those
as they are and recorded them after their COMMIT, and this does the same, so the
database gets the treatment it has always had for them. A failure here fails the
job and the whole database is discarded, so there is no half-applied state for the
registry to disagree with.

The registry table is created here when the CLI did not get to create it, in
production's shape (version text primary key, statements text[], name text). One
psql process for the whole chain: psql runs each file's transaction as it reaches
it, and prints one `chain: applying n/total <file>` line first, so the run's log is
the order that ran.
"""

import argparse
import fcntl
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import apply_migration as am

# The CLI's own pattern, the same string tool/check_migration_filenames.py mirrors
# from CLI 3.2.0. 424a and 424b do not match it and the CLI never applied them, so
# this applies exactly the set the CLI applied - the ordering is the only thing
# that changes here, and a change of set would be a second change hiding in this one.
CLI_APPLIED_RE = re.compile(r"^(\d+)_[^/]*\.sql$")

DEFAULT_TARGET = "postgresql://postgres:postgres@127.0.0.1:54322/postgres"

LEDGER_BOOTSTRAP = (
    "CREATE SCHEMA IF NOT EXISTS supabase_migrations;\n"
    "CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (\n"
    "  version text NOT NULL PRIMARY KEY,\n"
    "  statements text[],\n"
    "  name text\n"
    ");\n"
)


def make_stdout_blocking():
    """A step's stdout on a hosted runner is a non-blocking pipe.

    A write that cannot complete raises BlockingIOError, and Python turns that into
    exit code 120 when it flushes at shutdown: job 146380281915 failed that way after
    the chain had applied all 427 migrations. Blocking writes wait for the reader
    instead, which is what a log wants.
    """
    try:
        flags = fcntl.fcntl(sys.stdout.fileno(), fcntl.F_GETFL)
        fcntl.fcntl(sys.stdout.fileno(), fcntl.F_SETFL, flags & ~os.O_NONBLOCK)
    except (OSError, ValueError):
        pass


def chain_files(directory):
    """(applied, skipped): [(number, name, path)] in the order this applies them."""
    directory = Path(directory)
    applied, skipped = [], []
    for path in sorted(directory.glob("*.sql")):
        match = CLI_APPLIED_RE.match(path.name)
        if match:
            applied.append((int(match.group(1)), path.name, path))
        else:
            skipped.append(path.name)
    applied.sort(key=lambda row: (row[0], row[1]))
    numbers = [row[0] for row in applied]
    duplicates = sorted({number for number in numbers if numbers.count(number) > 1})
    if duplicates:
        raise SystemExit(
            "chain: two files claim number(s) %s; tool/check_migration_numbers.py "
            "names them, and no order between two files of one number is a fix"
            % duplicates)
    if not applied or numbers != sorted(numbers):
        raise SystemExit(
            "chain: refusing an empty chain or one that is not ascending by number: %s"
            % numbers)
    return applied, skipped


def owns_transaction(migration):
    """True when the file opens or ends its own transaction.

    The applier's own parser answers this, not a second regex here: a regex would
    drift from tool/apply_migration.py's definition of the same thing, and the drift
    would be silent in one direction. A file that does not parse raises, which is
    the applier's refusal too.
    """
    pglast, transaction_stmt = am.require_pglast()
    control, statements = am.transaction_control(pglast, transaction_stmt,
                                                 migration.text)
    if statements == 0:
        raise SystemExit("chain: %s has no statements: a migration that does nothing "
                         "reads exactly like a migration that worked" % migration.name)
    return bool(control)


def record_statement(migration):
    """The registry row, for a file that has already committed its own work."""
    tag = am.dollar_tag("migration_body_%s" % migration.version,
                        migration.recorded_text)
    return ("INSERT INTO %s (version, name, statements) VALUES (%s, %s, "
            "ARRAY[%s%s%s]);\n"
            % (am.LEDGER, am.sql_literal(migration.version),
               am.sql_literal(migration.name), tag, migration.recorded_text, tag))


# Invariant asserts the chain calls after every migration. A numbered migration can establish an
# invariant but cannot keep it: 1309 installs a function that asserts the default-ACL invariant and
# calls it once, at install, and the next migration that re-issues default grants walks straight
# past it. Re-asserting an invariant from inside another numbered migration is the wrong shape -
# one migration that re-checks what another established - so the check lives here instead, in the
# build, and runs after every file.
#
# The names are NOT hardcoded: they live in tool/chain_invariant_asserts.txt, one bare function name
# per line, so a rename is a line in that file and not an edit to this script. A listed function
# that does not exist after a migration FAILS the build rather than being skipped - a hook that
# silently does nothing is the defect shape this file keeps closing.
INVARIANT_LIST = Path(__file__).with_name("chain_invariant_asserts.txt")
INVARIANT_NAME = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)?$")
INVARIANT_LINE = re.compile(r"^(\d{3,4})\s+([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)?)$")


def read_invariants(path=INVARIANT_LIST):
    """The assert functions to call, each with the migration number that installs it.

    A line is `<migration number> <function name>`. The number is not decoration: an assert is only
    expected to exist from the migration that creates it onwards, so below that number it is not run
    and its absence is not a failure. Without the number, the first entry would fail the build after
    000_baseline - asserting an invariant against a database that predates its definition - and the
    hook would be unusable on the day it landed.
    """
    if not path.exists():
        return []
    entries = []
    for number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        match = INVARIANT_LINE.match(line)
        if not match:
            raise SystemExit("%s:%d: %r is not `<migration number> <function name>`. "
                             "One entry per line, e.g. `1313 public._1313_default_acl_invariant`"
                             % (path, number, line))
        entries.append((int(match.group(1)), match.group(2)))
    return entries


def migration_number(name):
    """The leading number of a migration file stem, or None when it has none."""
    match = re.match(r"^(\d+)", name or "")
    return int(match.group(1)) if match else None


def invariants_at(invariants, after):
    """The entries that are expected to exist after the migration named `after`."""
    number = migration_number(after)
    if number is None:
        return []
    return [entry for entry in invariants if entry[0] <= number]


def invariant_call(name, after):
    """SQL that calls one invariant assert after one migration, and stops the build if it cannot.

    The \\warn marker names the migration, so a red run says "the invariant broke after 1313"
    rather than "a migration failed" - the log line and the failure line carry the same name.
    """
    call = name + "()"
    return ("\\warn chain: invariant %s after %s\n"
            "DO $chain_invariant$\n"
            "BEGIN\n"
            "  IF to_regprocedure('%s') IS NULL THEN\n"
            "    RAISE EXCEPTION 'chain invariant %s is listed in tool/chain_invariant_asserts.txt "
            "but no function %s exists after %s - it is not being checked, so the build stops here'"
            ";\n"
            "  END IF;\n"
            "  PERFORM %s;\n"
            "END\n"
            "$chain_invariant$;\n\n"
            % (name, after, call, name, call, after, call))


def append_invariants(parts, invariants, after):
    """Append one call per invariant that is due after this migration. Split out so it has a test."""
    for _number, name in invariants_at(invariants, after):
        parts.append(invariant_call(name, after))
    return parts


def script_for(migrations, invariants=()):
    """(the one script psql runs, how many files carry their own transaction)."""
    parts = [LEDGER_BOOTSTRAP]
    total = len(migrations)
    own = 0
    for index, migration in enumerate(migrations, 1):
        # \\warn, not \\echo: psql -q swallows \\echo, and without -q psql prints a
        # command tag for every statement in the chain, which is tens of thousands of
        # lines of noise. \\warn writes the marker to stderr, which -q leaves alone.
        parts.append("\\warn chain: applying %d/%d %s\n"
                     % (index, total, migration.name))
        if owns_transaction(migration):
            own += 1
            parts.append(migration.text.rstrip("\n") + "\n\n"
                         + record_statement(migration))
        else:
            parts.append(am.build_batch(migration))
        # After the file's own transaction, never inside it: an assert inside the migration's
        # transaction would be rolled back with it and would report on a state nobody keeps.
        append_invariants(parts, invariants, migration.name)
    return "".join(parts), own


def self_test():
    """The hook's own tests: the list parses, a bad line is refused, and the range rule holds."""
    failures = 0

    def check(label, ok, detail=""):
        nonlocal failures
        if ok:
            print("self-test ok: " + label)
        else:
            failures += 1
            print("self-test FAIL: %s%s" % (label, (" - " + detail) if detail else ""))

    with tempfile.TemporaryDirectory() as tmp:
        good = Path(tmp) / "good.txt"
        good.write_text("# a comment\n\n1313 public._1313_default_acl_invariant\n"
                        "1400 public._1400_other\n", encoding="utf-8")
        entries = read_invariants(good)
        check("two entries read out of a list with a comment and a blank line",
              entries == [(1313, "public._1313_default_acl_invariant"), (1400, "public._1400_other")],
              repr(entries))

        bad = Path(tmp) / "bad.txt"
        bad.write_text("1313 public._ok\nDROP TABLE platform_settings;\n", encoding="utf-8")
        try:
            read_invariants(bad)
            check("a line that is not an entry is refused", False, "it was accepted")
        except SystemExit:
            check("a line that is not an entry is refused", True)

        unnamed = Path(tmp) / "unnamed.txt"
        unnamed.write_text("public._no_number\n", encoding="utf-8")
        try:
            read_invariants(unnamed)
            check("an entry with no migration number is refused", False, "it was accepted")
        except SystemExit:
            check("an entry with no migration number is refused", True)

        check("a missing list reads as no invariants",
              read_invariants(Path(tmp) / "absent.txt") == [], "it did not")

    # The range rule, which is what stops the hook asserting an invariant against a database that
    # predates its definition: below its migration number the entry is not run at all.
    entries = [(1313, "public._1313_default_acl_invariant")]
    check("an entry is not run before the migration that installs it",
          invariants_at(entries, "1312_something.sql") == [], "it ran early")
    check("an entry runs at its own migration",
          invariants_at(entries, "1313_default_acl.sql") == entries, "it did not run")
    check("an entry runs after its migration",
          invariants_at(entries, "1400_later.sql") == entries, "it did not run")

    # The reviewer's case: a two-file chain with one entry. The call must appear after the SECOND
    # file and only there, which pins the ordering so a later edit cannot move it inside a
    # transaction or ahead of the file that creates the function.
    import types
    def fake(number, name):
        return types.SimpleNamespace(path=Path(name), version=str(number), name=name,
                                     digits=number, text="SELECT 1;\n",
                                     recorded_text="SELECT 1;\n")
    script, _own = script_for([fake(1312, "1312_early.sql"), fake(1400, "1400_late.sql")],
                              entries)
    first = script.index("chain: applying 1/2 1312_early.sql")
    second = script.index("chain: applying 2/2 1400_late.sql")
    call = script.find("chain: invariant public._1313_default_acl_invariant")
    check("a two-file chain emits the call once", script.count("chain: invariant") == 1,
          "count was %d" % script.count("chain: invariant"))
    check("the call is after the second file, not the first",
          call > second > first, "first=%d second=%d call=%d" % (first, second, call))

    parts = append_invariants([], entries, "1313_x.sql")
    joined = "".join(parts)
    check("one call per invariant", joined.count("$chain_invariant$") == 2, joined[:200])
    check("the call names the migration it runs after", "after 1313_x.sql" in joined)
    check("a listed function that is absent raises rather than skipping",
          "to_regprocedure('public._1313_default_acl_invariant()') IS NULL" in joined
          and "RAISE EXCEPTION" in joined)
    check("the assert is performed", "PERFORM public._1313_default_acl_invariant();" in joined)
    check("the marker names the invariant and the migration",
          "chain: invariant public._1313_default_acl_invariant after 1313_x.sql" in joined)

    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    print("self-test: 14 case(s) ok")
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target",
                        default=os.environ.get("CHAIN_TARGET", DEFAULT_TARGET),
                        help="postgresql://user@host:5432/db; the local stack by default")
    parser.add_argument("--dir", default=str(am.MIGRATIONS_DIR))
    parser.add_argument("--print-order", action="store_true",
                        help="print the order and apply nothing")
    parser.add_argument("--self-test", action="store_true",
                        help="test the invariant hook and exit")
    parser.add_argument("--check", action="store_true",
                        help="build the script and report it, connecting to nothing")
    args = parser.parse_args(argv)
    if args.self_test:
        return self_test()
    make_stdout_blocking()

    applied, skipped = chain_files(args.dir)
    print("chain: %d migration(s) in numeric order, %s .. %s"
          % (len(applied), applied[0][1], applied[-1][1]))
    if skipped:
        print("chain: %d file(s) the CLI pattern does not apply, left unapplied: %s"
              % (len(skipped), ", ".join(skipped)))
    if args.print_order:
        for index, (_number, name, _path) in enumerate(applied, 1):
            print("  %4d/%4d %s" % (index, len(applied), name))
        return 0

    # check_transactions is False because the files that carry their own BEGIN/COMMIT
    # would be refused here, and this tool is the thing that decides what to do with
    # them: owns_transaction asks the same parser the same question, per file.
    migrations = am.resolve_all([str(row[2]) for row in applied],
                                allow_uncommitted=True, check_transactions=False)
    invariants = read_invariants()
    print("chain: %d invariant assert(s) listed%s"
          % (len(invariants), "" if invariants else
             " - none in tool/chain_invariant_asserts.txt, so nothing is re-checked"))
    for number, name in invariants:
        print("chain: invariant %s is asserted after every migration from %d onwards" % (name, number))
    script, own = script_for(migrations, invariants)
    print("chain: %d file(s) wrapped with their registry row, %d carrying their own "
          "transaction" % (len(migrations) - own, own))
    if args.check:
        print("chain: script is %d bytes, nothing connected" % len(script))
        return 0

    transport = am.transport_for(args.target)
    database, _server, _user = am.prove_target(transport)

    with tempfile.NamedTemporaryFile("w", suffix=".sql", delete=False,
                                     encoding="utf-8") as handle:
        handle.write(script)
        path = handle.name
    # The order, before it runs: the script is applied top to bottom. The head and the
    # tail are printed rather than all of it - 427 lines of the middle is not evidence
    # of anything the two ends do not show, and this step's log already carries the
    # stack's own output. The \\warn markers below are the same order as psql reached
    # it, on stderr, so a failure names the file it died on.
    plan = ["%d/%d %s" % (index, len(migrations), migration.name)
            for index, migration in enumerate(migrations, 1)]
    for line in plan[:1] + plan[-6:]:
        print("chain: script order " + line)
    if len(plan) > 7:
        print("chain: script order (%d more in the middle)" % (len(plan) - 7))
    try:
        proc = subprocess.run(
            ["psql", transport.url, "-X", "-q", "-v", "ON_ERROR_STOP=1", "-f", path],
            capture_output=True, text=True, timeout=7200)
    finally:
        os.unlink(path)

    printed = [line for line in (proc.stderr or "").splitlines() if line.strip()]
    for line in printed[-10:]:
        print(line)
    if proc.returncode != 0:
        reached = next((line for line in reversed(printed)
                        if line.startswith("chain: applying")),
                       "chain: the failure came before the first file")
        print("chain: FAILED at %s" % reached, file=sys.stderr)
        print((proc.stderr or "").strip()[:4000], file=sys.stderr)
        return 1
    print("chain: applied %d migration(s) to database %s" % (len(migrations), database))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
