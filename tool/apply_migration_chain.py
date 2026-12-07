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

The exception is the files that carry their own BEGIN/COMMIT, the baseline among
them: the applier refuses them by design, because it cannot put the registry row
inside a transaction the file closes itself. The CLI applied those as they are and
recorded them after their COMMIT, and this does the same, so the database gets the
treatment it has always had for them. How many of each there are is deliberately
not written here: the run prints both counts, the files it wraps with their registry
row and the files that carry their own transaction, so the number in the log is the
number the tree produced rather than a number in a sentence that has to be kept true
by hand. A failure here fails the job and the whole database is discarded, so there
is no half-applied state for the registry to disagree with.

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


def transaction_control(migration):
    """[(kind, offset)] from the applier's own parse, not a second regex."""
    pglast, transaction_stmt = am.require_pglast()
    control, _statements = am.transaction_control(pglast, transaction_stmt,
                                                  migration.text)
    return control


def record_statement(migration):
    """The registry row, for a file that has already committed its own work."""
    tag = am.dollar_tag("migration_body_%s" % migration.version,
                        migration.recorded_text)
    return ("INSERT INTO %s (version, name, statements) VALUES (%s, %s, "
            "ARRAY[%s%s%s]);\n"
            % (am.LEDGER, am.sql_literal(migration.version),
               am.sql_literal(migration.name), tag, migration.recorded_text, tag))


def statements_after_last_commit(migration, control):
    """True when the file does work after its last COMMIT.

    The applier's own parse answers it: a statement whose location is past the last
    transaction-control statement is work that runs outside the transaction, and the
    registry row has to come after it rather than before it.
    """
    if not control:
        return False
    last = control[-1][1]
    pglast, _transaction_stmt = am.require_pglast()
    for raw in pglast.parse_sql(migration.text):
        location = int(getattr(raw, "stmt_location", 0) or 0)
        if location > last:
            return True
    return False


def spliced_text(migration, control):
    """The file's text with its registry INSERT placed INSIDE its own transaction.

    A file that opens its own transaction cannot have the row appended after it: the
    work would commit and the INSERT could then fail, leaving an applied file that
    nothing records. So the INSERT goes immediately before the closing COMMIT, and
    both commit together or neither does.

    Anything the parse cannot close unambiguously is refused rather than guessed at.
    Refusing is recoverable; a file applied with its record possibly missing is not.
    """
    kinds = [kind for kind, _offset in control]
    if not kinds or kinds[0] not in ("BEGIN", "START TRANSACTION"):
        raise SystemExit(
            "chain: %s carries transaction control but does not open a transaction "
            "with BEGIN; refusing to guess where its registry row belongs" % migration.name)
    if kinds[-1] != "COMMIT":
        raise SystemExit(
            "chain: %s ends its transaction with %s rather than COMMIT; its registry "
            "row cannot be placed inside the transaction, so it is refused rather "
            "than applied and left unrecorded" % (migration.name, kinds[-1]))
    if any(kind == "COMMIT" for kind in kinds[:-1]):
        raise SystemExit(
            "chain: %s commits more than once (%s); the registry row cannot be placed "
            "in a transaction that is not the last one, so the file is refused"
            % (migration.name, ", ".join(kinds)))
    # A file can commit and then keep going: ADD CONSTRAINT ... NOT VALID then COMMIT
    # then VALIDATE CONSTRAINT is the shape that exists to keep the exclusive lock off
    # the validate scan. Writing the row at that first COMMIT would record the file as
    # applied before the validate ran, and a failed validate would then sit unrecorded
    # forever behind a row that says applied. So the row goes in the LAST transaction
    # the file's work occupies - a new one after those trailing statements when there
    # are any.
    if statements_after_last_commit(migration, control):
        return (migration.text.rstrip("\n") + "\nBEGIN;\n"
                + record_statement(migration) + "COMMIT;\n")
    offset = control[-1][1]
    return (migration.text[:offset] + record_statement(migration)
            + migration.text[offset:])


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
            parts.append(spliced_text(migration, transaction_control(migration))
                         .rstrip("\n") + "\n")
        else:
            parts.append(am.build_batch(migration))
    return "".join(parts), own


