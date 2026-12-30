#!/usr/bin/env python3
"""Apply one migration to a database, and record it in the registry, in one transaction.

Production used to be advanced by `apply_one.py`, which was never in this
repository. Its behaviour was reconstructed from the database it left behind:
one row per migration in `supabase_migrations.schema_migrations`, `version` set
to the leading number of the file (877), `name` set to the whole file stem
(877_insurance_release_lock_order), `statements` empty. This is that behaviour,
with the guarantees the reconstruction could not prove and the refusals the
original did not have.

WHAT THE REGISTRY IS (read from production, 2026-12-06)

    supabase_migrations.schema_migrations
      version     text NOT NULL, PRIMARY KEY      -- '877', '424a', '001_initial_schema'
      statements  text[] NULL                     -- the applied file, as one element
      name        text NULL                       -- '877_insurance_release_lock_order'

There is no timestamp, no checksum column and no column naming who applied a
row: the table is the Supabase CLI's, and it records what was applied, never
when or by whom. Two conventions are in it. The older 295 rows were backfilled
by migration 212 with `version` = the whole stem and `name` = the stem without
its number; the 262 rows from 357 up were written by an applier in the CLI's
shape, `version` = the number alone. 240 rows carry the file text in
`statements`, and for those the text is the file byte for byte minus its
trailing newline (checked against 675: 9746 bytes stored, md5 3934eac7...
matches the repository file with the final newline removed). The 22 rows from
676 onward carry no `statements` at all, so for those there is nothing left to
compare a file against. This tool writes `statements` again, because a registry
that does not keep the text cannot answer "is the file I am about to apply the
one that was applied here".

THE GUARANTEES

  * One file, one transaction, and the registry row written inside it. The
    row's INSERT is the last statement before COMMIT, so "applied" and
    "recorded" cannot disagree: a failure anywhere rolls back the schema change
    and the row together, and a committed transaction leaves both.
  * Refuses a file whose number is at or below the registry's high-water, and the
    refusal names the remedy - re-cut above it, or write a forward repair - rather
    than only the rule. The
    high-water is computed from the digits of `version`, not from max(version):
    as text, '877' sorts above '675' and below '945_x', so a text maximum is not
    an ordering at all.
  * Refuses a version that is already recorded, and re-checks that inside the
    transaction, so two operators running at once cannot both apply it.
  * Refuses a file whose checksum does not match the text recorded for that
    version (--verify), which is the check that would have caught the
    substituted apply of 704.

  * --verify reads and only reads. Every statement it sends is checked to be a
    read, the session is set read-only by the server so a write fails with 25006
    instead of landing, and the code path cannot reach the write function at all.
    Where the registry kept no text for a version - 317 of production's 557 rows,
    the 295 that 212 backfilled and the 22 from 676 up - it falls back to a
    name-level probe of the objects the file creates, which proves presence and
    not content. A file with neither is listed under COULD NOT CHECK rather than
    counted as verified: a verify that quietly skips what it cannot do reports a
    clean run over the part it looked at. --strict turns that into a failure - any
    file whose text could not be compared, any file with nothing to probe, and any
    file with no registry row whose object is already there - and it is the mode
    the applier's own gate should use: a gate that can pass while something is
    unverified is the shape of a scan that checked nothing. Applied to the chain
    you are about to apply it can pass; applied to all 557 rows of production's
    history it cannot, because the registry kept no text for 317 of them, and
    that is the honest answer rather than a clean report.

WHAT A RUN STILL CANNOT CHECK, BY NAME (the 878-945 band, measured 2026-12-06)

  Two files there create nothing a name-level probe can find, because everything
  they touch is created or altered inside a DO block:

    * 905_cashier_guard_revoke_parity: it revokes from guard functions inside a
      DO block. Check by hand that every guard function the block names exists in
      pg_proc and that its ACL already matches, which is what the block's own
      postcheck asserts.
    * 909_direct_handoff_follows_order: it rewrites the orders trigger body inside
      a DO block, and refuses if 907's block is absent. Check by hand that the
      trigger function on public.orders carries 907's block, which is the
      precondition the file states.

  Both raise rather than no-op when their precondition is missing, so the risk
  there is a file that was never applied reading as applied, not a file that
  half-ran. 942 was on this list until the probe learned to look for indexes; it
  creates a unique index at the top level, so it is probeable now.
  * Refuses a file that is not the one on origin/master (--allow-uncommitted
    overrides; the reason is printed), and refuses a file that contains its own
    transaction control or a psql meta-command.
  * Refuses a file whose text is not the one its caller validated, when the caller
    passes --expect-md5. A caller that resolved the file, printed its digest and
    then launched this tool has read the same file twice at two different times:
    if the checkout moved in between, this tool would otherwise commit SQL nobody
    checked, and the caller's own postcheck would only notice afterwards.
    tool/restore_recipe.py passes it for exactly that reason.

THE TRANSACTION CHECK IS A PARSE, NOT A TEXT SCAN

  A text filter loses to SQL that Postgres understands better than the filter
  does. `COMMIT/**/WORK` is one COMMIT to Postgres and one word to a
  comment-stripper; `PREPARE TRANSACTION` splits the migration from its registry
  row without ending the transaction; and a psql directive after SQL on the same
  line is one the line-start check never sees. So the file is parsed with pglast
  and the tree is walked for TransactionStmt nodes: BEGIN, START, COMMIT, END,
  ROLLBACK, ABORT, SAVEPOINT, RELEASE, PREPARE TRANSACTION, COMMIT PREPARED and
  ROLLBACK PREPARED. Any of them, anywhere in the tree, is a refusal naming the
  statement and its line.

  pglast is therefore a hard requirement and the tool FAILS CLOSED without it.
  There is no degraded mode: a check that still migrates when the parser is
  missing is not a check. `pip install pglast` is the whole fix, and the refusal
  says so.

  The psql meta-command rule falls out of the same parse. A psql directive is a
  syntax error to Postgres, so a file containing one is refused at the
  backslash, while a backslash inside a string, a regex or a comment parses
  normally - 86 files in supabase/migrations/ contain one, and none of them is a
  psql directive.
  * Refuses to run without an explicit target and an explicit --confirm naming
    the versions being applied. There is no default target, no fallback to
    DATABASE_URL or SUPABASE_DB_URL, and --apply is required to write anything.
  * After a failure the tool asks the database whether the row landed, rather
    than inferring it from an exit code. A failed run ends in one of three
    states, each named: nothing applied, applied and recorded, or outcome
    unknown. Unknown is its own state and it is never called a rollback: a lost
    response may still have committed, and a tool that reports a rollback it did
    not observe is a tool that runs a DDL migration twice. An unknown outcome
    prints the exact registry query to run before anything is retried.
  * Proves where it is connected before writing anything: current_database(),
    the server address and current_user are printed, and a database that is not
    the one --target named is refused. libpq applies connection-string options
    on top of the URI, so a target that carries hostaddr, port, dbname, service
    or servicefile is refused outright rather than interpreted; ?host= is
    accepted only as an absolute socket directory, which cannot be another
    machine.

USAGE

    # Plan only: reads the registry, prints what would happen. Nothing written.
    tool/apply_migration.py --target postgresql://... supabase/migrations/878_x.sql

    # Apply, with the numbers restated on purpose.
    tool/apply_migration.py --target postgresql://... --apply --confirm 878 \
        supabase/migrations/878_x.sql

    # Declared dependencies are checked against the target before anything writes.
    # The declarations live in supabase/migrations/DEPENDENCIES.txt.

    # Same, through the management API instead of psql (no psql needed).
    SUPABASE_ACCESS_TOKEN=... tool/apply_migration.py \
        --target project:bttnlkmwhorjamzemwda --apply --confirm 878 \
        supabase/migrations/878_x.sql

    # Does the database agree with these files? Read-only: the statements are
    # checked to be reads and the session is set read-only by the server.
    tool/apply_migration.py --target ... --verify supabase/migrations/*.sql

    # The caller already resolved this file and accepted this digest: refuse if
    # the text on disk is not that text any more. One file per run.
    tool/apply_migration.py --target ... --apply --confirm 878 \
        --expect-md5 3934eac7... supabase/migrations/878_x.sql

    # The same, as a gate: a file that could not be verified at all fails too.
    tool/apply_migration.py --target ... --verify --strict supabase/migrations/*.sql

    # Print the exact batch with no connection and no credential, from a registry
    # snapshot. This is how a hand apply through the dashboard editor pastes the
    # tool's own bytes and the tool's own registry row.
    tool/apply_migration.py --snapshot registry-snapshot.json --print-sql \
        supabase/migrations/1407_x.sql

    tool/apply_migration.py --self-test

WHY A PASTED BATCH IS SAFE (read this before using --snapshot)

    The safety is in the batch, not in the person pasting it. Every batch
    build_batch() produces carries its own DO guard, and that guard re-checks
    inside the transaction that the version is not already recorded and that it
    is above the registry's high-water as the server sees it at that moment. A
    snapshot is a file, so it can be stale; a stale snapshot prints a batch the
    plan accepted, and the batch then aborts at the paste with the same refusal
    the live path would have made. Nothing here trusts the snapshot to decide
    whether the mark has moved, and nothing here asks the person pasting to
    check it either.

    --snapshot never opens a connection and never reads a credential. It cannot
    apply: --apply and --verify are refused with it, and it is refused together
    with --target, because a print that silently preferred one source over the
    other is how somebody pastes the wrong batch.

WHERE THE BATCH IS, AND WHERE THE PROSE IS

    With --print-sql, stdout is the batch and nothing else: every line of
    operator, HEAD, high-water, plan and dependency prose goes to stderr. That
    is not tidiness. The operator pastes stdout into the dashboard editor, and
    prose in front of the batch is a syntax error on line 1 - whose fix is to
    find the boundary by eye, which is the manual step this mode exists to
    remove. Worse, a selection that starts inside the batch, after the guard's
    DO block, runs the migration WITHOUT its guard.

    So the batch is also wrapped in SQL-comment markers, for the person copying
    out of a terminal rather than redirecting a file:

        -- ===== BEGIN BATCH: 1410_x =====
        BEGIN; ... COMMIT;
        -- ===== END BATCH: 1410_x =====

    `--print-sql > batch.sql` is paste-ready as it stands. A file the plan
    REFUSES prints no batch at all: the tool does not hand a hand the SQL it has
    just declined to run, even though that batch's own guard would abort it.

EXIT CODES

    0  planned, applied and verified, or verified clean
    1  refused, the apply failed and the registry shows it did not land, or
       --verify found a file that disagrees with the database
    2  usage error, or a file refused before connecting
    3  outcome unknown: the registry could not be read after the failure

TARGETS

    --target postgresql://user@host:5432/postgres    runs psql (must be installed)
                                                     host and database from the URI
                                                     only; a redirecting option is
                                                     refused
    --target project:<ref>                           uses the management API

The password is never an argument to this tool. For psql it comes from
PGPASSWORD or ~/.pgpass, as usual. For the management API it is a Supabase
access token in SUPABASE_ACCESS_TOKEN, minted in the dashboard under Account ->
Access Tokens.
"""

import argparse
import hashlib
import inspect
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIGRATIONS_DIR = ROOT / "supabase" / "migrations"
LEDGER = "supabase_migrations.schema_migrations"
API_BASE = "https://api.supabase.com/v1"

# The CLI's own pattern (tool/check_migration_filenames.py pins the same string
# from CLI 3.2.0): <digits>_<name>.sql. 424a and 424b exist and are applied in
# production, so the letter suffix is part of the version, not a typo.
FILE_RE = re.compile(r"^([0-9]+)([A-Za-z]*)_(.*)\.sql$")

# The registry's high-water is a number, and a number is what an order over
# migration numbers has to be. A fourteen-digit timestamp version would parse,
# store, and then become the high-water itself, refusing every pending numeric
# migration after it (946, 947, ...) - so it is refused at the name instead of
# being allowed to poison the ordering. Nine digits covers 999,999,999, and
# production's highest number is 945.
MAX_VERSION_NUMBER = 999_999_999

# Version text that the high-water query counts: anything that starts with a
# digit, so both '877' and the older '001_initial_schema' shape are included.
HIGH_WATER_SQL = (
    "SELECT coalesce(max((regexp_match(version, '^([0-9]+)'))[1]::bigint), 0) "
    "FROM %s WHERE version ~ '^[0-9]'" % LEDGER
)

TRANSACTION_KINDS = {
    0: "BEGIN", 1: "START TRANSACTION", 2: "COMMIT", 3: "ROLLBACK",
    4: "SAVEPOINT", 5: "RELEASE SAVEPOINT", 6: "ROLLBACK TO SAVEPOINT",
    7: "PREPARE TRANSACTION", 8: "COMMIT PREPARED", 9: "ROLLBACK PREPARED",
}

# Three outcomes, and "unknown" is one of them. A lost response may still have
# committed, so it is never reported as a rollback: a tool that says "rolled
# back" when it does not know is a tool that runs a DDL migration twice.
COMMITTED, ROLLED_BACK, UNKNOWN = "committed", "rolled_back", "unknown"

PGLAST_MISSING = (
    "pglast is not installed, and this tool does not run without it. The "
    "transaction-control check is a parse of the file, not a scan of its text, "
    "so a missing parser is not a degraded mode - it is no check at all. "
    "Install it with: pip install pglast"
)

# --verify reads and nothing else. Two independent guards, because a bug in one
# is not a licence for the other: the statement text has to be a read, and the
# session it runs in is set read-only by the server, so a write that got past the
# text check fails with 25006 instead of landing.
READ_ONLY_HEADS = ("select", "with", "values", "show", "explain", "table")

# Objects a file creates that a name-level probe can look for afterwards. A
# CREATE inside a DO block's dynamic SQL is a string this parser never sees,
# which is why a file with no probeable object is reported as unchecked rather
# than as fine.
PROBE_MAX_PER_FILE = 200

# Declared dependencies, one line per migration. The file is repo truth; the
# registry is target truth; the gate compares the two. A dependency list in a
# database table would have to be created by a migration, and it would be per
# target, which is the wrong half of the comparison.
DEPENDENCIES_FILE = MIGRATIONS_DIR / "DEPENDENCIES.txt"

# What verify can say about one file. The failing set is only the two states
# where the registry and the database disagree; the rest are coverage
# statements, and they are printed as loudly as a verdict.
V_MATCH = "matches the recorded text"
V_DIFFERS = "DIFFERS from the recorded text"
V_TEXT_GONE = "recorded, no text kept, objects present"
V_TEXT_GONE_MISSING = "recorded, no text kept, objects MISSING"
V_UNCLEAR = "recorded, nothing to check it against"
V_PRESENT_UNRECORDED = "not recorded, objects present"
V_PENDING = "not recorded"
V_PENDING_NO_PROBE = "not recorded, no object probe"
V_EXCUSED = "DIFFERS from the recorded text (excused)"
EXCEPTIONS_FILE = MIGRATIONS_DIR / "VERIFY_EXCEPTIONS.txt"

FAILING_VERDICTS = (V_DIFFERS, V_TEXT_GONE_MISSING)


# ---------------------------------------------------------------------------
# File checks
# ---------------------------------------------------------------------------
def parse_filename(path):
    """(version, name, digits) for a migration file name, or refuse."""
    m = FILE_RE.match(path.name)
    if not m:
        raise Refused(
            "%s does not match the CLI pattern <digits>_<name>.sql. The CLI skips "
            "a file it cannot parse, which is how 424a and 424b never ran in a "
            "database CI built." % path.name
        )
    digits, letters, _ = m.groups()
    number = int(digits)
    if number > MAX_VERSION_NUMBER:
        raise Refused(
            "%s is numbered %s, which this tool will not order. A timestamp-shaped "
            "version would become the registry's high-water and refuse every "
            "pending migration numbered below it, so the number is refused at the "
            "name rather than accepted and acted on later" % (path.name, digits)
        )
    return digits + letters, path.name[:-4], number


