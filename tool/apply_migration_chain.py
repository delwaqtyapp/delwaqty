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
import urllib.parse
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


def script_for(migrations):
    """(the one script psql runs, the files that carry their own transaction)."""
    parts = [LEDGER_BOOTSTRAP]
    total = len(migrations)
    own = []
    for index, migration in enumerate(migrations, 1):
        # \\warn, not \\echo: psql -q swallows \\echo, and without -q psql prints a
        # command tag for every statement in the chain, which is tens of thousands of
        # lines of noise. \\warn writes the marker to stderr, which -q leaves alone.
        parts.append("\\warn chain: applying %d/%d %s\n"
                     % (index, total, migration.name))
        if owns_transaction(migration):
            own.append(migration)
            parts.append(migration.text.rstrip("\n") + "\n\n"
                         + record_statement(migration))
        else:
            parts.append(am.build_batch(migration))
    return "".join(parts), own


# A local stack is the only target this tool can establish as disposable: start_local_db.sh
# builds it to run this chain and nothing else reads it. Anything else is a database
# somebody means to keep, and the files that own their transaction are where that matters.
LOCAL_HOSTS = {"127.0.0.1", "localhost", "::1", "[::1]"}


def disposable_target(target):
    """(bool, why) - can this target be thrown away if the run goes wrong?"""
    if target.startswith("project:"):
        return False, "the management API route, where this tool cannot run psql at all"
    parts = urllib.parse.urlsplit(target)
    socket_dir = (urllib.parse.parse_qs(parts.query).get("host") or [""])[0]
    if socket_dir.startswith("/"):
        return True, "a unix socket directory (%s)" % socket_dir
    host = parts.hostname or ""
    if host in LOCAL_HOSTS:
        return True, "a local host (%s)" % host
    return False, "host %s, which is not this machine" % (host or "(none)")


def own_transaction_refusal(own, total, target, why):
    """The sentence a target that owns its transaction has to be refused with."""
    return (
        "chain: refused: %(n)d file(s) on this chain own their transaction: %(names)s.\n"
        "The registry row for those files is written after the file commits, in a second\n"
        "transaction, so a failure between the two leaves the schema applied and no row\n"
        "written, and the next run sees a number above the high-water and applies the file\n"
        "again. That is safe on a database that will be discarded and not safe on one that\n"
        "will not. This target is %(target)s - %(why)s - which this tool cannot establish as\n"
        "disposable.\n"
        "If you mean it, pass --allow-own-transaction: it accepts that window for those\n"
        "%(n)d file(s), and prints this sentence again when it is used. The per-file\n"
        "guarantee rests on psql running the whole script in one session with\n"
        "ON_ERROR_STOP=1, which this tool does in one process; where an apply goes through\n"
        "the management API instead, the applier's assertion that a request runs in one\n"
        "session is unverified, and the two cases are not equally proven. This tool's own\n"
        "header counts 58 files in the tree that carry their own BEGIN/COMMIT, and %(n)d of\n"
        "this chain's %(t)d files are among them."
        % {"n": len(own), "names": ", ".join(m.path.name for m in own), "target": target,
           "why": why, "t": total})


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
    parser.add_argument("--allow-own-transaction", action="store_true",
                        help="apply a chain that contains files opening and closing their "
                             "own transaction, accepting that their registry row is written "
                             "after the file commits. No environment variable sets this and "
                             "nothing defaults it on")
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
          "transaction" % (len(migrations) - len(own), len(own)))
    if args.check:
        for migration in own:
            print("chain: owns its transaction: %s" % migration.name)
        print("chain: script is %d bytes, nothing connected" % len(script))
        return 0

    established, why = disposable_target(args.target)
    if own and not established and not args.allow_own_transaction:
        raise SystemExit(own_transaction_refusal(own, len(migrations), args.target, why))
    if own and args.allow_own_transaction:
        print(own_transaction_refusal(own, len(migrations), args.target, why))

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