OPAQUE_MARKER = "applied via Management API"


def normalised(text):
    """The text with the differences that cannot change behaviour removed.

    Trailing whitespace, blank lines and whole-line comments. Everything else stays,
    because the point of the comparison is to find the files whose current text would
    do something different from the run that is recorded.
    """
    lines = [line.rstrip() for line in text.splitlines()]
    return "\n".join(line for line in lines
                     if line and not line.lstrip().startswith("--"))


EXPECTED_WARNING_RE = re.compile(r"^\s*--\s*expected-warning:\s*(.+?)\s*$")


ADD_COLUMN_RE = re.compile(r"\bADD\s+COLUMN\b", re.IGNORECASE)
VALIDATE_RE = re.compile(r"\bVALIDATE\s+CONSTRAINT\b", re.IGNORECASE)


DROP_DATA_RE = re.compile(
    r"\bDROP\s+(?:COLUMN|TABLE)\s+(?:IF\s+EXISTS\s+)?(?:[a-z_]+\.)?\"?([A-Za-z0-9_]+)\"?",
    re.IGNORECASE)
COUNT_NOTICE_RE = re.compile(r"RAISE\s+NOTICE", re.IGNORECASE)


def rollback_scan(paths):
    """(files examined, notes) for rollbacks that destroy data without counting it.

    The convention, from 1026's rollback: a drop that takes data with it prints what it
    is about to destroy - bounded, with a count of how many more there are - before it
    destroys it, and says afterwards whether anything was lost. A rollback that drops a
    column or a table and never raises a notice is a rollback nobody can tell from one
    that had nothing to drop. Advisory only: the shape is legal, the silence is not.
    """
    examined, notes = 0, []
    for path in paths:
        path = Path(path)
        if path.suffix != ".sql":
            continue
        examined += 1
        text = path.read_text(encoding="utf-8", errors="replace")
        targets = [m.group(1) for m in DROP_DATA_RE.finditer(text)]
        # A drop of a recovery object is not a drop of data: the `_<number>_` tables are
        # this repository's own scratch records, and 449's only match is one of those.
        real = [name for name in targets
                if not name.startswith("_") and not name.startswith("pg_temp")]
        if real and not COUNT_NOTICE_RE.search(text):
            notes.append((path.name,
                          "drops a column or table and raises no NOTICE: nothing says "
                          "what it destroyed or whether anything was lost"))
    return examined, notes


def lock_notes(migrations):
    """Advisory notes about shapes that claim a benefit they cannot get.

    ADD COLUMN takes ACCESS EXCLUSIVE, and a transaction that holds a stronger lock on
    an object cannot take a weaker one instead - so a VALIDATE CONSTRAINT in the same
    transaction runs under ACCESS EXCLUSIVE too, and every insert waits for the scan.
    The shape is not wrong, the header usually is: it says the pattern shortens the
    lock. Advisory, never a failure - the lock is long, not incorrect.
    """
    return lock_scan(migrations)[1]


def lock_scan(migrations):
    """(files examined, notes). The count is printed so silence is never the report.

    A check that only speaks when it matches cannot be told apart from a check that
    did not look. "0 matched of 433" is a statement; saying nothing is an absence
    dressed as a clean result.
    """
    notes = []
    for migration in migrations:
        if ADD_COLUMN_RE.search(migration.text) and VALIDATE_RE.search(migration.text):
            notes.append((migration.name,
                          "adds a column and validates a constraint in one file: the "
                          "validate runs under the ACCESS EXCLUSIVE the ADD COLUMN "
                          "took, so the pattern does not shorten the lock"))
    return len(migrations), notes