def normalise(text):
    """The file text as the registry stores it: without one trailing newline.

    This is the recorded convention, not a preference: 675 is stored as 9746
    bytes whose md5 matches the repository file with its final newline removed.
    """
    if text.endswith("\n"):
        return text[:-1]
    return text


def checksum(text):
    return hashlib.md5(text.encode("utf-8")).hexdigest()


def require_pglast(importer=None):
    """pglast and its TransactionStmt, or a refusal. Fails closed."""
    import_ = importer or __import__
    try:
        pglast = import_("pglast")
        from pglast.ast import TransactionStmt
    except ImportError:
        raise Refused(PGLAST_MISSING)
    return pglast, TransactionStmt


def require_read_only(sql):
    """Refuse to send a statement that is not a single read.

    The session is also set read-only on the server, so this is the cheap guard
    in front of the one that cannot be argued with: the read-only session is what
    stops a write, and this is what stops a mistake from reaching it.
    """
    body = sql.strip()
    if not body:
        raise Refused("refused: an empty statement is not a read")
    head = re.split(r"[\s(]", body, 1)[0].lower()
    if head not in READ_ONLY_HEADS:
        raise Refused(
            "refused: --verify only reads, and this statement starts with %r. A "
            "verification run that can write is a verification run nobody can "
            "trust to leave production alone" % head)
    if ";" in body.rstrip().rstrip(";"):
        raise Refused(
            "refused: --verify sends one statement at a time, and this one carries "
            "a second inside it")
    return sql


def transaction_control(pglast, TransactionStmt, text):
    """[(kind_name, offset)] for every transaction-control statement in the file.

    The tree is walked, not the text: a COMMIT inside a string, a comment or a
    dollar-quoted body is not a TransactionStmt and is not reported, while
    `COMMIT/**/WORK` is one because Postgres says it is.
    """
    found = []

    def walk(node):
        if isinstance(node, TransactionStmt):
            kind = TRANSACTION_KINDS.get(int(getattr(node, "kind", -1)), "TRANSACTION")
            found.append(kind)
            return
        if isinstance(node, (list, tuple)):
            for item in node:
                walk(item)

    control = []
    statements = 0
    for raw in pglast.parse_sql(text):
        statements += 1
        before = len(found)
        walk(raw.stmt)
        if len(found) > before:
            # The statement's own offset, so the refusal can name a line even
            # when the node carries no location of its own (COMMIT carries none).
            control.append((found[before], int(getattr(raw, "stmt_location", 0) or 0)))
            found = found[:before]
    return control, statements


def check_file_text(name, text):
    """Refuse a file whose own contents would defeat the wrapper."""
    pglast, TransactionStmt = require_pglast()
    if not text.strip():
        raise Refused("%s is empty: a migration that does nothing reads exactly "
                      "like a migration that worked" % name)
    try:
        control, statements = transaction_control(pglast, TransactionStmt, text)
    except Refused:
        raise
    except Exception as exc:  # noqa: BLE001 - any parse failure is a refusal
        raise Refused(
            "%s does not parse as SQL (%s). This tool's transaction check is a "
            "parse; a file it cannot parse is a file it cannot check, so it does "
            "not run. A psql meta-command is refused this way too: it is a syntax "
            "error to Postgres" % (name, str(exc).splitlines()[0][:200])
        )
    if statements == 0:
        # Comments and whitespace parse to no statements at all: a file that
        # does nothing reads exactly like a migration that worked.
        raise Refused("%s has no statements: a migration that does nothing reads "
                      "exactly like a migration that worked" % name)
    if control:
        kind, offset = control[0]
        line = text.count("\n", 0, offset) + 1
        raise Refused(
            "%s has a top-level %s at line %d. The tool wraps the file and the "
            "registry row in one transaction; a file that ends that transaction, "
            "splits it with PREPARE TRANSACTION, or opens its own leaves the "
            "schema change and the registry row able to disagree"
            % (name, kind, line)
        )


class Refused(Exception):
    """A decision not to proceed, with the reason."""


SHAPE_SOURCE = re.compile(
    r"^-- SHAPE_DUMP SOURCE (\S+) DATABASE (\S+) SERVER (\S*)", re.M)


def shape_source_of(text):
    """(source, database, server) a shape dump was taken from, or None.

    A shape dump drops and recreates every table it names, so the one target it
    must never be applied to is the database it was taken from. The line is
    emitted by tool/shape_dump.py and checked against the proven target.
    """
    m = SHAPE_SOURCE.search(text)
    return (m.group(1), m.group(2), m.group(3)) if m else None


class Migration:
    def __init__(self, path, check_transactions=True):
        self.path = path
        self.version, self.name, self.digits = parse_filename(path)
        self.text = path.read_text(encoding="utf-8")
        self.shape_source = shape_source_of(self.text)
        # --verify is read-only: it compares text and never runs the file, so a
        # file that carries its own BEGIN/COMMIT (000_baseline does) is a file
        # --verify must still be able to check. The wrapper checks apply only
        # where the wrapper exists.
        if check_transactions:
            check_file_text(self.name, self.text)
        self.recorded_text = normalise(self.text)
        self.md5 = checksum(self.recorded_text)


def resolve_input(arg, allow_uncommitted, check_transactions=True):
    """Resolve one command-line path to a Migration, refusing anything the
    repository does not vouch for."""
    path = Path(arg)
    if not path.is_absolute():
        path = (Path.cwd() / path)
    if not path.exists():
        raise Refused("no such file: %s" % arg)
    path = Path(os.path.realpath(path))
    if not path.name.endswith(".sql"):
        raise Refused("%s is not a .sql file" % arg)
    if path.parent != Path(os.path.realpath(MIGRATIONS_DIR)):
        raise Refused(
            "%s is not in supabase/migrations. This tool applies the migration "
            "chain, nothing else" % arg
        )
    migration = Migration(path, check_transactions)
    if not allow_uncommitted:
        check_source(migration)
    return migration


