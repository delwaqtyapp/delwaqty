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

A run that stops can be resumed by running it again: the ledger is read first and
the versions it already holds are dropped from the plan, so a re-run starts at the
first unapplied file instead of dying on the first applied one.

That is true for the files the applier wraps. The 58 files that carry their own
BEGIN/COMMIT are not atomic with their registry row - the row is written after
their COMMIT - so a crash between the two leaves their work applied and unrecorded.
A resume cannot tell that state from "not yet applied": it re-runs the file, and
the file's own statements decide what happens next.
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


def already_recorded(transport, migrations):
    """{version: recorded name} for the files the ledger already holds.

    The pre-pass exists so a re-run never reaches the guard inside a batch with a
    version an earlier run of this same chain recorded. That guard is the safety
    net for a writer this process cannot see; it is not the resume mechanism, and
    using it as one stops the chain at the first file instead of the first
    unapplied one.

    A ledger that does not exist yet records nothing: that is the fresh database
    case, where LEDGER_BOOTSTRAP creates the table in the same run.
    """
    present = am.read(
        transport,
        "SELECT to_regclass(%s) IS NOT NULL" % am.sql_literal(am.LEDGER),
        read_only=True,
    )
    if not present or present[0][0] in ("f", False, "", None):
        return {}
    rows = am.recorded(transport, [migration.version for migration in migrations],
                       read_only=True)
    return {version: value[0] for version, value in rows.items()}


def script_for(migrations):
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
    return "".join(parts), own


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target",
                        default=os.environ.get("CHAIN_TARGET", DEFAULT_TARGET),
                        help="postgresql://user@host:5432/db; the local stack by default")
    parser.add_argument("--dir", default=str(am.MIGRATIONS_DIR))
    parser.add_argument("--print-order", action="store_true",
                        help="print the order and apply nothing")
    parser.add_argument("--check", action="store_true",
                        help="build the script and report it, connecting to nothing")
    args = parser.parse_args(argv)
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
    script, own = script_for(migrations)
    print("chain: %d file(s) wrapped with their registry row, %d carrying their own "
          "transaction" % (len(migrations) - own, own))
    if args.check:
        print("chain: script is %d bytes, nothing connected" % len(script))
        return 0

    transport = am.transport_for(args.target)
    database, _server, _user = am.prove_target(transport)

    recorded = already_recorded(transport, migrations)
    if recorded:
        print("chain: %d of %d already recorded in %s"
              % (len(recorded), len(migrations), am.LEDGER))
    pending = [migration for migration in migrations
               if migration.version not in recorded]
    if not pending:
        print("chain: nothing to apply to database %s" % database)
        return 0
    if recorded:
        print("chain: resuming at %s" % pending[0].name)
        for migration in pending:
            if owns_transaction(migration):
                print("chain: %s carries its own BEGIN/COMMIT, so its registry row "
                      "is written after its commit: a missing row does not prove the "
                      "file did not run. If it errors, check whether its work is "
                      "already there before changing anything." % migration.name)
        migrations = pending
        script, own = script_for(migrations)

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