def declared_warnings(migrations):
    """[(file, line number, exact warning text)] declared in the files themselves.

    A warning that fails the run is right by default, and a rule with no escape gets a
    bypass and then gets ignored. So the escape lives next to the statement that
    produces the warning, as a comment in the file, where a reviewer sees it:

        -- expected-warning: no privileges could be revoked for "public.x"

    The text is matched literally, so an unrelated warning from the same statement is
    still a failure.
    """
    found = []
    for migration in migrations:
        for number, line in enumerate(migration.text.splitlines(), 1):
            match = EXPECTED_WARNING_RE.match(line)
            if match:
                found.append((migration.name, number, match.group(1)))
    return found


def classify_warnings(lines, declared):
    """(expected, unexpected), each [(warning line, declaration or None)]."""
    expected, unexpected = [], []
    for line in lines:
        hit = next((d for d in declared if d[2] in line), None)
        (expected if hit else unexpected).append((line, hit))
    return expected, unexpected


def registry_state(transport, migrations):
    """(high-water, {version: (md5, text)}) for every row on this target.

    The text comes back too, not only its hash: a file whose recorded text differs is
    classified by comparing the two, and a hash cannot say whether the difference is a
    blank line or a changed grant.
    """
    hw = am.high_water(transport)
    rows = transport.rows(
        "SELECT version, md5(statements[1]), statements[1] FROM %s" % am.LEDGER)
    recorded = {}
    for row in rows:
        version = str(row[0])
        md5 = row[1] if len(row) > 1 else None
        text = row[2] if len(row) > 2 else None
        recorded[version] = (md5, text)
    return hw, recorded


def gate(transport, migrations):
    """(high-water, to_apply, divergent, refusals). Nothing runs until this answers.

    Three sets, and only the last changes the exit code:
    - to_apply: pending files, plus the ones already recorded (with identical text or
      with no text kept) that are skipped as a resume;
    - divergent: applied, and the file has been edited since. Reported by name and
      skipped. Refusing to run again is right; aborting the chain for it is not;
    - refusals: pending files that cannot apply here. These stop the run before
      anything is written.


    Strict, with no opt-out: a file in the batch that will not apply fails the run
    before anything is written. The one thing that is not a failure is a file
    already recorded with the identical text - that is a resume, not a skip, and
    without the distinction a re-run after a mid-chain failure would refuse at the
    first applied file and the batch could never be resumed at all.
    """
    hw, recorded = registry_state(transport, migrations)
    to_apply, divergent, refusals = [], [], []
    for migration in migrations:
        if migration.version in recorded:
            recorded_md5, recorded_text = recorded[migration.version]
            if recorded_text and OPAQUE_MARKER in str(recorded_text):
                # A writer that kept an input fingerprint instead of the file. The
                # input can be checked against the tree; the outcome cannot be checked
                # at all, and comparing an input is not verifying a result. Fails
                # closed: a chain that extends this row refuses.
                refusals.append((migration,
                                 "recorded by a writer that kept only an input hash "
                                 "(%s); the outcome is unverifiable" % OPAQUE_MARKER))
            elif recorded_md5 is None:
                # A row with no statements is still a row. Production has 315 of 557
                # like that - the CLI leaves the column NULL and later writers left it
                # NULL again above 675 - so "no text" cannot mean "not applied". The
                # row is the record; the text is a bonus when it exists.
                to_apply.append((migration,
                                 "already recorded with no text kept: resumed, not applied again"))
            elif recorded_md5 == migration.md5:
                to_apply.append((migration, "already recorded with identical text: resumed, not applied again"))
            else:
                # Applied, and the file has been edited since. That file must not run
                # again, but it must not stop the chain either: 28 of production's 227
                # text-bearing rows are in this state, so aborting on them would make
                # the tool unusable on the database it exists to guard. Reported by
                # name, skipped, exit code untouched.
                kind = ("cosmetic" if normalised(migration.text)
                        == normalised(str(recorded_text or "")) else "substantive")
                divergent.append((migration,
                                  "recorded text differs from the file: applied, and "
                                  "the file was edited after it ran (%s divergence)"
                                  % kind))
        elif migration.digits <= hw:
            refusals.append((migration,
                             "at or below the registry high-water %d" % hw))
        else:
            to_apply.append((migration, None))
    return hw, to_apply, divergent, refusals