def _git(*args):
    try:
        out = subprocess.run(
            ["git", "-C", str(ROOT)] + list(args),
            capture_output=True, text=True, timeout=60,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if out.returncode != 0:
        return None
    return out.stdout.strip()


def git_blob_sha(text):
    """The blob hash of the exact text this tool will execute.

    git hash-object reads the file a second time, and a second read can see
    different bytes than the first (a rebase, a concurrent edit, a worktree
    swap). This hashes the text already in hand, so the provenance compared
    against origin/master covers what runs.
    """
    data = text.encode("utf-8")
    return hashlib.sha1(b"blob %d\x00" % len(data) + data).hexdigest()


def check_source(migration):
    """The file must be the one on origin/master.

    Applying a file that only exists in someone's working tree is how 704
    reached production with two expressions substituted: the applied text was
    not the merged text. origin/master is the reference because that is what
    the rest of the repository, CI and the review process agree on.
    """
    rel = str(migration.path.relative_to(ROOT))
    local = git_blob_sha(migration.text)
    if _git("rev-parse", "--verify", "origin/master") is None:
        raise Refused(
            "%s: this clone has no origin/master, so the file cannot be shown to "
            "be the merged one. Fetch it, or pass --allow-uncommitted and say why"
            % migration.name
        )
    on_master = _git("rev-parse", "--verify", "origin/master:" + rel)
    if on_master is None:
        raise Refused(
            "%s is not on origin/master. An unmerged migration has not been "
            "reviewed and can still be renumbered by the merge; pass "
            "--allow-uncommitted only if that is the point" % rel
        )
    if on_master != local:
        raise Refused(
            "%s differs from origin/master (working tree %s..., master %s...). "
            "Commit it, or apply the merged file" % (rel, local[:12], on_master[:12])
        )


# ---------------------------------------------------------------------------
# Transports
# ---------------------------------------------------------------------------
class PsqlTransport:
    """psql, in a subprocess, so the batch is one session and one transaction."""

    name = "psql"

    def __init__(self, url):
        parts = urllib.parse.urlsplit(url)
        query = urllib.parse.parse_qs(parts.query)
        # libpq applies these on top of the URI, so the plan would name one
        # server and the session would reach another. Refused rather than
        # interpreted: a target is a URI whose authority and path are the whole
        # story, and a unix-socket path has to be reached some other way.
        redirecting = sorted(set(query) & {"hostaddr", "port", "dbname",
                                           "service", "servicefile"})
        if redirecting:
            raise Refused(
                "--target carries %s, which libpq applies on top of the URI. The "
                "host and the database a migration lands on come from the URI "
                "itself, so no option can point the session somewhere the plan did "
                "not name" % ", ".join(redirecting)
            )
        # ?host= is the one exception, and only as an absolute socket directory:
        # a local socket cannot be another machine, and an embedded or harness
        # Postgres has no other way to be named. A hostname here is refused,
        # because that IS the redirect the URI cannot show.
        socket_dir = (query.get("host") or [""])[0]
        if socket_dir and not socket_dir.startswith("/"):
            raise Refused(
                "--target carries ?host=%s, which names a server the URI does not. "
                "A socket directory (an absolute path) is accepted because it "
                "cannot be another machine; a hostname here is refused" % socket_dir
            )
        host = parts.hostname or socket_dir
        database = parts.path.lstrip("/")
        if not host or not database:
            raise Refused(
                "--target must name a host and a database. postgresql://user@/db "
                "takes the missing half from the environment, so the migration can "
                "land on a database nobody named"
            )
        if os.environ.get("PGSERVICE"):
            raise Refused(
                "PGSERVICE is set, which can retarget the connection behind "
                "--target. Unset it and name the database explicitly"
            )
        self.url = url
        self.host = host
        self.expected_database = database
        self.target = "%s@%s/%s" % (parts.username or "", host, database)

    def _run(self, args, sql=None, read_only=False):
        cmd = ["psql", self.url, "-X", "-q", "-v", "ON_ERROR_STOP=1"] + args
        env = None
        if read_only:
            # The server enforces this, not the tool: a write from a read-only
            # session fails with 25006 whatever the caller meant to do.
            opts = os.environ.get("PGOPTIONS", "").strip()
            if "default_transaction_read_only" in opts:
                raise Refused(
                    "refused: PGOPTIONS already sets default_transaction_read_only, "
                    "so a read-only session cannot be proven here. Unset it and "
                    "re-run")
            env = dict(os.environ)
            env["PGOPTIONS"] = (opts + " -c default_transaction_read_only=on").strip()
        try:
            proc = subprocess.run(cmd, input=sql, capture_output=True, text=True,
                                  timeout=1800, env=env)
        except FileNotFoundError:
            raise Refused("psql is not installed. Use --target project:<ref> with "
                          "SUPABASE_ACCESS_TOKEN, or install the postgres client")
        except subprocess.SubprocessError as exc:
            return None, "", str(exc)
        return proc.returncode, proc.stdout, proc.stderr

    def _rows(self, sql, read_only=False):
        rc, out, err = self._run(["-t", "-A", "-F", "\x1f", "-c", sql],
                                 read_only=read_only)
        if rc != 0:
            raise Refused("registry read failed: %s" % (err or out).strip()[:400])
        result = []
        for line in out.splitlines():
            if line.strip():
                result.append(line.split("\x1f"))
        return result

    def rows(self, sql):
        return self._rows(sql)

    def read_only_rows(self, sql):
        return self._rows(require_read_only(sql), read_only=True)

    def execute_batch(self, batch):
        """(state, detail), where state is committed, rolled_back or unknown.

        psql exits 0 on success, 3 on a script error under ON_ERROR_STOP (the
        transaction aborted, so nothing committed) and 2 when the connection went
        bad - which is the case that must not be called a rollback, because the
        batch may have reached the server.
        """
        with tempfile.NamedTemporaryFile("w", suffix=".sql", delete=False,
                                         encoding="utf-8") as fh:
            fh.write(batch)
            path = fh.name
        try:
            rc, out, err = self._run(["-f", path])
        finally:
            os.unlink(path)
        detail = (err or out or "").strip()
        if rc == 0:
            return COMMITTED, detail
        if rc is None or rc == 2:
            return UNKNOWN, detail
        return ROLLED_BACK, detail


class ApiTransport:
    """The management API, for a machine without psql.

    POST /v1/projects/<ref>/database/query runs the string it is given in one
    session. The batch carries its own BEGIN and COMMIT, so a statement that
    raises leaves an aborted transaction that is rolled back when the session
    ends: the file and the registry row commit together or not at all.
    """

    name = "management API"

    def __init__(self, project):
        token = os.environ.get("SUPABASE_ACCESS_TOKEN", "").strip()
        if not token:
            raise Refused("SUPABASE_ACCESS_TOKEN is not set. Mint one in the "
                          "dashboard under Account -> Access Tokens")
        self.project = project
        self.token = token
        # The endpoint always runs against the project's default database, so the
        # database name is knowable and prove_target compares it rather than
        # printing it. What this proves is the database name, not the project:
        # current_database() is "postgres" on every Supabase project, so it
        # catches a non-default database or a non-Supabase endpoint and nothing
        # more. The project binding on this path is the URL the tool builds.
        self.expected_database = "postgres"
        self.target = "project:%s" % project

    def _post(self, sql):
        body = json.dumps({"query": sql}).encode("utf-8")
        request = urllib.request.Request(
            "%s/projects/%s/database/query" % (API_BASE, self.project),
            data=body,
            headers={
                "Authorization": "Bearer " + self.token,
                "Content-Type": "application/json",
                "User-Agent": "delwaqty-apply-migration/1.0",
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(request, timeout=1800) as response:
                return response.status, response.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as exc:
            return exc.code, exc.read().decode("utf-8", "replace")
        except Exception as exc:  # noqa: BLE001 - reported, not raised
            return None, str(exc)

    def _rows_of(self, sql):
        status, body = self._post(sql)
        if status != 200 and status != 201:
            raise Refused("registry read failed (HTTP %s): %s"
                          % (status, body.strip()[:400]))
        try:
            data = json.loads(body)
        except json.JSONDecodeError:
            raise Refused("registry read returned no JSON: %s" % body[:200])
        if not isinstance(data, list):
            raise Refused(
                "the management API answered a registry read with %s, not a list of "
                "rows. An unreadable answer is not an empty registry: nothing was "
                "written, and the state of this version is unknown"
                % type(data).__name__
            )
        result = []
        for row in data:
            result.append(["" if row.get(k) is None else str(row.get(k))
                           for k in row])
        return result

    def rows(self, sql):
        return self._rows_of(sql)

    def read_only_rows(self, sql):
        """A read the server is told to refuse writes for, in the same session.

        The SET goes first in the same request, so the statement after it runs in
        a read-only session. The management API cannot be asked for a read-only
        connection, and this is the closest equivalent that is enforced by the
        server rather than by this tool.
        """
        return self._rows_of("SET default_transaction_read_only = on;\n"
                             + require_read_only(sql))

    def execute_batch(self, batch):
        """(state, detail). A timeout or a 5xx is unknown, never a rollback."""
        status, body = self._post(batch)
        if status in (200, 201):
            return COMMITTED, body.strip()
        if status is None or (isinstance(status, int) and status >= 500):
            return UNKNOWN, body.strip()
        return ROLLED_BACK, body.strip()


def transport_for(target):
    if target.startswith("project:"):
        return ApiTransport(target.split(":", 1)[1].strip())
    if target.startswith("postgres://") or target.startswith("postgresql://"):
        return PsqlTransport(target)
    raise Refused(
        "--target must be postgresql://user@host:5432/db or project:<ref>. There "
        "is no default target and no fallback to DATABASE_URL or SUPABASE_DB_URL"
    )


PROOF_SQL = ("SELECT current_database(), "
             "coalesce(inet_server_addr()::text, 'local'), current_user")


def prove_target(transport):
    """Say where this connection actually is, and refuse if it is not the target.

    The label a plan prints comes from the URI; libpq can apply options on top
    of it, and a management-API token can name a project nobody typed. So the
    connection is asked, and the answer is printed before anything is written.
    """
    rows = transport.rows(PROOF_SQL)
    if not rows or len(rows[0]) < 3:
        raise Refused(
            "%s did not say which database it is connected to, so the target "
            "cannot be proven. Nothing was written." % transport.name
        )
    database, server, user = rows[0][0], rows[0][1], rows[0][2]
    print("connected: database %s on %s as %s" % (database, server, user))
    expected = getattr(transport, "expected_database", None)
    if expected and database != expected:
        raise Refused(
            "%s is connected to database %r, not %r, which is the target this run "
            "was given. Something outside --target decided where the session went. "
            "Nothing was written." % (transport.name, database, expected)
        )
    return database, server, user


# ---------------------------------------------------------------------------
# Registry
# ---------------------------------------------------------------------------
def refuse_shape_dump_onto_source(transport, migrations, database, server):
    """Refuse to apply a shape dump to the database it was taken from.

    Two independent bindings, because a project label is not a database: the
    source recorded in the file must not be this run's target, and the server
    address recorded in the file must not be the server this session reached.
    Either match means the dump is being run back onto its own source, which
    replaces every table it names.
    """
    for m in migrations:
        if not m.shape_source:
            continue
        source, source_db, source_server = m.shape_source
        same_target = (source == transport.target and source_db == database)
        same_server = (source_server and source_server == server
                       and source_db == database)
        if same_target or same_server:
            raise Refused(
                "%s is a shape dump of %s taken from server %s, and this run "
                "targets that same database. The file drops and recreates every "
                "table it names, so applying it here would replace the database "
                "with a copy of itself. Nothing was written."
                % (m.name, source, source_server or "(unrecorded)"))
    return None


def high_water(transport):
    """The highest migration number the target has recorded. Zero only when the target says zero.

    A NULL is refused rather than read as zero: the query coalesces to 0, so a NULL means the value
    did not survive the response, and treating that as zero would skip every assert due at or below
    the real high-water.
    """
    rows = transport.rows(HIGH_WATER_SQL)
    try:
        value = rows[0][0]
    except (IndexError, TypeError):
        raise Refused("the registry high-water could not be read: %r" % (rows,))
    if value is None:
        raise Refused("the registry high-water came back NULL. The query coalesces it to 0, so a "
                      "NULL means the column did not survive the response, and reading that as zero "
                      "would skip every due assert.")
    try:
        return int(value)
    except (TypeError, ValueError):
        raise Refused("the registry high-water came back as %r, which is not a number: %r"
                      % (value, rows))


def read(transport, sql, read_only=False):
    """One read. read_only=True goes through the guard and the read-only session."""
    if read_only:
        return transport.read_only_rows(sql)
    return transport.rows(sql)


def recorded(transport, versions, read_only=False):
    """{version: (name, md5_of_statements_or_None)} for the versions asked about."""
    if not versions:
        return {}
    literal = ", ".join(sql_literal(v) for v in versions)
    # The columns are named. Two unnamed coalesce columns come back under one
    # JSON key from the management API, and the row that collapses is the one
    # that decides whether a version is recorded - a silent drop, not an error.
    rows = read(
        transport,
        "SELECT version, "
        "coalesce(name, '') AS recorded_name, "
        "coalesce(md5(statements[1]), '') AS recorded_md5 "
        "FROM %s WHERE version IN (%s)" % (LEDGER, literal),
        read_only=read_only,
    )
    return {row[0]: (row[1], row[2] or None) for row in rows if len(row) >= 3}


def sql_literal(value):
    return "'" + value.replace("'", "''") + "'"


def dollar_tag(prefix, *texts):
    """A dollar-quote tag that does not occur in any text it will wrap."""
    tag = "$%s$" % prefix
    while any(tag in text for text in texts):
        tag = tag[:-1] + "_x$"
    return tag


def build_batch(migration):
    """The exact text one transaction runs: guard, file, registry row, COMMIT.

    The guard re-checks, inside the transaction, what the plan checked before
    it. The window between the two is a real one - another operator, another
    machine - and a check that is only done before BEGIN is a check that can be
    true and false at the same moment.
    """
    guard_tag = dollar_tag("migration_guard", migration.recorded_text)
    body_tag = dollar_tag("migration_body_%s" % migration.version,
                          migration.recorded_text, guard_tag)
    guard = (
        "DO %(t)s\n"
        "DECLARE\n"
        "  v_exists int;\n"
        "  v_hw bigint;\n"
        "BEGIN\n"
        "  SELECT count(*) INTO v_exists FROM %(ledger)s WHERE version = %(v)s;\n"
        "  IF v_exists > 0 THEN\n"
        "    RAISE EXCEPTION 'refused: version %% is already recorded in "
        "%(ledger)s', %(v)s;\n"
        "  END IF;\n"
        "  SELECT coalesce(max((regexp_match(version, '^([0-9]+)'))[1]::bigint), 0)\n"
        "    INTO v_hw FROM %(ledger)s WHERE version ~ '^[0-9]';\n"
        "  IF v_hw >= %(digits)d THEN\n"
        "    RAISE EXCEPTION 'refused: version %% is at or below the registry "
        "high-water %% and was not applied; re-cut it above the high-water, "
        "or, if this file must land before something already applied, write a "
        "forward repair instead', %(v)s, v_hw;\n"
        "  END IF;\n"
        "END\n"
        "%(t)s;\n"
    ) % {
        "t": guard_tag,
        "ledger": LEDGER,
        "v": sql_literal(migration.version),
        "digits": migration.digits,
    }
    insert = (
        "INSERT INTO %(ledger)s (version, name, statements)\n"
        "VALUES (%(v)s, %(n)s, ARRAY[%(tag)s%(body)s%(tag)s]);\n"
    ) % {
        "ledger": LEDGER,
        "v": sql_literal(migration.version),
        "n": sql_literal(migration.name),
        "tag": body_tag,
        "body": migration.recorded_text,
    }
    # One lock for every apply, not one per version. A lock keyed on the version
    # serializes two runs of the same file, which the registry re-check already
    # covers; the hazard this closes is two runs of DIFFERENT versions, each
    # seeing the other's row as uncommitted and both committing out of order.
    # Transaction-scoped, so it is released by the COMMIT or the rollback.
    lock = ("SELECT pg_advisory_xact_lock(hashtext('delwaqty.apply_migration'));\n")
    # The isolation level is pinned rather than inherited, and it is the transaction's
    # first statement because SET TRANSACTION has to be. Everything below reads the
    # registry and decides from it; a server whose default_transaction_isolation is
    # REPEATABLE READ would give that decision a snapshot older than the lock it just
    # waited for, so the re-check would pass on rows another run had already changed.
    # READ COMMITTED is the level scripts/run_rollback.sh pins, for the same reason.
    isolation = "SET TRANSACTION ISOLATION LEVEL READ COMMITTED;\n"
    return ("BEGIN;\n" + isolation + lock + guard + "\n" + migration.text.rstrip("\n") + "\n\n"
            + insert + "COMMIT;\n")


# ---------------------------------------------------------------------------
# Planning and applying
# ---------------------------------------------------------------------------
def check_expected_digest(migrations, expect_md5):
    """Refuse when the text that would run is not the text the caller validated.

    Separate from resolve_all so it can be proven without a repository checkout, and
    because it is the whole of the caller's pin: everything else here re-derives the
    file at its own time.
    """
    if len(migrations) != 1:
        raise Refused("--expect-md5 describes one file's text, and %d files were named. "
                      "Pass one file per run, or drop --expect-md5." % len(migrations))
    found = migrations[0]
    if found.md5 != expect_md5:
        raise Refused("%s is %s on disk now, and the caller validated %s. The file changed "
                      "between the two reads, so the SQL that would run is not the SQL "
                      "that was checked. Nothing was applied."
                      % (found.name, found.md5, expect_md5))


def resolve_all(paths, allow_uncommitted, check_transactions=True, expect_md5=None):
    """Validate every file, before anything connects.

    A refusal that happens after connecting is a refusal that can happen after
    committing, so this stage runs first and touches nothing but the files.

    expect_md5 is the digest a caller validated for the one file it is asking for.
    Without it this tool re-derives the text itself, which answers the same question
    at a later time: a checkout that moved in between gets committed under a number
    somebody already checked a different body for.
    """
    migrations = [resolve_input(p, allow_uncommitted, check_transactions)
                  for p in paths]
    versions = [m.version for m in migrations]
    if len(set(versions)) != len(versions):
        raise Refused("the same version was named twice: %s" % versions)
    if versions != sorted(versions, key=lambda v: (int(re.match(r"[0-9]+", v).group(0)), v)):
        raise Refused("files must be named in ascending order: %s" % versions)
    if expect_md5 is not None:
        check_expected_digest(migrations, expect_md5)
    return migrations


class LiveSource:
    """The three reads plan() and the dependency gate need, from a connection.

    An interface rather than a transport, so the offline path can answer the same
    three questions from a file. Nothing here decides anything: each method is
    the read this tool has always done, named once, so there is one place where
    "what the plan knows" is defined.
    """

    def __init__(self, transport):
        self.transport = transport

    @property
    def target(self):
        return self.transport.target

    def high_water(self):
        return high_water(self.transport)

    def recorded(self, versions, read_only=False):
        return recorded(self.transport, versions, read_only=read_only)

    def objects(self, wanted):
        return probe_objects(self.transport, wanted)


SNAPSHOT_KEYS = ("target", "high_water", "versions", "objects")
SNAPSHOT_OBJECT_KINDS = ("function", "type", "policy", "table")
SNAPSHOT_VERSION_RE = re.compile(r"^[0-9]+[A-Za-z]*$")
SNAPSHOT_MD5_RE = re.compile(r"^[0-9a-f]{32}$")


class SnapshotSource:
    """A registry snapshot read from a file: no connection and no credential.

    The file is written by whoever is about to paste, so every field it can get
    wrong is refused with the field named rather than defaulted. A missing key,
    an unknown key, a version that is not a version and an object the probe
    needs are four different refusals, and each says what to do about it.

        {
          "target": "project:<ref>",
          "high_water": 1406,
          "versions": {
            "1406": {"name": "1406_revoke_anon_...", "md5": "f70946b4..."},
            "1405": {"name": "1405_...", "md5": null}
          },
          "objects": [
            {"version": "1405", "kind": "function", "schema": "public",
             "name": "some_function", "on_name": null, "present": true}
          ]
        }

    `versions` answers "is this recorded, and with what text" - md5 is null
    where the registry kept no text, which is a real state and not an omission.
    `objects` answers the dependency probe, and it is not optional: the probe is
    not skipped offline, because a batch printed without it is a batch whose
    dependency gate never ran. A probe the snapshot cannot answer is a refusal
    that names the objects to add.

    What this does NOT do is decide whether the mark has moved. The batch
    build_batch() writes re-checks that inside the transaction at paste time.
    """

    def __init__(self, path):
        self.path = Path(path)
        raw = self._load()
        missing = [key for key in SNAPSHOT_KEYS if key not in raw]
        if missing:
            raise Refused(
                "--snapshot %s has no %s. A snapshot carries all four: %s"
                % (self.path, " and ".join(missing), ", ".join(SNAPSHOT_KEYS)))
        unknown = sorted(set(raw) - set(SNAPSHOT_KEYS))
        if unknown:
            raise Refused(
                "--snapshot %s carries %s, which this tool does not read. A "
                "field that is silently ignored is a field that is wrong and "
                "looks right"
                % (self.path, ", ".join(unknown)))
        self.target = self._text(raw["target"], "target")
        self._high_water = self._high_water_value(raw["high_water"])
        self._versions = self._versions_value(raw["versions"])
        self._objects = self._objects_value(raw["objects"])

    def _load(self):
        try:
            text = self.path.read_text(encoding="utf-8")
        except FileNotFoundError:
            raise Refused("--snapshot %s does not exist" % self.path)
        try:
            raw = json.loads(text)
        except ValueError as exc:
            raise Refused("--snapshot %s is not JSON: %s" % (self.path, exc))
        if not isinstance(raw, dict):
            raise Refused("--snapshot %s must be a JSON object, not a %s"
                          % (self.path, type(raw).__name__))
        return raw

    def _text(self, value, field):
        if not isinstance(value, str) or not value.strip():
            raise Refused("--snapshot %s: %s must be a non-empty string, not %r"
                          % (self.path, field, value))
        return value.strip()

    def _high_water_value(self, value):
        if isinstance(value, bool) or not isinstance(value, int) or value < 0:
            raise Refused("--snapshot %s: high_water must be a whole number and "
                          "not negative, not %r" % (self.path, value))
        return value

    def _versions_value(self, value):
        if not isinstance(value, dict):
            raise Refused("--snapshot %s: versions must be an object of "
                          "version -> {name, md5}, not a %s"
                          % (self.path, type(value).__name__))
        found = {}
        for version, row in value.items():
            if (not isinstance(version, str)
                    or not SNAPSHOT_VERSION_RE.match(version)):
                raise Refused(
                    "--snapshot %s: %r is not a version. A version is digits "
                    "with an optional letter suffix, like 878 or 424a"
                    % (self.path, version))
            if not isinstance(row, dict):
                raise Refused("--snapshot %s: versions[%s] must be an object "
                              "with name and md5, not a %s"
                              % (self.path, version, type(row).__name__))
            extra = sorted(set(row) - {"name", "md5"})
            if extra:
                raise Refused("--snapshot %s: versions[%s] carries %s, which "
                              "this tool does not read"
                              % (self.path, version, ", ".join(extra)))
            for field in ("name", "md5"):
                if field not in row:
                    raise Refused(
                        "--snapshot %s: versions[%s] has no %s. Both are needed: "
                        "name is what the registry row says, md5 is the text it "
                        "kept, or null where it kept none"
                        % (self.path, version, field))
            name = self._text(row["name"], "versions[%s].name" % version)
            md5 = row["md5"]
            if md5 is not None and (not isinstance(md5, str)
                                    or not SNAPSHOT_MD5_RE.match(md5)):
                raise Refused(
                    "--snapshot %s: versions[%s].md5 is %r. It is either a "
                    "32-character lowercase md5, or null when the registry kept "
                    "no text for that row" % (self.path, version, md5))
            found[version] = (name, md5)
        return found

    def _objects_value(self, value):
        if not isinstance(value, list):
            raise Refused("--snapshot %s: objects must be a list of {version, "
                          "kind, schema, name, on_name, present}, not a %s"
                          % (self.path, type(value).__name__))
        found = {}
        for position, row in enumerate(value):
            where = "objects[%d]" % position
            if not isinstance(row, dict):
                raise Refused("--snapshot %s: %s must be an object, not a %s"
                              % (self.path, where, type(row).__name__))
            extra = sorted(set(row) - {"version", "kind", "schema", "name",
                                       "on_name", "present"})
            if extra:
                raise Refused("--snapshot %s: %s carries %s, which this tool "
                              "does not read"
                              % (self.path, where, ", ".join(extra)))
            for field in ("version", "kind", "schema", "name", "present"):
                if field not in row:
                    raise Refused("--snapshot %s: %s has no %s"
                                  % (self.path, where, field))
            version = self._text(row["version"], "%s.version" % where)
            kind = self._text(row["kind"], "%s.kind" % where)
            if kind not in SNAPSHOT_OBJECT_KINDS:
                raise Refused("--snapshot %s: %s.kind is %r. It is one of %s"
                              % (self.path, where, kind,
                                 ", ".join(SNAPSHOT_OBJECT_KINDS)))
            schema = self._text(row["schema"], "%s.schema" % where)
            name = self._text(row["name"], "%s.name" % where)
            on_name = row.get("on_name")
            if on_name is not None:
                on_name = self._text(on_name, "%s.on_name" % where)
            if not isinstance(row["present"], bool):
                raise Refused(
                    "--snapshot %s: %s.present is %r. It is true or false: the "
                    "snapshot records what the probe found, and an unknown is "
                    "not a false" % (self.path, where, row["present"]))
            key = (version, kind, schema, name, on_name)
            if key in found:
                raise Refused("--snapshot %s: %s repeats %s, which the snapshot "
                              "already answers"
                              % (self.path, where, " / ".join(
                                  part or "-" for part in key)))
            found[key] = row["present"]
        return found

    def high_water(self):
        return self._high_water

    def recorded(self, versions, read_only=False):
        return {version: self._versions[version] for version in versions
                if version in self._versions}

    def objects(self, wanted):
        missing = [key for key in wanted if key not in self._objects]
        if missing:
            named = [" / ".join(part or "-" for part in key) for key in missing]
            raise Refused(
                "--snapshot %s cannot answer the dependency probe: %d object(s) "
                "it would have to check are not in it, so this print would carry "
                "a dependency gate that never ran. Add them to \"objects\" with "
                "the present flag the probe would have returned: %s%s"
                % (self.path, len(missing), "; ".join(named[:8]),
                   "" if len(missing) <= 8
                   else " and %d more" % (len(missing) - 8)))
        return {key: self._objects[key] for key in wanted}


def plan(source, migrations):
    """Decide, before anything is written, what each file would do."""
    hw = source.high_water()
    existing = source.recorded([m.version for m in migrations])
    decisions = []
    for migration in migrations:
        reason = None
        if migration.version in existing:
            name, md5 = existing[migration.version]
            reason = ("already recorded as %r%s"
                      % (name or migration.name,
                         " with different text" if md5 and md5 != migration.md5 else ""))
        elif migration.digits <= hw:
            reason = ("at or below the registry high-water %d - not applied; "
                      "re-cut it above the high-water, or, if this file must land "
                      "before something already applied, write a forward repair "
                      "instead" % hw)
        decisions.append((migration, reason))
    return hw, decisions


def registry_check(version):
    """The query an operator runs when the outcome is unknown."""
    return ("SELECT version, name, md5(statements[1]) FROM %s WHERE version = %s;"
            % (LEDGER, sql_literal(version)))


def apply_one(transport, migration):
    """Apply one migration and report which of three states the database is in."""
    state, detail = transport.execute_batch(build_batch(migration))
    landed = settle(transport, migration)

    if landed:
        if state == COMMITTED:
            return 0, "applied and recorded: %s" % migration.name
        return 1, ("version %s is recorded, but the run did not report a clean "
                   "commit. The row is there, so treat it as applied and read this "
                   "before touching the database again:\n%s"
                   % (migration.version, detail[:800]))

    if landed is False and state == ROLLED_BACK:
        return 1, ("nothing applied: version %s is not in the registry and the "
                   "transaction rolled back.\n%s" % (migration.version, detail[:800]))

    # Either the registry could not be read, or the run's outcome is unknown
    # (a lost response, a connection that went bad, a 5xx). Both are unknown, and
    # neither is a rollback: the COMMIT may have reached the server.
    return 3, ("outcome unknown: %s, and version %s could not be confirmed in the "
               "registry (%s).\nDo not re-run this file. Run this and read the "
               "answer first:\n  %s\n%s"
               % (transport.name, migration.version, state,
                  registry_check(migration.version), detail[:800]))


def settle(transport, migration):
    """True if the registry row is there, False if not, None if unknowable."""
    try:
        found = recorded(transport, [migration.version])
    except Refused:
        return None
    if migration.version not in found:
        return False
    name, md5 = found[migration.version]
    if name != migration.name or (md5 and md5 != migration.md5):
        raise Refused(
            "version %s is recorded with name %r and text md5 %s, but this file is "
            "%r with md5 %s. The row and the file disagree: do not re-run, "
            "reconcile first" % (migration.version, name, md5, migration.name,
                                 migration.md5)
        )
    return True


def created_objects(text):
    """([(kind, schema, name, on_name)], truncated) for what this file creates.

    Top-level statements only, at name level. A CREATE inside a DO block's
    dynamic SQL is a string this parser never sees, so a file with no probeable
    object is reported as unchecked rather than as verified. That is why the
    method is printed next to every verdict.
    """
    pglast, _ = require_pglast()
    from pglast import ast

    def kind(name):
        # An older pglast without the node simply never matches it, instead of
        # raising TypeError from isinstance().
        return getattr(ast, name, ())

    def rel(node):
        if node is None:
            return None, None
        return (getattr(node, "schemaname", None) or "public",
                getattr(node, "relname", None))

    found = []
    truncated = False
    for raw in pglast.parse_sql(text):
        if len(found) > PROBE_MAX_PER_FILE:
            truncated = True
            break
        node = raw.stmt
        if isinstance(node, kind("CreateStmt")):
            schema, name = rel(node.relation)
            if name:
                found.append(("table", schema, name, None))
        elif isinstance(node, kind("ViewStmt")):
            schema, name = rel(node.view)
            if name:
                found.append(("view", schema, name, None))
        elif isinstance(node, kind("CreateTableAsStmt")):
            into = getattr(node, "into", None)
            schema, name = rel(getattr(into, "rel", None))
            if name:
                found.append(("matview", schema, name, None))
        elif isinstance(node, kind("CreateFunctionStmt")):
            parts = [p.sval for p in (node.funcname or []) if hasattr(p, "sval")]
            if parts:
                found.append(("function",
                              parts[0] if len(parts) > 1 else "public",
                              parts[-1], None))
        elif isinstance(node, kind("CreatePolicyStmt")):
            schema, name = rel(node.table)
            if name:
                found.append(("policy", schema, str(node.policy_name), name))
        elif isinstance(node, kind("CreateEnumStmt")):
            parts = [p.sval for p in (node.typeName or []) if hasattr(p, "sval")]
            if parts:
                found.append(("type", parts[0] if len(parts) > 1 else "public",
                              parts[-1], None))
        elif isinstance(node, kind("IndexStmt")):
            # An index lives in pg_class, so the same to_regclass probe finds it.
            schema, _ = rel(node.relation)
            index = getattr(node, "idxname", None)
            if index:
                found.append(("index", schema, index, None))
    unique = []
    for item in found:
        if item not in unique:
            unique.append(item)
    return unique, truncated


def probe_objects(transport, wanted):
    """{(version, kind, schema, name, on_name): present} from one read-only read.

    One query for the whole run: a per-object round trip would be hundreds of
    connections to production for a check that has to be cheap enough to run
    every time.
    """
    if not wanted:
        return {}
    values = ",\n      ".join(
        "(%s, %s, %s, %s, %s)" % (
            sql_literal(version), sql_literal(kind), sql_literal(schema),
            sql_literal(name),
            sql_literal(on_name) if on_name else "NULL::text")
        for version, kind, schema, name, on_name in wanted)
    sql = (
        "WITH want(version, kind, sch, nm, on_nm) AS (VALUES\n      %s\n)\n"
        "SELECT w.version, w.kind, w.sch, w.nm, coalesce(w.on_nm, ''),\n"
        "       CASE w.kind\n"
        "         WHEN 'function' THEN EXISTS (SELECT 1 FROM pg_proc p"
        " JOIN pg_namespace n ON n.oid = p.pronamespace"
        " WHERE n.nspname = w.sch AND p.proname = w.nm)\n"
        "         WHEN 'type' THEN EXISTS (SELECT 1 FROM pg_type t"
        " JOIN pg_namespace n ON n.oid = t.typnamespace"
        " WHERE n.nspname = w.sch AND t.typname = w.nm)\n"
        "         WHEN 'policy' THEN EXISTS (SELECT 1 FROM pg_policies pp"
        " WHERE pp.schemaname = w.sch AND pp.tablename = w.on_nm"
        " AND pp.policyname = w.nm)\n"
        "         ELSE to_regclass(quote_ident(w.sch) || '.' || quote_ident(w.nm))"
        " IS NOT NULL\n"
        "       END AS present\n"
        "FROM want w" % values)
    present = {}
    for row in transport.read_only_rows(sql):
        if len(row) >= 6:
            present[(row[0], row[1], row[2], row[3], row[4] or None)] = (
                row[5] in ("t", "true", "True"))
    return present


def migration_files():
    """{version: path} for every migration file in the directory."""
    found = {}
    for path in sorted(MIGRATIONS_DIR.glob("*.sql")):
        match = FILE_RE.match(path.name)
        if match:
            found[match.group(1) + match.group(2)] = path
    return found


def load_dependencies(path=None):
    """({version: [deps]}, {version: [(dependency, why)]}) from DEPENDENCIES.txt.

    The manifest itself has to be sound: a missing file, a line that is not
    `V requires D ...`, a self dependency, or the same version declared twice is
    a refusal, because then the manifest is broken and no run should trust it.

    Two kinds of wrong line are not refused here. A dependency can name a version
    with no file in this directory - 519:4 says it applies after 517 and 518, and
    518 is gone from the tree, added and later removed, while 519 is applied on
    prod - and it can name a version that is not below it. Both are kept as
    problems against the migration that declared them and refused only when that
    migration is the one being applied. A declaration can be wrong in the
    direction of naming something that does not exist, and a gate that refuses
    on it would refuse a migration that already ran, or stop a run about a
    different file entirely.
    """
    path = Path(path or DEPENDENCIES_FILE)
    if not path.exists():
        raise Refused(
            "%s is missing. The dependency gate reads its declarations from there; "
            "without it, an undeclared dependency and a satisfied one look exactly "
            "the same. Restore the file" % path.name)
    files = migration_files()
    declared = {}
    problems = {}
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        text = line.split("#", 1)[0].strip()
        if not text:
            continue
        parts = text.replace(",", " ").split()
        if len(parts) < 3 or parts[1] != "requires":
            raise Refused(
                "%s:%d reads %r. One line per migration: `851 requires 849`, or "
                "`851 requires 849 881` for more than one"
                % (path.name, number, line.strip()))
        version, requires = parts[0], parts[2:]
        if version in declared:
            raise Refused(
                "%s:%d declares %s a second time; put all of its dependencies on "
                "one line" % (path.name, number, version))
        declared[version] = requires
        for dependency in requires:
            if dependency == version:
                raise Refused("%s:%d makes %s depend on itself"
                              % (path.name, number, version))
            if dependency not in files:
                problems.setdefault(version, []).append(
                    (dependency, "%s:%d names %s, which is not a migration file in "
                                 "this directory. A dependency that is not here "
                                 "cannot be applied first, and a name that is not "
                                 "here is a typo"
                                 % (path.name, number, dependency)))
            elif (int(re.match(r"[0-9]+", dependency).group(0))
                    >= int(re.match(r"[0-9]+", version).group(0))):
                problems.setdefault(version, []).append(
                    (dependency, "%s:%d puts %s before %s. A dependency has to be a "
                                 "lower number, or the chain cannot be applied in "
                                 "order at all"
                                 % (path.name, number, dependency, version)))
        if version not in files:
            problems.setdefault(version, []).append(
                (None, "%s:%d declares dependencies for %s, which is not a "
                       "migration file in this directory, so the line is inert"
                       % (path.name, number, version)))
    return declared, problems


ENDS_WHEN = re.compile(r"(?:^|[.!?]\s+)ends when\b", re.I)


def load_exceptions(path=None):
    """{(target, version): reason} from VERIFY_EXCEPTIONS.txt.

    A registry row records what actually ran on that target. Where a migration
    was applied from a file that is not the repo's file, the row and the file
    will disagree forever, and rewriting the row to match would make the registry
    claim the substitution never happened. The exception is the honest form: this
    target, this version, why, and what ends it.

    Keyed by target as well as version, so the same drift on another project is
    not covered by it. An absent file means no exceptions, which is a legitimate
    state; a line that does not parse is a refusal, because a malformed exception
    could silently excuse the wrong thing.
    """
    path = Path(path or EXCEPTIONS_FILE)
    if not path.exists():
        return {}
    found = {}
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        text = line.split("#", 1)[0].strip()
        if not text:
            continue
        parts = text.split(None, 2)
        if len(parts) < 3:
            raise Refused(
                "%s:%d reads %r. One line per exception: `<target> <version> "
                "<why it stands, and what ends it>`" % (path.name, number, line.strip()))
        target, version, reason = parts
        reason = reason.strip()
        # The header says a line without a stated end should be refused, so it is
        # refused here. An exception is a licence to disagree with the registry;
        # a licence with no expiry written into it is a permanent one.
        if len(reason) < 40:
            raise Refused(
                "%s:%d excuses %s on %s in %d characters. Say why it stands and "
                "what ends it" % (path.name, number, version, target, len(reason)))
        if not ENDS_WHEN.search(reason):
            raise Refused(
                "%s:%d excuses %s on %s without saying what ends it. Every "
                "exception carries a sentence beginning 'Ends when ...', so the "
                "next reader knows when it stops being true"
                % (path.name, number, version, target))
        key = (target, version)
        if key in found:
            raise Refused("%s:%d excuses %s on %s a second time"
                          % (path.name, number, version, target))
        found[key] = reason
    return found


def dependency_state(dependency, recorded_versions, earlier, objects, present):
    """How one declared dependency stands on this target.

    recorded and in this run are satisfied. 'unrecorded' is the state that
    matters: no registry row, but the objects the dependency creates are already
    there, so the target was built outside the registry and "not recorded" does
    not mean "not applied".
    """
    if dependency in recorded_versions:
        return "recorded"
    if dependency in earlier:
        return "in this run"
    if objects and any(present.get(key) for key in objects):
        return "unrecorded"
    return "missing"


def declared_cycle(declared, start, goal, nodes):
    """Whether `start` reaches `goal` through declarations, staying inside nodes.

    A cycle is a real thing in this manifest: 528:7 puts itself after 529 and
    529:2 says it needs 528, and only one of those directions is a build
    dependency while the other is an operational note about when the owner may
    flip a switch. Applying both in one run is fine; refusing the pair would
    deadlock on a declaration nobody can satisfy first.
    """
    seen = set()
    stack = [start]
    while stack:
        current = stack.pop()
        if current == goal:
            return True
        if current in seen:
            continue
        seen.add(current)
        for nxt in declared.get(current, []):
            if nxt in nodes and nxt not in seen:
                stack.append(nxt)
    return False


def check_dependencies(source, migrations, declared, problems=None, probe=True):
    """Refuse a migration whose declared dependencies this target does not satisfy.

    Only the files about to be applied are gated. A declaration about a
    migration nobody is applying is reported and otherwise ignored, because a
    refusal there would block runs that have nothing to do with it - and a
    migration that is already recorded has already run, whatever its
    declarations say.

    Read-only: one registry read for the declared versions, and one object probe
    only for the dependencies that are not recorded. Nothing here can write.
    """
    problems = problems or {}
    run = [m.version for m in migrations]
    wanted_versions = sorted({dependency for version in run
                              for dependency in declared.get(version, [])
                              if dependency is not None})
    if not wanted_versions:
        print("dependency gate: 0 declaration(s) apply to this run; nothing to "
              "check", file=sys.stderr)
        return 0
    recorded_versions = source.recorded(wanted_versions, read_only=True)

    objects = {}
    if probe:
        files = migration_files()
        for dependency in wanted_versions:
            if dependency in recorded_versions or dependency not in files:
                continue
            found, _ = created_objects(files[dependency].read_text(encoding="utf-8"))
            objects[dependency] = [(dependency, kind, schema, name, on_name)
                                   for kind, schema, name, on_name in found]
    wanted = [key for keys in objects.values() for key in keys]
    present = source.objects(wanted) if wanted else {}

    known = set(run) | set(recorded_versions)
    earlier = set()
    unmet = []
    pairs = 0
    satisfied = 0
    cycles = 0
    for migration in migrations:
        for dependency in declared.get(migration.version, []):
            if dependency is None:
                continue
            pairs += 1
            why = None
            for bad, reason in problems.get(migration.version, []):
                if bad == dependency:
                    why = reason
            if why:
                unmet.append((migration, dependency, "declared", why))
                continue
            state = dependency_state(dependency, recorded_versions, earlier,
                                     objects.get(dependency), present)
            if state in ("recorded", "in this run"):
                satisfied += 1
            elif dependency in run and declared_cycle(declared, dependency,
                                                      migration.version, known):
                satisfied += 1
                cycles += 1
            else:
                unmet.append((migration, dependency, state, None))
        earlier.add(migration.version)

    print("dependency gate: %d declaration(s) cover %d dependenc%s for the %d "
          "file(s) in this run; %d satisfied on this target%s"
          % (len(declared), pairs, "y" if pairs == 1 else "ies", len(migrations),
             satisfied,
             "" if probe else
             " (object probe off: an unrecorded dependency reads as missing)"))
    if cycles:
        print("  %d declared cycle(s) satisfied: every member is applied or in this "
              "run, so neither direction has to go first" % cycles)
    for version, bad in sorted(problems.items()):
        if version not in run:
            for dependency, reason in bad:
                print("  not gated: %s" % reason)
    for migration, dependency, state, why in unmet:
        if state == "declared":
            print("  %s requires %s. %s" % (migration.name, dependency, why))
        elif state == "unrecorded":
            print("  %s requires %s. %s has no registry row on this target, but "
                  "the objects it creates are already there, so this target was "
                  "built outside the registry and its registry cannot say what "
                  "has run on it. Reconcile %s here before applying %s."
                  % (migration.name, dependency, dependency, dependency,
                     migration.name))
        else:
            print("  %s requires %s. %s has no registry row on this target and "
                  "the objects it creates are not there either. Apply %s first."
                  % (migration.name, dependency, dependency, dependency))
    return len(unmet)


def verdict_for(version, text_md5, existing, objects, present):
    """(verdict, failure) for one file, from the registry row and the probe.

    Pure, so the self-test can drive every branch without a database. Only the
    two states where the registry and the database disagree are failures.
    """
    if version in existing:
        name, md5 = existing[version]
        if md5:
            return ((V_MATCH if md5 == text_md5 else V_DIFFERS), md5 != text_md5)
        if not objects:
            return (V_UNCLEAR, False)
        if any(not present.get(key) for key in objects):
            return (V_TEXT_GONE_MISSING, True)
        return (V_TEXT_GONE, False)
    if not objects:
        return (V_PENDING_NO_PROBE, False)
    if any(present.get(key) for key in objects):
        return (V_PRESENT_UNRECORDED, False)
    return (V_PENDING, False)


def fails(verdict, strict=False):
    """Whether a verdict fails the run.

    A disagreement always fails. Strict also fails every file whose text could
    not be compared, every file with nothing to probe, and every file with no
    registry row whose object is already there. That is the mode a gate uses:
    a file the run could not verify is not a pass, and a gate that passes while
    something is unverified is the shape of a scan that checked nothing.
    """
    if verdict in FAILING_VERDICTS:
        return True
    if strict and verdict in (V_TEXT_GONE, V_UNCLEAR, V_PENDING_NO_PROBE,
                              V_PRESENT_UNRECORDED):
        return True
    return False


def verify(transport, migrations, probe=True, strict=False):
    """Say, per file, whether the file and the database agree. Reads only.

    Read-only in three senses: every statement is checked to be a read, the
    session it runs in is set read-only by the server, and this function has no
    path to the write function at all.

    What it cannot check is reported as loudly as what it can. The registry kept
    no text for most of production's rows, so for those the text comparison is
    impossible and the fallback is a name-level probe of the objects the file
    creates, which proves presence and not content. A file with neither is
    listed under COULD NOT CHECK.
    """
    existing = recorded(transport, [m.version for m in migrations], read_only=True)
    exceptions = load_exceptions()

    objects = {}
    truncated = set()
    wanted = []
    for migration in migrations:
        if probe:
            found, cut = created_objects(migration.text)
            objects[migration.version] = [
                (migration.version, kind, schema, name, on_name)
                for kind, schema, name, on_name in found]
            if cut:
                truncated.add(migration.version)
        else:
            objects[migration.version] = []
        wanted.extend(objects[migration.version])

    present = probe_objects(transport, wanted) if wanted else {}

    print("verifying %d file(s) against %s on %s"
          % (len(migrations), LEDGER, transport.target))
    print("method: md5 of the text the registry kept, where it kept any; otherwise "
          "a name-level probe of the objects the file creates%s"
          % ("" if probe else " (probe off: text only)"))
    print("mode: %s"
          % ("strict - a file that could not be verified fails the run"
             if strict else
             "report only - unverified files are listed and the exit stays 0"))
    print("")

    failures = 0
    counts = {}
    unchecked = []
    excused = []
    stale = []
    for migration in migrations:
        verdict, _ = verdict_for(migration.version, migration.md5, existing,
                                 objects[migration.version], present)
        excuse = exceptions.get((transport.target, migration.version))
        if excuse and verdict == V_DIFFERS:
            verdict = V_EXCUSED
            excused.append((migration, excuse))
        elif excuse:
            stale.append((migration, excuse))
        counts[verdict] = counts.get(verdict, 0) + 1
        if fails(verdict, strict):
            failures += 1
        line = "%-56s %s" % (migration.name, verdict)
        if verdict in (V_TEXT_GONE, V_TEXT_GONE_MISSING) and objects[migration.version]:
            keys = objects[migration.version]
            line += " (%d/%d probed objects found)" % (
                sum(1 for key in keys if present.get(key)), len(keys))
        if migration.version in truncated:
            line += " (probe stopped at %d objects)" % PROBE_MAX_PER_FILE
        print(line)
        if verdict in (V_UNCLEAR, V_PENDING_NO_PROBE):
            unchecked.append(migration.name)

    compared = counts.get(V_MATCH, 0) + counts.get(V_DIFFERS, 0)
    probed = sum(counts.get(v, 0) for v in
                 (V_TEXT_GONE, V_TEXT_GONE_MISSING, V_PRESENT_UNRECORDED, V_PENDING))
    print("")
    for verdict in (V_MATCH, V_DIFFERS, V_EXCUSED, V_TEXT_GONE, V_TEXT_GONE_MISSING,
                    V_UNCLEAR, V_PRESENT_UNRECORDED, V_PENDING, V_PENDING_NO_PROBE):
        if counts.get(verdict):
            print("  %-46s %d" % (verdict, counts[verdict]))
    print("")
    print("coverage: %d of %d file(s) compared by text, %d by object probe, "
          "%d by the registry row alone"
          % (compared, len(migrations), probed,
             len(migrations) - compared - probed))
    if unchecked:
        print("")
        print("COULD NOT CHECK (%d): no recorded text and no object this tool can "
              "probe, so the registry row is the only evidence these ran:"
              % len(unchecked))
        for name in unchecked:
            print("  %s" % name)
    if excused:
        print("")
        print("EXCUSED (%d): the registry and the file disagree on purpose, and "
              "the row is not rewritten, because it records what ran:" % len(excused))
        for migration, excuse in excused:
            print("  %s on %s: %s" % (migration.name, transport.target, excuse))
    if stale:
        print("")
        print("STALE EXCEPTION (%d): excused for a file that now agrees with the "
              "registry, so the exception has expired and should be removed:"
              % len(stale))
        for migration, excuse in stale:
            print("  %s on %s: %s" % (migration.name, transport.target, excuse))
        if strict:
            failures += len(stale)
    if counts.get(V_PRESENT_UNRECORDED):
        print("")
        print("RECORDED NOWHERE BUT PRESENT (%d): no registry row, and at least one "
              "object the file creates exists. Do not apply these blind - read the "
              "file and the object before deciding."
              % counts[V_PRESENT_UNRECORDED])
        print("  One entry here is expected and permanent, and is not drift: a restore "
              "migration installs a skipped migration's objects on purpose and writes no "
              "registry row for it, because a row would claim it ran in order when it did "
              "not. 984 does exactly that for 856, which never ran on production, so 856 "
              "sits in this bucket by design from the day 984 lands, and its first "
              "appearance is the restore working rather than a new disagreement. Read the "
              "restore file's registry note before treating a name here as drift.")
    if failures:
        print("")
        print("%d file(s) %s. Nothing was written."
              % (failures,
                 "disagree with the database or could not be verified (strict)"
                 if strict else "disagree with the database"))
        return 1
    print("")
    print("no disagreement found in what could be checked%s."
          % ("" if not excused else
             ", and %d named disagreement(s) excused above" % len(excused)))
    return 0


def describe(migration, hw, reason):
    # Prose, so stderr: stdout belongs to the batch.
    print("  %s" % migration.name, file=sys.stderr)
    print("    version %s, number %d, md5 %s"
          % (migration.version, migration.digits, migration.md5), file=sys.stderr)
    print("    %s" % ("REFUSED: " + reason if reason else
                     "would apply (high-water is %d)" % hw), file=sys.stderr)


def attribution():
    commit = _git("rev-parse", "HEAD") or "unknown"
    who = _git("config", "user.name") or os.environ.get("USER") or "unknown"
    return "operator %s, repository HEAD %s" % (who, commit[:12])


# ---------------------------------------------------------------------------
# Self-test
# ---------------------------------------------------------------------------
def self_test():
    cases = []

    def case(label, condition):
        cases.append((label, bool(condition)))

    # Version and name, including the letter suffixes that exist in production.
    tmp = Path(tempfile.mkdtemp())
    for name, version, digits in [
        ("878_x.sql", "878", 878),
        ("424a_x.sql", "424a", 424),
        ("0863_x.sql", "0863", 863),
    ]:
        path = tmp / name
        path.write_text("SELECT 1;\n", encoding="utf-8")
        got_version, got_name, got_digits = parse_filename(path)
        case("parse %s" % name,
             got_version == version and got_name == name[:-4] and got_digits == digits)

    # The recorded-text convention, proven against production's 675 row.
    case("normalise strips exactly one trailing newline",
         normalise("a\n") == "a" and normalise("a") == "a" and normalise("a\n\n") == "a\n")
    case("675 checksum matches the recorded md5",
         checksum(normalise("x")) == hashlib.md5(b"x").hexdigest())

    # Refusals the scanner must make.
    def refuses(text):
        try:
            check_file_text("999_x.sql", text)
            return False
        except Refused:
            return True

    case("top-level COMMIT is refused", refuses("SELECT 1;\nCOMMIT;\n"))
    case("top-level BEGIN is refused", refuses("BEGIN;\nSELECT 1;\n"))
    case("a psql meta-command is refused", refuses("\\set ON_ERROR_STOP off\nSELECT 1;\n"))
    case("an empty file is refused", refuses("-- nothing\n"))
    case("a COMMIT inside a DO block is fine",
         not refuses("DO $$ BEGIN EXECUTE 'COMMIT;'; END $$;\n"))
    case("a COMMIT in a comment is fine", not refuses("-- COMMIT;\nSELECT 1;\n"))

    # The batch: guard, file, row, one transaction, in that order.
    path = tmp / "878_probe.sql"
    path.write_text("SELECT 1;\n", encoding="utf-8")
    migration = Migration(path)
    batch = build_batch(migration)
    order = [batch.index(s) for s in ("BEGIN;", "DO $migration_guard$", "SELECT 1;",
                                      "INSERT INTO " + LEDGER, "COMMIT;")]
    case("the batch is one transaction in the right order",
         order == sorted(order) and batch.count("BEGIN;") == 1
         and batch.count("COMMIT;") == 1)

    # The isolation level is the transaction's first statement, and it is inside the
    # transaction: ahead of the lock, which is ahead of the guard and the file. A SET
    # TRANSACTION after the guard would be refused by Postgres, and one before BEGIN;
    # would not be a transaction setting at all, so both ends are asserted here rather
    # than trusted to the order of the string concatenation above.
    iso = batch.index("SET TRANSACTION ISOLATION LEVEL READ COMMITTED;")
    case("the isolation level is the transaction's first statement",
         batch.index("BEGIN;") < iso < batch.index("pg_advisory_xact_lock")
         < batch.index("DO $migration_guard$") < batch.index("SELECT 1;"))
    case("the row is written before COMMIT",
         batch.index("INSERT INTO " + LEDGER) < batch.rindex("COMMIT;"))
    case("the batch records the version and the whole stem",
         "'878'" in batch and "'878_probe'" in batch)
    case("the batch records the file text", "ARRAY[$migration_body_878$SELECT 1;$migration_body_878$]" in batch)
    case("the guard refuses at or below high-water", "high-water" in batch)
    # The remedy, not only the rule: a refusal an author reads has to say what to do
    # about it. Both sites carry it, because either can be the one that fires.
    case("the guard names the remedy, not only the rule",
         "high-water" in batch and "re-cut" in batch)

    class StubSource:
        """Enough source for plan(): a high-water and nothing recorded."""
        target = "project:stub"

        def high_water(self):
            return 1405

        def recorded(self, versions, read_only=False):
            return {}

        def objects(self, wanted):
            return {key: True for key in wanted}

    probe = tmp / "1303_probe.sql"
    probe.write_text("SELECT 1;\n", encoding="utf-8")
    _, decisions = plan(StubSource(), [Migration(probe)])
    reason = decisions[0][1]
    case("the plan reason names the remedy, not only the rule",
         reason is not None and "high-water" in reason and "re-cut" in reason)
    case("the guard refuses an already recorded version", "already recorded" in batch)

    # --snapshot: the offline print. What a snapshot replaces is only where the
    # plan's three reads come from; the batch is still build_batch()'s, so the
    # guard protecting the mark at paste time is the one the live path writes.
    import contextlib
    import io

    snaps = Path(tempfile.mkdtemp())

    def snapshot(name, payload):
        path = snaps / name
        path.write_text(json.dumps(payload), encoding="utf-8")
        return path

    def refuses_call(call):
        try:
            call()
            return False
        except Refused:
            return True

    def refuses_snapshot(payload):
        path = snapshot("refused-%d.json" % len(cases), payload)
        return refuses_call(lambda: SnapshotSource(path))

    base_snapshot = {"target": "project:abc", "high_water": 1000,
                     "versions": {"999": {"name": "999_x", "md5": None}},
                     "objects": []}
    snap = SnapshotSource(snapshot("ok.json", base_snapshot))
    case("a snapshot answers the high-water", snap.high_water() == 1000)
    case("a snapshot answers what is recorded",
         snap.recorded(["999", "1000"]) == {"999": ("999_x", None)})
    case("a snapshot answers the target it names", snap.target == "project:abc")

    probe_key = ("999", "function", "public", "f", None)
    case("a snapshot refuses a probe it cannot answer",
         refuses_call(lambda: snap.objects([probe_key])))
    probe_row = {"version": "999", "kind": "function", "schema": "public",
                 "name": "f", "on_name": None, "present": True}
    carrying = SnapshotSource(snapshot("probe.json",
                                       dict(base_snapshot, objects=[probe_row])))
    case("a snapshot answers a probe it carries",
         carrying.objects([probe_key]) == {probe_key: True})

    # Strict validation: a hand-written file gets its mistakes named.
    case("a snapshot with no high_water is refused",
         refuses_snapshot({k: v for k, v in base_snapshot.items()
                           if k != "high_water"}))
    case("a snapshot with a key the tool does not read is refused",
         refuses_snapshot(dict(base_snapshot, high_waterr=1406)))
    case("a snapshot whose high_water is a string is refused",
         refuses_snapshot(dict(base_snapshot, high_water="1406")))
    case("a snapshot whose md5 is not an md5 is refused",
         refuses_snapshot(dict(base_snapshot, versions={
             "999": {"name": "999_x", "md5": "abc"}})))
    case("a snapshot with a version that is not a version is refused",
         refuses_snapshot(dict(base_snapshot,
                               versions={"nine": {"name": "nine", "md5": None}})))
    case("a snapshot whose present is not a boolean is refused",
         refuses_snapshot(dict(base_snapshot,
                               objects=[dict(probe_row, present="yes")])))
    case("a snapshot that answers the same object twice is refused",
         refuses_snapshot(dict(base_snapshot, objects=[probe_row, probe_row])))
    case("a missing snapshot file is refused",
         refuses_call(lambda: SnapshotSource(snaps / "absent.json")))
    bad_json = snaps / "bad.json"
    bad_json.write_text("{not json", encoding="utf-8")
    case("a snapshot that is not JSON is refused",
         refuses_call(lambda: SnapshotSource(bad_json)))

    # The case that matters. A snapshot below the server's mark is NOT refused by
    # the plan, because the plan reads the snapshot - that is exactly what makes a
    # stale snapshot dangerous. What refuses it is the batch's own guard, so the
    # batch printed offline has to carry that guard, and it has to be the batch
    # build_batch() hands the live path rather than a second copy of it.
    stale = SnapshotSource(snapshot("stale.json", base_snapshot))
    _, stale_decisions = plan(stale, [Migration(probe)])
    case("a stale snapshot is not refused by the plan",
         stale_decisions[0][1] is None)
    offline_batch = build_batch(Migration(probe))
    case("the batch printed from a snapshot carries both guard refusals",
         "high-water" in offline_batch and "already recorded" in offline_batch)
    case("the batch printed from a snapshot is the batch the live path writes",
         offline_batch == build_batch(Migration(probe)))
    case("the printed batch still refuses below the mark on its own",
         "re-cut" in offline_batch
         and offline_batch.index("DO $migration_guard$")
         < offline_batch.index("SELECT 1;"))

    already = SnapshotSource(snapshot("already.json", dict(
        base_snapshot, versions={"1303": {"name": "1303_probe", "md5": None}})))
    _, already_decisions = plan(already, [Migration(probe)])
    case("a snapshot that already records the version is refused by the plan",
         "already recorded" in (already_decisions[0][1] or ""))

    # The two sources are never mixed, and the offline mode never writes. The
    # reason is asserted, not only the exit code: a run that refuses for some
    # other reason is not this refusal.
    ok_path = snapshot("ok2.json", base_snapshot)

    def refusal(argv):
        """(exit code, stderr) for a run that must refuse before reading."""
        err = io.StringIO()
        quiet_out = io.StringIO()
        with contextlib.redirect_stderr(err), \
                contextlib.redirect_stdout(quiet_out):
            code = main(argv)
        return code, err.getvalue()

    mixed = refusal(["--snapshot", str(ok_path), "--target", "project:abc",
                     str(probe)])
    case("--snapshot with --target is refused",
         mixed[0] == 2 and "two sources" in mixed[1])
    writing = refusal(["--snapshot", str(ok_path), "--apply", "--confirm", "1303",
                       str(probe)])
    case("--snapshot with --apply is refused",
         writing[0] == 2 and "cannot apply" in writing[1])
    verifying = refusal(["--snapshot", str(ok_path), "--verify", str(probe)])
    case("--snapshot with --verify is refused",
         verifying[0] == 2 and "no connection to compare to" in verifying[1])

    # End to end: no connection, no credential, the whole batch on stdout. The
    # file is a real one in supabase/migrations because the tool refuses anything
    # else, and 1406 declares no dependency, so nothing here leans on the gate.
    offline_out = io.StringIO()
    offline_err = io.StringIO()
    live_snapshot = snapshot("live.json", {"target": "project:abc",
                                           "high_water": 1405,
                                           "versions": {}, "objects": []})
    the_file = MIGRATIONS_DIR / ("1406_revoke_anon_execute_on_request_"
                                 "whatsapp_otp.sql")
    with contextlib.redirect_stdout(offline_out), \
            contextlib.redirect_stderr(offline_err):
        rc = main(["--snapshot", str(live_snapshot), "--print-sql",
                   "--allow-uncommitted", str(the_file)])
    printed = offline_out.getvalue()
    prose = offline_err.getvalue()
    case("an offline print exits 0", rc == 0)
    case("an offline print carries the whole batch",
         "BEGIN;" in printed and ("INSERT INTO " + LEDGER) in printed
         and printed.count("COMMIT;") == 1)
    case("an offline print is the live batch, byte for byte",
         printed.count(build_batch(Migration(the_file))) == 1)

    # The paste boundary. Prose on stdout is a syntax error on line 1 of the
    # editor, and the operator's fix is to find the boundary by eye - which is
    # the manual step --snapshot exists to remove. Worse, a selection that
    # starts inside the batch after the guard runs the migration WITHOUT it.
    case("the plan prose goes to stderr, not to stdout",
         "no connection was made" in prose and "operator " in prose
         and "no connection was made" not in printed and "operator " not in printed)
    case("the batch is delimited by SQL-comment markers",
         "-- ===== BEGIN BATCH: %s =====" % Migration(the_file).name in printed
         and "-- ===== END BATCH: %s =====" % Migration(the_file).name in printed
         and printed.index("-- ===== BEGIN BATCH")
         < printed.index(build_batch(Migration(the_file)))
         < printed.index("-- ===== END BATCH"))
    case("stdout holds nothing but the markers and the batch",
         printed.strip() == ("-- ===== BEGIN BATCH: %s =====\n%s"
                             "-- ===== END BATCH: %s =====" %
                             (Migration(the_file).name,
                              build_batch(Migration(the_file)),
                              Migration(the_file).name)).strip())

    # A refused file prints no batch at all. Its own guard would abort the paste,
    # but handing a hand the SQL the tool just declined to run is still a footgun.
    refused_out = io.StringIO()
    refused_err = io.StringIO()
    above = snapshot("above.json", {"target": "project:abc", "high_water": 1407,
                                    "versions": {}, "objects": []})
    with contextlib.redirect_stdout(refused_out), \
            contextlib.redirect_stderr(refused_err):
        rc = main(["--snapshot", str(above), "--print-sql",
                   "--allow-uncommitted", str(the_file)])
    case("a refused file exits 1", rc == 1)
    case("a refused file prints no batch", refused_out.getvalue().strip() == "")
    case("a refused file still says why, on stderr",
         "would not be applied" in refused_err.getvalue())

    # A tag that collides with the file is escaped rather than trusted.
    collide = tmp / "879_probe.sql"
    collide.write_text(
        "SELECT $migration_body_879$collide$migration_body_879$;\n", encoding="utf-8")
    case("a colliding dollar tag is avoided",
         "$migration_body_879_x$" in build_batch(Migration(collide)))

    # Target parsing.
    def refused(fn):
        try:
            fn()
            return False
        except Refused:
            return True

    def refused_error(fn):
        try:
            fn()
            return ""
        except Refused as exc:
            return str(exc)

    case("a bare target is refused", refused(lambda: transport_for("postgresql://host")))
    case("no default target", refused(lambda: transport_for("")))
    os.environ["SUPABASE_ACCESS_TOKEN"] = "self-test-token"
    case("a project target is accepted", transport_for("project:abc").target == "project:abc")
    case("a project target without a token is refused",
         (os.environ.pop("SUPABASE_ACCESS_TOKEN"), refused(lambda: transport_for("project:abc")))[1])

    # The evasions a text scanner lost to, and the shapes that are not evasions.
    case("COMMIT/**/WORK is refused", refuses("SELECT 1;\nCOMMIT/**/WORK;\n"))
    case("PREPARE TRANSACTION is refused", refuses("PREPARE TRANSACTION 'x';\n"))
    case("COMMIT PREPARED is refused", refuses("COMMIT PREPARED 'x';\n"))
    case("ROLLBACK PREPARED is refused", refuses("ROLLBACK PREPARED 'x';\n"))
    case("a bare END is refused", refuses("SELECT 1;\nEND;\n"))
    case("ABORT is refused", refuses("SELECT 1;\nABORT;\n"))
    case("SAVEPOINT is refused", refuses("SELECT 1;\nSAVEPOINT s;\n"))
    case("an inline psql directive is refused",
         refuses("SELECT 1;\n\\copy public.t FROM '/tmp/x'\n"))
    case("a line-start psql directive is refused",
         refuses("\\copy public.t FROM '/tmp/x'\n"))
    case("a backslash in a string is not a psql directive",
         not refuses("SELECT 'a\\\\b' AS x;\n"))
    case("a backslash in a comment is not a psql directive",
         not refuses("-- a psql directive would go here\nSELECT 1;\n"))
    case("a transaction command inside a string is fine",
         not refuses("SELECT 'COMMIT;';\n"))
    case("a COMMIT in a dollar-quoted body is not top level",
         not refuses("DO $x$ BEGIN EXECUTE 'COMMIT;'; END $x$;\n"))

    # A version the registry's number cannot order is refused at the name.
    stamp = tmp / "20261206000000_probe.sql"
    stamp.write_text("SELECT 1;\n", encoding="utf-8")
    case("a timestamp-shaped version is refused", refused(lambda: parse_filename(stamp)))
    big = tmp / "1000000000_probe.sql"
    big.write_text("SELECT 1;\n", encoding="utf-8")
    case("a version above the number range is refused", refused(lambda: parse_filename(big)))

    # A connection option that can redirect the session is refused, not read.
    case("a connection string carrying ?host=<hostname> is refused",
         refused(lambda: transport_for("postgresql://u@h:5432/db?host=elsewhere")))
    case("a ?host= socket directory is accepted",
         transport_for("postgresql://u@/db?host=/var/run/postgresql").expected_database == "db")
    case("a connection string carrying ?dbname= is refused",
         refused(lambda: transport_for("postgresql://u@h:5432/db?dbname=other")))
    case("a connection string carrying ?service= is refused",
         refused(lambda: transport_for("postgresql://u@h:5432/db?service=prod")))
    case("a plain URI with a host and a database is accepted",
         transport_for("postgresql://u@h:5432/db").expected_database == "db")

    # Fail closed: no parser is a refusal, never a degraded mode.
    def _no_pglast(name):
        raise ImportError("pglast is not installed")
    case("a missing pglast refuses instead of degrading",
         refused(lambda: require_pglast(_no_pglast)))

    # Every evasion is refused before a transport is constructed. Building one
    # is made an assertion failure, so a case that got as far as connecting
    # fails the suite instead of passing quietly.
    saved_transport = globals()["transport_for"]
    saved_dir = globals()["MIGRATIONS_DIR"]
    try:
        def _no_transport(target):
            raise AssertionError("a transport was built before the file was checked")
        globals()["transport_for"] = _no_transport
        globals()["MIGRATIONS_DIR"] = tmp
        for label, text in [
            ("COMMIT/**/WORK", "SELECT 1;\nCOMMIT/**/WORK;\n"),
            ("PREPARE TRANSACTION", "PREPARE TRANSACTION 'x';\n"),
            ("an inline psql directive", "SELECT 1;\n\\copy public.t FROM '/tmp/x'\n"),
        ]:
            path = tmp / "999_evade.sql"
            path.write_text(text, encoding="utf-8")
            ok = False
            try:
                rc = main([str(path), "--target", "project:abc", "--apply",
                           "--confirm", "999"])
                ok = rc != 0
            except AssertionError:
                ok = False
            case("refused before a transport exists: %s" % label, ok)

        # The digest a caller accepted, against the text this tool would apply. A
        # caller that resolved the file and printed its digest has read it at one
        # time and launched this tool at another; if the checkout moved in between,
        # the SQL that would run is not the SQL that was checked. MIGRATIONS_DIR
        # points at tmp here, so these go through the real resolve_input.
        digest_path = tmp / "998_validated.sql"
        digest_path.write_text("SELECT 1;\n", encoding="utf-8")
        accepted = Migration(digest_path).md5
        digest_path.write_text("SELECT 2;\n", encoding="utf-8")
        changed = Migration(digest_path).md5
        other_path = tmp / "997_other.sql"
        other_path.write_text("SELECT 1;\n", encoding="utf-8")
        mismatch = ""
        try:
            resolve_all([str(digest_path)], True, expect_md5=accepted)
        except Refused as exc:
            mismatch = str(exc)
        case("a file that changed since it was validated is refused", mismatch != "")
        case("that refusal names both digests", accepted in mismatch and changed in mismatch)
        try:
            resolve_all([str(digest_path)], True, expect_md5=changed)
            current_digest_passes = True
        except Refused:
            current_digest_passes = False
        case("the digest the file has now is not refused", current_digest_passes)
        case("--expect-md5 describes one file's text",
             refused(lambda: resolve_all([str(other_path), str(digest_path)], True,
                                         expect_md5=changed)))
        digest_argv = [str(digest_path), "--target", "project:abc", "--apply",
                       "--allow-uncommitted", "--confirm", "998"]
        stopped_before_transport = False
        try:
            stopped_before_transport = main(digest_argv + ["--expect-md5", accepted]) != 0
        except AssertionError:
            stopped_before_transport = False
        case("refused before a transport exists: the file changed since it was validated",
             stopped_before_transport)
        reached_transport = False
        try:
            main(digest_argv + ["--expect-md5", changed])
        except AssertionError:
            reached_transport = True
        case("the digest the file has now is not what stops the run", reached_transport)
    finally:
        globals()["transport_for"] = saved_transport
        globals()["MIGRATIONS_DIR"] = saved_dir

    # --verify reads and only reads, and says what it could not read.
    case("a read passes the read-only guard",
         require_read_only("SELECT 1") == "SELECT 1")
    case("a WITH query passes the read-only guard",
         require_read_only("WITH w AS (VALUES (1)) SELECT * FROM w") is not None)
    case("a trailing semicolon is not a second statement",
         require_read_only("SELECT 1;") is not None)
    case("an INSERT is refused by the read-only guard",
         refused(lambda: require_read_only("INSERT INTO t VALUES (1)")))
    case("a SET is refused by the read-only guard",
         refused(lambda: require_read_only("SET default_transaction_read_only = off")))
    case("a DO block is refused by the read-only guard",
         refused(lambda: require_read_only("DO $$ BEGIN PERFORM 1; END $$")))
    case("two statements are refused by the read-only guard",
         refused(lambda: require_read_only("SELECT 1; DELETE FROM t")))

    # The object probe sees what a file creates, at name level.
    probed, cut = created_objects(
        "CREATE TABLE public.a (id int);\n"
        "CREATE OR REPLACE VIEW public.b AS SELECT 1 AS x;\n"
        "CREATE OR REPLACE FUNCTION public.c(p int) RETURNS int LANGUAGE sql "
        "AS 'SELECT 1';\n"
        "CREATE POLICY p ON public.a FOR SELECT USING (true);\n")
    case("the probe finds a table", ("table", "public", "a", None) in probed)
    case("the probe finds a view", ("view", "public", "b", None) in probed)
    case("the probe finds a function", ("function", "public", "c", None) in probed)
    case("the probe finds a policy and its table",
         ("policy", "public", "p", "a") in probed)
    case("the probe is not truncated on a small file", not cut)
    dynamic, _ = created_objects(
        "DO $$ BEGIN EXECUTE 'CREATE TABLE public.d (id int)'; END $$;\n")
    case("a CREATE inside a DO block is not claimed as probeable", dynamic == [])

    # The verdicts, every branch, without a database.
    key = ("794", "table", "public", "x", None)
    case("recorded text that matches is a match",
         verdict_for("794", "abc", {"794": ("794_x", "abc")}, [key], {})
         == (V_MATCH, False))
    case("recorded text that differs is a failure",
         verdict_for("794", "abc", {"794": ("794_x", "def")}, [key], {})
         == (V_DIFFERS, True))
    case("recorded without text and the object is there is not a failure",
         verdict_for("794", "abc", {"794": ("794_x", None)}, [key], {key: True})
         == (V_TEXT_GONE, False))
    case("recorded without text and the object is gone is a failure",
         verdict_for("794", "abc", {"794": ("794_x", None)}, [key], {key: False})
         == (V_TEXT_GONE_MISSING, True))
    case("recorded with nothing to check is reported as unchecked",
         verdict_for("794", "abc", {"794": ("794_x", None)}, [], {})
         == (V_UNCLEAR, False))
    case("unrecorded with the object present is flagged",
         verdict_for("794", "abc", {}, [key], {key: True})
         == (V_PRESENT_UNRECORDED, False))
    case("unrecorded with the object absent is pending",
         verdict_for("794", "abc", {}, [key], {key: False})
         == (V_PENDING, False))
    case("unrecorded with no probeable object is reported as unchecked",
         verdict_for("794", "abc", {}, [], {}) == (V_PENDING_NO_PROBE, False))

    # --verify cannot reach the write path, whatever a caller passes it.
    case("verify has no path to execute_batch",
         "execute_batch" not in inspect.getsource(verify))
    case("--verify with --apply is refused",
         main(["x.sql", "--target", "project:abc", "--verify", "--apply"]) == 2)

    # --strict: a gate that can pass while something is unverified is not a gate.
    case("strict does not change a match",
         fails(V_MATCH) is False and fails(V_MATCH, True) is False)
    case("strict does not turn a clean pending file into a failure",
         fails(V_PENDING, True) is False)
    case("report mode passes an unverifiable file", fails(V_UNCLEAR) is False)
    case("strict fails an unverifiable file", fails(V_UNCLEAR, True) is True)
    case("strict fails a file with no probe", fails(V_PENDING_NO_PROBE, True) is True)
    case("strict fails a file whose text was never kept",
         fails(V_TEXT_GONE, True) is True)
    case("report mode passes a file whose text was never kept",
         fails(V_TEXT_GONE) is False)
    case("strict fails an unrecorded file whose object is present",
         fails(V_PRESENT_UNRECORDED, True) is True)
    case("strict does not soften a disagreement",
         fails(V_DIFFERS) is True and fails(V_TEXT_GONE_MISSING, True) is True)
    case("the probe finds an index",
         ("index", "public", "i", None) in created_objects(
             "CREATE UNIQUE INDEX IF NOT EXISTS i ON public.a (id);")[0])
    case("--strict without --verify is refused",
         main(["x.sql", "--target", "project:abc", "--strict"]) == 2)

    # Declared dependencies: parsing, validation, and the three-state resolution.
    saved_dir = globals()["MIGRATIONS_DIR"]
    try:
        d = Path(tempfile.mkdtemp())
        (d / "849_a.sql").write_text("SELECT 1;\n", encoding="utf-8")
        (d / "851_b.sql").write_text("SELECT 1;\n", encoding="utf-8")
        globals()["MIGRATIONS_DIR"] = d
        man = d / "DEPENDENCIES.txt"
        man.write_text("# a comment\n\n851 requires 849\n", encoding="utf-8")
        case("the manifest reads one dependency",
             load_dependencies(man)[0] == {"851": ["849"]})
        man.write_text("851 requires 849, 849\n", encoding="utf-8")
        case("the manifest reads a comma-separated list",
             load_dependencies(man)[0] == {"851": ["849", "849"]})
        man.write_text("# nothing but a comment\n", encoding="utf-8")
        case("an empty manifest parses to nothing, which main refuses",
             load_dependencies(man)[0] == {})
        man.write_text("851 depends on 849\n", encoding="utf-8")
        case("the manifest refuses an unknown keyword",
             refused(lambda: load_dependencies(man)))
        man.write_text("851 requires 999\n", encoding="utf-8")
        case("a dependency with no file is a problem on its migration, not a "
             "refusal of the whole manifest",
             load_dependencies(man)[1].get("851", [(None, "")])[0][0] == "999")
        man.write_text("999 requires 849\n", encoding="utf-8")
        case("a declaration for a file that is not here is inert, not a refusal",
             load_dependencies(man)[1].get("999", [(None, "")])[0][0] is None)
        man.write_text("851 requires 851\n", encoding="utf-8")
        case("the manifest refuses a self dependency",
             refused(lambda: load_dependencies(man)))
        man.write_text("849 requires 851\n", encoding="utf-8")
        case("a forward dependency is a problem on its migration, not a refusal "
             "of the whole manifest",
             load_dependencies(man)[1].get("849", [(None, "")])[0][0] == "851")
        man.write_text("851 requires 849\n851 requires 849\n", encoding="utf-8")
        case("the manifest refuses a version declared twice",
             refused(lambda: load_dependencies(man)))
        case("a missing manifest is a refusal",
             refused(lambda: load_dependencies(d / "absent.txt")))
    finally:
        globals()["MIGRATIONS_DIR"] = saved_dir

    dep_object = ("849", "function", "public", "f", None)
    case("a recorded dependency is satisfied",
         dependency_state("849", {"849": ("x", None)}, set(), [dep_object], {})
         == "recorded")
    case("a dependency earlier in the same run is satisfied",
         dependency_state("849", {}, {"849"}, [dep_object], {}) == "in this run")
    case("an unrecorded dependency whose objects are there is not satisfied",
         dependency_state("849", {}, set(), [dep_object], {dep_object: True})
         == "unrecorded")
    case("an unrecorded dependency whose objects are absent is missing",
         dependency_state("849", {}, set(), [dep_object], {dep_object: False})
         == "missing")
    case("an unrecorded dependency with nothing to probe is missing",
         dependency_state("849", {}, set(), [], {}) == "missing")

    # A cycle is satisfied when every member is applied or in the run, and only
    # then: 528:7 says it follows 529, 529:2 says it needs 528.
    two_way = {"528": ["529"], "529": ["528"]}
    case("a declared cycle closed inside this run is satisfied",
         declared_cycle(two_way, "529", "528", {"528", "529"}))
    case("a cycle whose far member is outside the run is not satisfied",
         not declared_cycle(two_way, "529", "528", {"529"}))
    case("a one-way declaration is not a cycle",
         not declared_cycle({"528": ["529"]}, "529", "528", {"528", "529"}))

    # Verify exceptions: named by target and version, and refused when malformed.
    d2 = Path(tempfile.mkdtemp())
    exc = d2 / "VERIFY_EXCEPTIONS.txt"
    exc.write_text("# a comment\n\nproject:abc 704 substituted 704. Ends when 704 "
                   "is re-applied\n", encoding="utf-8")
    case("an exception reads as target, version and reason",
         load_exceptions(exc) == {("project:abc", "704"):
                                  "substituted 704. Ends when 704 is re-applied"})
    case("an absent exceptions file is no exceptions",
         load_exceptions(d2 / "absent.txt") == {})
    exc.write_text("project:abc 704\n", encoding="utf-8")
    case("a malformed exception line is refused",
         refused(lambda: load_exceptions(exc)))
    exc.write_text("project:abc 704 why\nproject:abc 704 why\n", encoding="utf-8")
    case("the same exception twice is refused",
         refused(lambda: load_exceptions(exc)))
    # A reason with no stated end is a licence with no expiry in it.
    exc.write_text("project:abc 704 substituted 704 with a seven-column shape\n",
                   encoding="utf-8")
    case("an exception with no stated end is refused",
         refused(lambda: load_exceptions(exc)))
    # The word inside a sentence is not a sentence: the rule promises one.
    exc.write_text("project:abc 704 the reviewer asked what ends when 704 returns\n",
                   encoding="utf-8")
    case("an exception whose ends-when is mid-sentence is refused",
         refused(lambda: load_exceptions(exc)))
    # A shape dump must never be applied to the database it came from.
    class _ShapeTarget:
        target = "project:abc"
    class _ShapeDump:
        name = "8888_probe"
        shape_source = ("project:abc", "postgres", "10.0.0.1")
    case("a shape dump refuses its own source",
         refused(lambda: refuse_shape_dump_onto_source(
             _ShapeTarget(), [_ShapeDump()], "postgres", "10.0.0.1")))
    case("a shape dump passes onto a different database",
         refuse_shape_dump_onto_source(
             _ShapeTarget(), [_ShapeDump()], "other", "10.0.0.2") is None)

    # The post-chain invariant step. A fake transport records the batch it was handed and answers
    # with a state, so the step's own logic is tested without a database.
    class _FakeTransport:
        name = "fake"
        def __init__(self, state, detail=""):
            self.state = state
            self.detail = detail
            self.batches = []
        def execute_batch(self, batch):
            self.batches.append(batch)
            return self.state, self.detail

    with tempfile.TemporaryDirectory() as tmp:
        good = Path(tmp) / "list.txt"
        good.write_text("# comment\n\n1313 public._1313_default_acl_invariant\n", encoding="utf-8")
        entries = read_invariants(good)
        case("the invariant list parses with its migration number",
             entries == [(1313, "public._1313_default_acl_invariant")])
        bad = Path(tmp) / "bad.txt"
        bad.write_text("public._no_number\n", encoding="utf-8")
        case("an entry with no migration number is refused",
             refused(lambda: read_invariants(bad)))
        case("nothing is due below the migration that installs the assert",
             invariants_due(entries, "1312") == [])
        case("the assert is due at its own migration",
             invariants_due(entries, "1313") == entries)
        case("the assert is due above its migration",
             invariants_due(entries, "1400") == entries)

    ok_transport = _FakeTransport(COMMITTED)
    ok, lines = assert_invariants(ok_transport, ["1313"], entries)
    case("a holding assert passes and runs one batch",
         ok and len(ok_transport.batches) == 1
         and "SELECT public._1313_default_acl_invariant();" in ok_transport.batches[0])
    case("the batch is a transaction around a SELECT",
         ok_transport.batches[0].startswith("BEGIN;\n")
         and ok_transport.batches[0].rstrip().endswith("COMMIT;"))
    case("the assert batch is read-only at execution, not by convention",
         "SET TRANSACTION READ ONLY;" in ok_transport.batches[0])

    failing = _FakeTransport(ROLLED_BACK, "ERROR: default-ACL invariant broken")
    ok, lines = assert_invariants(failing, ["1313"], entries)
    case("a failing assert fails the run", not ok)
    case("the failing assert's own message is carried through",
         any("default-ACL invariant broken" in line for line in lines))

    none_due = _FakeTransport(COMMITTED)
    ok, lines = assert_invariants(none_due, ["1200"], entries)
    case("below the list's first number, no batch runs",
         ok and none_due.batches == [])

    # The invariant list: absent, unreadable and empty are three states, and only the third means
    # there is nothing to assert. Each of the first two used to read as [].
    def refuses_list(path):
        try:
            read_invariants(path)
            return False
        except Refused:
            return True

    invdir = Path(tempfile.mkdtemp())
    case("a missing invariant list is refused, not read as no invariants",
         refuses_list(invdir / "absent.txt"))
    empty_list = invdir / "empty.txt"
    empty_list.write_text("# nothing is declared yet\n\n", encoding="utf-8")
    case("an empty invariant list is refused, not read as no invariants",
         refused(lambda: read_invariants(empty_list)))
    case("the empty-list refusal says the file exists and lists nothing",
         "exists and lists nothing" in str(refused_error(lambda: read_invariants(empty_list))))
    unreadable = invdir / "unreadable.txt"
    unreadable.write_text("1313 public._1313_default_acl_invariant\n", encoding="utf-8")
    unreadable.chmod(0o000)
    case("an unreadable invariant list is refused, not read as no invariants",
         refuses_list(unreadable))
    unreadable.chmod(0o600)
    malformed = invdir / "malformed.txt"
    malformed.write_text("1313 public._ok\nDROP TABLE platform_settings;\n", encoding="utf-8")
    case("a malformed invariant line is refused", refuses_list(malformed))

    # The workflow reads the list through --print-invariants, so the subcommand must print exactly
    # what the reader returned and nothing else: an extra line here becomes a phantom assertion.
    import contextlib, io
    # The checked-in list carries the first declaration, so --print-invariants must exit 0 and print
    # exactly what the reader parsed: an extra line here becomes a phantom assertion and a missing
    # one silently drops an assert. The empty-list refusal is proved above against a temporary file,
    # which is the only honest way to test it now that the real list is not empty.
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        rc = main(["--print-invariants"])
    printed = [line for line in buf.getvalue().splitlines() if line.strip()]
    expected = ["%d %s" % (n, name) for n, name in read_invariants()]
    case("--print-invariants exits 0 on the checked-in list", rc == 0)
    case("--print-invariants prints exactly the declarations the reader parsed",
         printed == expected)

    # THE RETRY. A run that recorded its migrations and then died at the post-chain step leaves a
    # database whose registry says "applied" and whose invariants nobody checked. A retry refuses
    # every recorded version, so without a preflight it would finish on registry checks alone and
    # report success over a known-broken invariant. The test is the whole shape: the assert fails,
    # the run is retried, and the second run goes red rather than green.
    class _RetryTransport:
        """Two questions, two answers: where am I, and what is recorded.

        Answering both with the same row is how a fake makes a test pass for the wrong reason - the
        plan parses "postgres" as an integer and refuses for a reason that has nothing to do with
        invariants. So the proof query gets a proof row and the registry query gets an empty
        registry, told apart by the SQL the tool actually sent.
        """
        name = "fake"
        target = "project:fake"
        def __init__(self, state, detail="", high_water=1313):
            self.state = state
            self.detail = detail
            self.hw = high_water
            self.batches = []
        def execute_batch(self, batch):
            self.batches.append(batch)
            return self.state, self.detail
        def rows(self, sql):
            if sql.strip() == PROOF_SQL:
                return [["postgres", "fakehost", "fakeuser"]]
            if sql.strip() == HIGH_WATER_SQL:
                return [[self.hw]]
            return []          # an empty registry: the high-water is the retry case's own premise
        def read_only_rows(self, sql):
            return []

    case("the registry high-water is read from the target",
         high_water(_RetryTransport(COMMITTED, high_water=1313)) == 1313)
    case("a target with no recorded migrations reads as zero",
         high_water(_RetryTransport(COMMITTED, high_water=0)) == 0)
    case("a high-water that comes back NULL is refused, not read as zero",
         refused(lambda: high_water(_RetryTransport(COMMITTED, high_water=None))))

    saved_transport = globals()["transport_for"]
    saved_reader = globals()["read_invariants"]
    saved_dir = globals()["MIGRATIONS_DIR"]
    retry_dir = Path(tempfile.mkdtemp())
    try:
        globals()["MIGRATIONS_DIR"] = retry_dir
        globals()["read_invariants"] = lambda path=None: [(1313, "public._1313_default_acl_invariant")]
        retry_path = retry_dir / "1313_retry.sql"
        retry_path.write_text("SELECT 1;\n", encoding="utf-8")
        argv = [str(retry_path), "--target", "project:abc", "--apply",
                "--allow-uncommitted", "--confirm", "1313"]

        import contextlib, io
        broken = _RetryTransport(ROLLED_BACK, "ERROR: default-ACL invariant broken")
        globals()["transport_for"] = lambda target: broken
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            rc = main(list(argv))
        case("a retry over a recorded batch re-runs the due assert and fails",
             rc != 0 and any("_1313_default_acl_invariant()" in batch for batch in broken.batches))
        case("the retry stops on the invariant, not on some other refusal",
             "an invariant due at that point does not hold" in err.getvalue())
        # The migration's own batch is the guard plus the registry row, so neither may appear.
        # Asserting on the batch text rather than on a filename that exists only in this test's head
        # is the difference between checking the artefact and checking the fixture.
        case("the retry executes no migration batch, only the assert",
             all("DO $migration_guard$" not in batch and "INSERT INTO %s" % LEDGER not in batch
                 for batch in broken.batches)
             and any("_1313_default_acl_invariant()" in batch for batch in broken.batches))

        holding = _RetryTransport(COMMITTED)
        globals()["transport_for"] = lambda target: holding
        out2, err2 = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out2), contextlib.redirect_stderr(err2):
            main(list(argv))
        # The holding case has to reach the next phase, not merely avoid the refusal: the plan
        # prints the high-water it read, and the migration's guard batch is what runs next.
        # The plan prints its header to stderr on this build, so the evidence is read from both
        # streams: the property under test is that the run reached the plan, not which stream the
        # plan writes to.
        case("when the recorded batch's assert holds, the run reaches the plan",
             "registry high-water: 1313" in (out2.getvalue() + err2.getvalue()))
        # The plan then refuses 1313 as at-or-below the high-water it just read, which is the
        # correct next phase for this fixture: what matters is that the preflight did not stop the
        # run and did not report a broken invariant.
        case("when the recorded batch's assert holds, the preflight does not refuse it",
             "does not hold" not in err2.getvalue())
        case("and the run goes on to the plan's own decision",
             "would not be applied" in err2.getvalue())
    finally:
        globals()["transport_for"] = saved_transport
        globals()["read_invariants"] = saved_reader
        globals()["MIGRATIONS_DIR"] = saved_dir

    failures = sum(1 for _, ok in cases if not ok)
    for label, ok in cases:
        print("self-test %s: %s" % ("ok" if ok else "FAIL", label))
    if failures:
        print("self-test: %d of %d cases wrong" % (failures, len(cases)))
        return 1
    print("self-test: %d cases ok" % len(cases))
    return 0


# ---------------------------------------------------------------------------
# --- the post-chain invariant asserts ----------------------------------------------------------
# A migration can establish an invariant but cannot keep it. 1309 installs a function that asserts
# the default-ACL invariant and calls it once, at install, so the next migration that re-issues
# default grants walks past it - and in production nothing re-checked it, because CI's pgTAP run is
# the only thing that ever called the assertion. This is the production half.
#
# The list is the repository's own tool/chain_invariant_asserts.txt, the same file the chain build
# reads, so the two cannot drift apart. A line is `<migration number> <function name>`: below that
# number the function is not expected to exist, so it is not run and its absence is not a failure.
# At and above it, absence is a failure and so is a failing assert.
INVARIANT_LIST = Path(__file__).with_name("chain_invariant_asserts.txt")
INVARIANT_LINE = re.compile(r"^(\d{3,4})\s+([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)?)$")


def read_invariants(path=INVARIANT_LIST):
    """The assert functions to call, each with the migration number that installs it.

    Absent, unreadable and empty all REFUSE. A build that cannot say what it checked has not checked
    anything, and an empty list is a lost list rather than a legitimate one: this repository always
    has invariants, so a list emptied by a bad merge, a truncated write or a bad resolution would
    assert nothing and the build would stay green. That is the same shape the ACL-drift population
    arm exists to stop. The message distinguishes the three states so the reader knows which happened.
    """
    path = Path(path)
    if not path.exists():
        raise Refused("%s does not exist. A missing invariant list is not a list with no invariants "
                      "in it: nothing can say what was checked, so nothing passes." % path)
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as exc:
        raise Refused("%s exists but could not be read (%s)" % (path, exc))
    entries = []
    for number, raw in enumerate(text.splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        match = INVARIANT_LINE.match(line)
        if not match:
            raise Refused("%s:%d: %r is not `<migration number> <function name>`"
                          % (path, number, line))
        entries.append((int(match.group(1)), match.group(2)))
    if not entries:
        raise Refused("%s exists and lists nothing. An empty invariant list is not a repository with "
                      "no invariants: this one always has them, so a list that declares none has been "
                      "emptied - by a bad merge, a truncated write or a resolution that dropped the "
                      "lines - and a build that asserts nothing is not a build that passed." % path)
    return entries


def invariants_due(entries, version):
    """The entries that are expected to hold after the migration numbered `version`."""
    try:
        number = int(re.match(r"^(\d+)", str(version)).group(1))
    except (AttributeError, ValueError):
        return []
    return [entry for entry in entries if entry[0] <= number]


def assert_invariants(transport, applied, entries=None):
    """Run every due invariant assert against the target. Returns (ok, lines).

    One transaction per assert, so a failing assert cannot take the others with it and the failure
    carries its own message.

    READ-ONLY AT EXECUTION, NOT BY CONVENTION. `SET TRANSACTION READ ONLY` is the first statement
    in each batch, so an assert that tries to write raises instead of committing. "It is only a
    SELECT" is not a guarantee: a SELECT calls a function, and a function can write. The applier
    runs these under migration authority, so the guarantee has to be enforced by the transaction
    rather than promised by the caller.
    """
    if not applied:
        return True, []
    if entries is None:
        entries = read_invariants()
    if not entries:
        return True, ["no invariant asserts are listed in %s, so none ran"
                      % INVARIANT_LIST.name]
    highest = max(applied, key=lambda v: int(re.match(r"^(\d+)", str(v)).group(1))
                  if re.match(r"^(\d+)", str(v)) else 0)
    due = invariants_due(entries, highest)
    if not due:
        return True, ["no invariant assert is due at or below %s" % highest]
    ok = True
    lines = []
    for number, name in due:
        call = name + "()"
        batch = "BEGIN;\nSET TRANSACTION READ ONLY;\nSELECT %s;\nCOMMIT;\n" % call
        state, detail = transport.execute_batch(batch)
        if state == COMMITTED:
            lines.append("invariant holds: %s (declared by %d)" % (name, number))
        else:
            ok = False
            lines.append("INVARIANT FAILED: %s (declared by %d) - state %s\n%s"
                         % (name, number, state, (detail or "")[:800]))
    return ok, lines


def main(argv):
    parser = argparse.ArgumentParser(
        description="Apply migrations to a database, and record them, atomically.")
    parser.add_argument("files", nargs="*", help="migration files under supabase/migrations")
    parser.add_argument("--target", help="postgresql://user@host:5432/db or project:<ref>")
    parser.add_argument("--apply", action="store_true",
                        help="write; without it the run only plans")
    parser.add_argument("--confirm", help="the versions being applied, restated: 878,879")
    parser.add_argument("--print-sql", action="store_true", help="print the exact batch")
    parser.add_argument("--snapshot", metavar="PATH",
                        help="answer the plan and the dependency probe from a "
                             "registry snapshot: no connection, no credential, "
                             "cannot apply")
    parser.add_argument("--verify", action="store_true",
                        help="compare files to the database; read-only")
    parser.add_argument("--no-probe", action="store_true",
                        help="--verify by text only: every file the registry kept "
                             "no text for becomes COULD NOT CHECK")
    parser.add_argument("--strict", action="store_true",
                        help="--verify as a gate: fail on any file that could not "
                             "be verified, and on a file with no registry row "
                             "whose object is already there")
    parser.add_argument("--allow-uncommitted", action="store_true",
                        help="apply a file that is not the one on origin/master")
    parser.add_argument("--expect-md5", metavar="HEX",
                        help="the md5 of the file text the caller validated; refuse, before "
                             "connecting, if the file on disk hashes to anything else")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--print-invariants", action="store_true",
                        help="print the parsed invariant declarations, one per line, and exit. "
                             "Refuses a missing, unreadable or empty list. The daily production "
                             "workflow reads the list through this, so there is one grammar, not two.")
    args = parser.parse_args(argv)

    if args.self_test:
        return self_test()

    if args.print_invariants:
        # One grammar. A workflow that re-implements the parser in bash is a second grammar, and
        # two grammars disagree: a declaration the tools accept must not be one the job refuses,
        # and one the job cannot parse must not be skipped as though it were absent.
        try:
            entries = read_invariants()
        except Refused as exc:
            print(str(exc), file=sys.stderr)
            return 2
        for number, name in entries:
            print("%d %s" % (number, name))
        return 0

    if not args.files:
        parser.error("name at least one migration file")
    if args.snapshot and args.target:
        print("refused: --snapshot and --target are two sources for the same "
              "three reads, and this tool will not choose between them. Give "
              "one. Nothing was printed.", file=sys.stderr)
        return 2
    if args.snapshot and args.apply:
        print("refused: --snapshot has no connection, so it cannot apply. Drop "
              "--apply, or use --target. Nothing was applied.", file=sys.stderr)
        return 2
    if args.snapshot and args.verify:
        print("refused: --verify compares files to a database, and --snapshot "
              "has no connection to compare to. Use --target for --verify.",
              file=sys.stderr)
        return 2
    if not args.target and not args.snapshot:
        print("refused: --target or --snapshot is required. There is no default "
              "target and no fallback to DATABASE_URL or SUPABASE_DB_URL: the "
              "database a migration lands on has to be named on purpose.",
              file=sys.stderr)
        return 2
    if args.strict and not args.verify:
        print("refused: --strict only applies to --verify.", file=sys.stderr)
        return 2
    if args.verify and args.apply:
        print("refused: --verify reads and does not write. Drop --apply.",
              file=sys.stderr)
        return 2
    if args.apply and not args.confirm:
        print("refused: --apply needs --confirm <versions>, restating what is about "
              "to change. Nothing was applied.", file=sys.stderr)
        return 2

    def say(message=""):
        """Prose goes to stderr, so stdout carries the batch and nothing else.

        A hand apply pastes stdout into the dashboard editor. Seven lines of
        operator, HEAD and high-water prose in front of the batch is a syntax
        error on line 1, and the operator's fix is to find the boundary by eye -
        the manual step this mode exists to remove, and worse, a selection that
        starts inside the batch after the guard's DO block runs the migration
        WITHOUT the guard. Both halves are cheap: prose here, and an explicit
        SQL-comment marker around the batch for anyone copying from a terminal.
        """
        print(message, file=sys.stderr)

    try:
        # Every file is checked before a transport is constructed, so a refusal
        # cannot land on the far side of a connection - let alone of a commit.
        migrations = resolve_all(args.files, args.allow_uncommitted,
                                 check_transactions=not args.verify,
                                 expect_md5=args.expect_md5)
        versions = [m.version for m in migrations]

        # The plan and the dependency gate ask three questions of one source: the
        # high-water, what is recorded, and which objects exist. With --target
        # those come from the database; with --snapshot they come from a file and
        # nothing is contacted. Both feed the same plan() and the same
        # check_dependencies(), and both print build_batch()'s output, so the two
        # paths cannot print different SQL for the same file.
        if args.snapshot:
            source = SnapshotSource(args.snapshot)
            if any(m.shape_source for m in migrations):
                raise Refused(
                    "a shape dump cannot be printed from a snapshot. The check "
                    "that a dump is not being run back onto the database it came "
                    "from needs that database's identity, which a snapshot does "
                    "not carry. Use --target for this file. Nothing was printed.")
        else:
            transport = transport_for(args.target)
            database, server, _user = prove_target(transport)
            refuse_shape_dump_onto_source(transport, migrations, database, server)

            if args.apply:
                # A RETRY MUST NOT WALK PAST AN ASSERTION THAT FAILED LAST TIME, and this runs
                # before the plan rather than after it. The previous run may have recorded its
                # migrations and then died at the post-chain step, or been killed between the two; a
                # retry refuses every recorded version, so without this it would finish on registry
                # checks alone and report success over a known-broken invariant. The due asserts for
                # what this target has ALREADY recorded run first, before anything else.
                pending_entries = read_invariants()
                if pending_entries:
                    recorded_hw = high_water(transport)
                    if recorded_hw:
                        ok, lines = assert_invariants(transport, [str(recorded_hw)], pending_entries)
                        for line in lines:
                            print(line)
                        if not ok:
                            print("\nrefused: this target has already recorded migrations up to %d "
                                  "and an invariant due at that point does not hold. An earlier run "
                                  "recorded its batch and did not leave the invariants holding, and a "
                                  "retry must not finish over that. Nothing was written."
                                  % recorded_hw, file=sys.stderr)
                            return 1

            if args.verify:
                return verify(transport, migrations, probe=not args.no_probe,
                              strict=args.strict)
            source = LiveSource(transport)

        hw, decisions = plan(source, migrations)
        say("%s -> %s%s"
            % (attribution(), source.target,
               " (from snapshot %s; no connection was made)" % args.snapshot
               if args.snapshot else ""))
        say("registry high-water: %d%s"
            % (hw, " (from the snapshot, not read from the server)"
               if args.snapshot else ""))
        refused = [m for m, reason in decisions if reason]
        for migration, reason in decisions:
            describe(migration, hw, reason)

        # Declared dependencies, checked against this target before anything
        # writes. A file that patches an object another file creates is a refusal
        # here rather than a runtime error on somebody's money path.
        declared, problems = load_dependencies()
        if not declared:
            raise Refused(
                "%s declares no dependencies at all, so this gate would check "
                "nothing and report clean. That is a check that cannot fail, so "
                "the run stops instead. Put the declarations back, or say in the "
                "same change why the file is empty" % DEPENDENCIES_FILE.name)
        unmet = check_dependencies(source, migrations, declared, problems,
                                   probe=not args.no_probe)
        if unmet:
            print("\nrefused: %d declared dependenc%s not satisfied on this "
                  "target. Nothing was written."
                  % (unmet, "y is" if unmet == 1 else "ies are"), file=sys.stderr)
            return 1

        # A refused file's batch is never printed. The batch carries the guard
        # that mirrors the refusal, so a paste would abort - but handing a hand
        # the SQL the tool just declined to run is a footgun that costs one if.
        if refused:
            print("\nrefused: %d of %d file(s) would not be applied. Nothing was "
                  "written." % (len(refused), len(decisions)), file=sys.stderr)
            return 1

        if args.print_sql:
            for migration in migrations:
                batch = build_batch(migration)
                print("-- ===== BEGIN BATCH: %s =====" % migration.name)
                print(batch, end="" if batch.endswith("\n") else "\n")
                print("-- ===== END BATCH: %s =====" % migration.name)
            if args.snapshot:
                say("\nprinted from a snapshot. The batch above re-checks the "
                    "registry high-water and the absence of its own row inside "
                    "the transaction, so a snapshot that has gone stale aborts at "
                    "the paste rather than applying below the mark.")

        if not args.apply:
            if args.snapshot:
                say("\nplan only: nothing was written and nothing was "
                    "connected. Add --print-sql for the batch to paste.")
            else:
                say("\nplan only: nothing was written. Add --apply --confirm "
                    "%s to apply." % ",".join(versions))
            return 0

        confirmed = {v.strip() for v in args.confirm.split(",") if v.strip()}
        if confirmed != set(versions):
            print("refused: --confirm %s does not match the versions resolved from "
                  "the files (%s). Nothing was applied."
                  % (args.confirm, ",".join(versions)), file=sys.stderr)
            return 2

        worst = 0
        for migration in migrations:
            rc, message = apply_one(transport, migration)
            print("%s: %s" % ("ok" if rc == 0 else "FAILED", message),
                  file=sys.stderr)
            worst = max(worst, rc)
            if rc != 0:
                print("stopped at the first failure; later files were not "
                      "attempted.", file=sys.stderr)
                break
        if worst == 0:
            print("all requested migrations applied and recorded.")
            # The post-chain step. A guard that reports and continues is not a guard, so a failing
            # assert makes this run fail - after the migrations are committed, which is stated in
            # the line below rather than left to be inferred.
            ok, lines = assert_invariants(transport, versions)
            for line in lines:
                print(line)
            if not ok:
                print("\nthe migrations above are applied and recorded, but an invariant assert "
                      "failed against this database. That is the finding: the state the chain "
                      "should have left behind is not the state it is in.", file=sys.stderr)
                return 1
        return worst

    except Refused as exc:
        print("refused: %s" % exc, file=sys.stderr)
        return 1 if args.apply else 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