def pending_files(to_apply):
    """The files that will actually run: the ones the gate did not classify.

    A file the gate calls a resume must not be put in the script: every file carries a
    guard that refuses a version already recorded, so including it makes the re-run die
    at its first applied file and the resume never reaches the rest.
    """
    return [migration for migration, reason in to_apply if reason is None]


def build_run(transport, migrations):
    """(hw, to_apply, divergent, refusals, pending, script, own).

    The tool's whole decision, in one place: the gate reads the registry, pending_files
    drops the files it classified, and the script is built from what is left. main()
    and tool/test_chain_resume.py both call this, so the test cannot pass on a path the
    tool does not take.

    Keep it that way. A test that calls the decision function and then builds its own
    script tests the decision twice and the wiring never - which is exactly what
    happened here: the gate's lines read correctly while the applier still assembled
    the whole chain, because the test had built the script itself. Any fast path that
    constructs a script without going through this function reopens that hole, and the
    test will not notice.
    """
    hw, to_apply, divergent, refusals = gate(transport, migrations)
    pending = pending_files(to_apply)
    if refusals or not pending:
        return hw, to_apply, divergent, refusals, pending, "", 0
    script, own = script_for(pending)
    return hw, to_apply, divergent, refusals, pending, script, own


def reconcile(transport, migrations):
    """Files in this chain with no registry row. 0 when every one is recorded.

    This is a CHECK, not a cover for a known hole: after the splice every file in the
    tree carries its registry row inside a transaction, so a fresh apply records
    everything. It exists because a target can already be in a bad state - a chain
    that died before this change, or a run of the old raw runner - and a read that
    names the unrecorded files is the only way to find that out without applying
    anything. It runs on its own (--reconcile) for exactly that.

    Recorded here because it cost an afternoon: an earlier revision of this comment
    claimed nine files used CREATE INDEX CONCURRENTLY and could not run inside a
    transaction. That was a grep count, not a reading - every occurrence of the word
    in supabase/migrations is in a comment, and there is no concurrent index build in
    the tree at all.
    """
    _hw, recorded = registry_state(transport, migrations)
    missing = [m for m in migrations if m.version not in recorded]
    for migration in missing:
        print("chain: %s has no registry row on this target - the work may have "
              "committed without being recorded" % migration.name, file=sys.stderr)
    if missing:
        print("chain: %d of %d file(s) in this chain are unrecorded. Nothing was "
              "written by this read." % (len(missing), len(migrations)),
              file=sys.stderr)
    return len(missing)


class _StubTransport(object):
    """Just enough of a transport to answer the two reads the gate makes."""

    def __init__(self, high_water, recorded):
        self.high_water = high_water
        self.recorded = recorded
        self.target = "stub://gate"

    def rows(self, sql):
        if "max(" in sql:
            return [[self.high_water]]
        return [[version, value[0], value[1]]
                for version, value in self.recorded.items()]


class _StubMigration(object):
    def __init__(self, version, md5, digits=None, text="SELECT 1;\n"):
        self.version = version
        self.name = version + "_stub.sql"
        self.md5 = md5
        self.text = text
        self.recorded_text = text[:-1] if text.endswith("\n") else text
        self.digits = int(digits if digits is not None else version)


def self_test_gate():
    """The gate's three answers, watched rather than assumed.

    No database: the gate is a decision over two reads, so the reads are stubbed and
    the decisions are asserted. What this does not prove is that the reads return what
    the target holds - that is the reconciliation run's job.
    """
    cases = []

    def case(name, ok):
        cases.append((name, ok))

    below = _StubMigration("990", "aaa")
    _hw, to_apply, _div, refusals = gate(_StubTransport(1014, {}), [below])
    case("a file at or below the high-water is refused",
         len(refusals) == 1 and "high-water 1014" in refusals[0][1]
         and not [m for m, r in to_apply if r is None])

    same = _StubMigration("990", "aaa")
    _hw, to_apply, _div, refusals = gate(_StubTransport(877, {"990": ("aaa", None)}), [same])
    case("a file already recorded with identical text is a resume, not a refusal",
         not refusals and len(to_apply) == 1
         and "identical text" in (to_apply[0][1] or ""))

    other = _StubMigration("990", "aaa")
    _hw, to_apply, divergent, refusals = gate(_StubTransport(877, {"990": ("bbb", "SELECT 2;\n")}), [other])
    case("a file recorded with different text is reported and skipped, not refused",
         not refusals and len(divergent) == 1
         and "edited after it ran" in divergent[0][1])
    case("a difference outside whitespace and comments is substantive",
         "substantive divergence" in divergent[0][1])

    opaque = _StubMigration("990", "aaa")
    _hw, _ap, _div2, refusals = gate(
        _StubTransport(877, {"990": ("bbb", "applied via Management API 2026-11-24; sha256 abc")}),
        [opaque])
    case("an opaque row fails the chain closed",
         len(refusals) == 1 and "unverifiable" in refusals[0][1])

    notext = _StubMigration("990", "aaa")
    _hw, to_apply, _div, refusals = gate(_StubTransport(877, {"990": (None, None)}), [notext])
    case("a row with no statements kept is a resume, not a refusal",
         not refusals and len(to_apply) == 1
         and "no text kept" in (to_apply[0][1] or ""))

    pending = [_StubMigration("1021", "ccc"), _StubMigration("1022", "ddd")]
    _hw, to_apply, _div, refusals = gate(_StubTransport(877, {}), pending)
    case("a pending batch applies whole",
         not refusals and len(to_apply) == 2
         and all(reason is None for _m, reason in to_apply))

    # The splice's refusal paths. No file in the tree reaches them - every own-BEGIN
    # file opens with BEGIN and commits once - which is exactly why they are exercised
    # here: a refusal nothing can trigger is a refusal that can silently stop refusing,
    # and this one guards the only case that can leave work applied and unrecorded.
    def refuses_splice(name, control, expect):
        stub = _StubMigration("9000", "eee")
        stub.text = "SELECT 1;\n"
        try:
            spliced_text(stub, control)
        except SystemExit as error:
            return expect in str(error)
        return False

    case("splice refuses a file that does not open its own transaction",
         refuses_splice("9000", [("COMMIT", 0)],
                        "does not open a transaction with BEGIN"))
    case("splice refuses a file whose transaction does not end in COMMIT",
         refuses_splice("9000", [("BEGIN", 0)],
                        "rather than COMMIT"))
    trailing = _StubMigration("9000", "fff",
                              text="BEGIN;\nALTER TABLE t ADD COLUMN c int;\n"
                                   "COMMIT;\nALTER TABLE t VALIDATE CONSTRAINT c;\n")
    spliced = spliced_text(trailing, transaction_control(trailing))
    validate_at = spliced.find("VALIDATE CONSTRAINT")
    insert_at = spliced.find("INSERT INTO supabase_migrations.schema_migrations")
    case("work after the last COMMIT puts the row in a new final transaction",
         validate_at != -1 and insert_at > validate_at
         and "BEGIN;" in spliced[validate_at:insert_at])

    one = _StubMigration("9000", "ggg",
                         text="BEGIN;\nCREATE TABLE IF NOT EXISTS public._t_a(i int);\nCOMMIT;\n")
    spliced = spliced_text(one, transaction_control(one))
    case("a file that ends at its COMMIT keeps the row inside that transaction",
         spliced.find("INSERT INTO") < spliced.rfind("COMMIT;"))

    case("splice refuses a file that commits more than once",
         refuses_splice("9000", [("BEGIN", 0), ("COMMIT", 9), ("COMMIT", 18)],
                        "commits more than once"))

    noted = _StubMigration("9000", "hhh",
                          text="ALTER TABLE t ADD COLUMN c int;\n"
                               "ALTER TABLE t VALIDATE CONSTRAINT c_fk;\n")
    quiet = _StubMigration("9001", "iii", text="ALTER TABLE t ADD COLUMN c int;\n")
    case("a file that adds a column and validates in one file gets an advisory note",
         len(lock_notes([noted, quiet])) == 1
         and "does not shorten the lock" in lock_notes([noted])[0][1])
    examined, notes = lock_scan([quiet, quiet])
    case("the scan reports how many files it looked at, so silence is not the report",
         examined == 2 and notes == [])

    import tempfile as _tempfile
    with _tempfile.TemporaryDirectory() as _dir:
        silent = Path(_dir) / "9001_silent_rollback.sql"
        silent.write_text("ALTER TABLE public.t DROP COLUMN IF EXISTS c;\n",
                          encoding="utf-8")
        counted = Path(_dir) / "9002_counted_rollback.sql"
        counted.write_text("DO $$ BEGIN RAISE NOTICE 'dropping % rows', 3; END $$;\n"
                           "ALTER TABLE public.t DROP COLUMN IF EXISTS c;\n",
                           encoding="utf-8")
        examined, notes = rollback_scan([silent, counted])
        case("a rollback that drops data without a count is noted",
             examined == 2 and len(notes) == 1
             and "raises no NOTICE" in notes[0][1])
        examined, notes = rollback_scan([counted])
        case("a rollback that counts before it drops is not noted",
             examined == 1 and notes == [])
        recovery = Path(_dir) / "9003_recovery_drop_rollback.sql"
        recovery.write_text("DROP TABLE IF EXISTS public._9003_revoked;\n",
                            encoding="utf-8")
        examined, notes = rollback_scan([recovery])
        case("dropping a recovery table is not dropping data",
             examined == 1 and notes == [])

    recorded_one = _StubMigration("990", "aaa")
    fresh = _StubMigration("991", "bbb")
    _hw, to_apply, _div, _ref = gate(_StubTransport(877, {"990": ("aaa", None)}),
                                      [recorded_one, fresh])
    case("a resumed file is left out of the script, so the re-run can reach the rest",
         [m.version for m in pending_files(to_apply)] == ["991"])

    _hw, to_apply, _div, _ref = gate(_StubTransport(877, {"990": ("aaa", None)}),
                                      [recorded_one])
    case("a chain that is entirely recorded has nothing to apply",
         pending_files(to_apply) == [])

    declared = [("9000_a.sql", 12, "no privileges could be revoked")]
    expected, unexpected = classify_warnings(
        ['WARNING:  no privileges could be revoked for "public.spatial_ref_sys"'], declared)
    case("a warning the file declares is expected, with its declaration's file and line",
         len(expected) == 1 and expected[0][1][1] == 12 and not unexpected)

    expected, unexpected = classify_warnings(
        ["WARNING:  extension \"postgis\" already exists, skipping"], declared)
    case("a warning no file declares fails the run", len(unexpected) == 1 and not expected)

    failed = [name for name, ok in cases if not ok]
    for name, ok in cases:
        print("chain self-test: %s %s" % ("ok  " if ok else "FAIL", name))
    return 1 if failed else 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--target",
                        default=os.environ.get("CHAIN_TARGET", DEFAULT_TARGET),
                        help="postgresql://user@host:5432/db; the local stack by default")
    parser.add_argument("--dir", default=str(am.MIGRATIONS_DIR))
    parser.add_argument("--print-order", action="store_true",
                        help="print the order and apply nothing")
    parser.add_argument("--check-rollbacks", metavar="DIR",
                        help="read only: scan a rollback directory for drops that "
                             "destroy data without counting it first; applies nothing")
    parser.add_argument("--self-test", action="store_true",
                        help="exercise the gate's decisions against a stub target; "
                             "connects to nothing")
    parser.add_argument("--reconcile", action="store_true",
                        help="read only: report files in this chain with no "
                             "registry row on the target, apply nothing")
    parser.add_argument("--check", action="store_true",
                        help="build the script and report it, connecting to nothing")
    args = parser.parse_args(argv)
    make_stdout_blocking()

    if args.self_test:
        return self_test_gate()

    if args.check_rollbacks:
        examined, notes = rollback_scan(sorted(Path(args.check_rollbacks).glob("*.sql")))
        print("chain: rollback scan: %d file(s) examined, %d matched" % (examined, len(notes)))
        for name, note in notes:
            print("chain: note: %s %s" % (name, note))
        return 0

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
    if args.check:
        script, own = script_for(migrations)
        print("chain: %d file(s) wrapped with their registry row, %d carrying their own "
              "transaction" % (len(migrations) - own, own))
        print("chain: script is %d bytes, nothing connected" % len(script))
        return 0

    transport = am.transport_for(args.target)
    database, _server, _user = am.prove_target(transport)

    if args.reconcile:
        return 1 if reconcile(transport, migrations) else 0

    examined, notes = lock_scan(migrations)
    print("chain: lock note scan: %d file(s) examined, %d matched"
          % (examined, len(notes)))
    for name, note in notes:
        print("chain: note: %s %s" % (name, note))

    hw, to_apply, divergent, refusals, pending, script, own = build_run(transport, migrations)
    for migration, reason in divergent:
        print("chain: %s: %s" % (migration.name, reason))
    for migration, reason in refusals:
        print("chain: REFUSED %s: %s (registry high-water %d)"
              % (migration.name, reason, hw), file=sys.stderr)
    if refusals:
        print("chain: %d of %d file(s) would not apply. Nothing was written."
              % (len(refusals), len(migrations)), file=sys.stderr)
        return 1
    for migration, reason in to_apply:
        if reason:
            print("chain: %s: %s" % (migration.name, reason))

    if not pending:
        print("chain: nothing to apply: every file in this chain is already recorded")
        return 0
    print("chain: %d file(s) to apply, %d wrapped with their registry row, %d carrying "
          "their own transaction" % (len(pending), len(pending) - own, own))

    with tempfile.NamedTemporaryFile("w", suffix=".sql", delete=False,
                                     encoding="utf-8") as handle:
        handle.write(script)
        path = handle.name
    # The order, before it runs: the script is applied top to bottom. The head and the
    # tail are printed rather than all of it - 427 lines of the middle is not evidence
    # of anything the two ends do not show, and this step's log already carries the
    # stack's own output. The \\warn markers below are the same order as psql reached
    # it, on stderr, so a failure names the file it died on.
    plan = ["%d/%d %s" % (index, len(pending), migration.name)
            for index, migration in enumerate(pending, 1)]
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
    # A statement PostgreSQL downgraded to a warning is a statement that did not do
    # what the file says. ON_ERROR_STOP cannot see one, and the registry row is written
    # either way, so the run reports success over work that did not happen. 1049 is the
    # worked example: a REVOKE from a role that is neither owner nor grantor warns and
    # succeeds, leaving anon's grants in place while the row says applied.
    warnings = [line for line in printed if "WARNING" in line]
    if warnings:
        expected, unexpected = classify_warnings(warnings, declared_warnings(migrations))
        for line, declaration in expected:
            print("chain: expected warning (declared at %s:%d): %s"
                  % (declaration[0], declaration[1], line))
        for line, _none in unexpected[:20]:
            print("chain: UNEXPECTED %s" % line, file=sys.stderr)
        if unexpected:
            print("chain: %d unexpected WARNING(s). A warning is a statement that did "
                  "not do what its file says, and the registry row was written anyway. "
                  "If one is benign, declare it in the file with "
                  "'-- expected-warning: <exact text>' beside the statement; an "
                  "undeclared warning fails the run." % len(unexpected), file=sys.stderr)
            return 1

    print("chain: applied %d migration(s) to database %s" % (len(pending), database))
    # The work is committed; this is the read that says every file in it is recorded.
    return 1 if reconcile(transport, migrations) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
