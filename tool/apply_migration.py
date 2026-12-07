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
matches the repository file with the final newline removed). 315 rows carry no
`statements` at all - the 293 that 212 backfilled without text, and 22 numeric
rows (357, 430, 431, 471 and the 18 from 676 up) - so for those there is nothing
left to compare a file against. This tool writes `statements` again, because a
registry that does not keep the text cannot answer "is the file I am about to
apply the one that was applied here".

THE GUARANTEES

  * One file, one transaction, and the registry row written inside it. The
    row's INSERT is the last statement before COMMIT, so "applied" and
    "recorded" cannot disagree: a failure anywhere rolls back the schema change
    and the row together, and a committed transaction leaves both.
  * Refuses a file whose number is at or below the registry's high-water. The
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
    Where the registry kept no text for a version - 315 of production's 557 rows,
    the 293 that 212 backfilled without text and 22 numeric ones (357, 430, 431,
    471 and the 18 from 676 up) - it falls back to a name-level probe of the
    objects the file creates, which proves presence and
    not content. A file with neither is listed under COULD NOT CHECK rather than
    counted as verified: a verify that quietly skips what it cannot do reports a
    clean run over the part it looked at. --strict turns that into a failure - any
    file whose text could not be compared, any file with nothing to probe, and any
    file with no registry row whose object is already there - and it is the mode
    the applier's own gate should use: a gate that can pass while something is
    unverified is the shape of a scan that checked nothing. Applied to the chain
    you are about to apply it can pass; applied to all 557 rows of production's
    history it cannot, because the registry kept no text for 315 of them, and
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

THE SEVEN WHOSE FILE IS NOT THEIR PRE-IMAGE (measured 2026-12-07)

  The registry does not always hold the file, so the file is not always the
  thing that was applied. Of the 242 rows carrying recorded statement text,
  216 hold their file byte for byte and 15 hold a sha256 that still matches it
  (429, 435, 438-449, 451). Seven do not:

      392, 393, 395, 397, 398, 399, 400

  Each of those seven recorded a hand-built prod extract instead: a narrower
  statement with a pre-image guard and a verify block, applying only part of
  the file because production had already moved past the file's version of it.
  399 is the clearest case. Its recorded header excludes
  _provision_business_target because prod's body (07304c06) was newer than the
  file's copy, and the body still in
  supabase/migrations/399_service_category_vocabulary.sql hashes to 07fffdd4.

  For these seven the repository file is NOT production's pre-image, and a
  route that reads the file and applies it runs something production has never
  run. This tool must do one of two things with them, and it has to be stated
  here rather than remembered at run time: carry their recorded extracts out of
  supabase_migrations.schema_migrations, or refuse them by number and declare
  them out of scope by name. Applying the file is not an option that exists for
  these seven.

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

    # The same, as a gate: a file that could not be verified at all fails too.
    tool/apply_migration.py --target ... --verify --strict supabase/migrations/*.sql

    tool/apply_migration.py --self-test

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
V_MATCH_MISSING = ("matches the recorded text, but objects it creates are "
                   "MISSING")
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
    # 392, 393, 395, 397, 398, 399 and 400 are the seven whose recorded
    # statement is a prod extract narrower than their file: for them the file
    # below is not production's pre-image. See THE SEVEN WHOSE FILE IS NOT
    # THEIR PRE-IMAGE above. This path applies the file, so those seven must be
    # refused here or applied from their recorded extracts, not from a path.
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
def parse_psql_rows(out):
    """Rows of fields from psql -A -F \x1f -R \x1e output.

    psql ends its output with a newline after the last record, and with the
    record separator sitting only between records that newline lands inside the
    last field of the last row. Left in, a recorded md5 read through this
    parser comes back as '4f51...e5\\n', never equals the file's md5, and
    settle() then reports "the row and the file disagree: do not re-run" for a
    run that committed cleanly. Exactly one trailing newline is removed, so a
    value that genuinely ends with a newline keeps it.
    """
    if out.endswith("\n"):
        out = out[:-1]
    if not out:
        return []
    chunks = out.split("\x1e")
    if chunks and chunks[-1] == "":
        chunks.pop()
    return [record.split("\x1f") for record in chunks]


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
        # -R sets the record separator, so a value containing newlines stays one
        # row. Splitting the output into lines instead cut every multiline
        # function body into fragments, and the fragments compared as if they
        # were bodies: a transport fault that read as a fact about the target.
        rc, out, err = self._run(["-t", "-A", "-F", "\x1f", "-R", "\x1e", "-c", sql],
                                 read_only=read_only)
        if rc != 0:
            raise Refused("registry read failed: %s" % (err or out).strip()[:400])
        return parse_psql_rows(out)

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
    rows = transport.rows(HIGH_WATER_SQL)
    try:
        return int(rows[0][0])
    except (IndexError, ValueError):
        raise Refused("the registry high-water could not be read: %r" % (rows,))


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
        "high-water %%', %(v)s, v_hw;\n"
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
    # The acknowledged-overwrite re-check runs inside this transaction, before
    # the migration text, so a body that changed after the plan refuses here.
    ack = ack_guard(migration)
    return ("BEGIN;\n" + lock + guard + "\n" + ack + migration.text.rstrip("\n") + "\n\n"
            + insert + "COMMIT;\n")


# ---------------------------------------------------------------------------
# Planning and applying
# ---------------------------------------------------------------------------
def resolve_all(paths, allow_uncommitted, check_transactions=True):
    """Validate every file, before anything connects.

    A refusal that happens after connecting is a refusal that can happen after
    committing, so this stage runs first and touches nothing but the files.
    """
    migrations = [resolve_input(p, allow_uncommitted, check_transactions)
                  for p in paths]
    versions = [m.version for m in migrations]
    if len(set(versions)) != len(versions):
        raise Refused("the same version was named twice: %s" % versions)
    if versions != sorted(versions, key=lambda v: (int(re.match(r"[0-9]+", v).group(0)), v)):
        raise Refused("files must be named in ascending order: %s" % versions)
    return migrations


def plan(transport, migrations):
    """Decide, before anything is written, what each file would do."""
    hw = high_water(transport)
    existing = recorded(transport, [m.version for m in migrations])
    decisions = []
    for migration in migrations:
        reason = None
        if migration.version in existing:
            name, md5 = existing[migration.version]
            reason = ("already recorded as %r%s"
                      % (name or migration.name,
                         " with different text" if md5 and md5 != migration.md5 else ""))
        elif migration.digits <= hw:
            reason = "at or below the registry high-water %d" % hw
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


# ---------------------------------------------------------------------------
# Acknowledged overwrites
#
# A migration that does CREATE OR REPLACE on a function silently discards
# whatever body the target holds now. Production runs 85 function bodies that no
# migration in this repository contains, so for those the discard is invisible:
# the apply reports success and something that existed only on that database is
# gone.
#
# The check compares each function the file replaces against the newest
# definition of that function in the tree AMONG THE MIGRATIONS THE TARGET'S OWN
# LEDGER SAYS IT HAS APPLIED - not the newest in the tree. That distinction is
# the whole design. The newest-in-tree comparison reports the backlog as drift:
# production is 84 migrations behind master, 133 of its functions differ from
# the tree because the migrations that define them have not been applied there,
# and a preflight that calls that drift is a report nobody reads. Comparing
# against the applied history asks exactly one question: is this body from
# anywhere in our history?
#
# When it is not, the run refuses, names the body it would discard, and asks for
# a declaration in the migration file itself:
#
#   -- ACKNOWLEDGED-OVERWRITE: public.f(uuid) <md5 of the body it replaces> -- why
#
# The same file pinning that makes a run reproducible is what makes this check
# mean anything: every file is read, checked against origin/master and hashed
# before a transport exists, so the text the plan compared is the text the
# transaction runs, and a file that appears or changes mid-run is not in the
# batch at all.
#
# The hash binds the declaration to the body it discards, so it cannot outlive
# it; the line lives in the file of the migration it belongs to, so it cannot be
# reused by another migration or left behind in a script; and it lands in review
# as part of the diff. The same hash is re-checked inside the transaction that
# runs the migration, so a body that changes between the plan and the apply is a
# refusal rather than a discard.
# ---------------------------------------------------------------------------
ACK_MARK = "-- ACKNOWLEDGED-OVERWRITE:"

_TYPE_WORDS = frozenset("""
uuid text integer int int4 int8 bigint smallint numeric decimal jsonb json
boolean bool date timestamp timestamptz time timetz interval varchar character
char bytea real double record void trigger anyelement anyarray regclass
regprocedure regtype inet citext money serial bigserial
""".split())

# A qualified name may be bare or quoted. Bare-only patterns silently skipped
# every quoted definition: the body was never hashed, so a quoted function could
# be overwritten with nothing compared, and a quoted DROP protected nothing.
_IDENT = r'(?:"(?:[^"]|"")*"|[A-Za-z_]\w*)'
_DEF_HEAD = re.compile(
    r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(%s)\.(%s)\s*\(" % (_IDENT, _IDENT),
    re.I)
_DROP_HEAD = re.compile(
    r"DROP\s+FUNCTION\s+(?:IF\s+EXISTS\s+)?(%s)\.(%s)\s*\(" % (_IDENT, _IDENT),
    re.I)


def _unquote(name):
    """A name as the file wrote it, with identifier quoting removed.

    A quoted name keeps its case, because quoting is how Postgres preserves it.
    """
    if len(name) >= 2 and name[0] == '"' and name[-1] == '"':
        return name[1:-1].replace('""', '"')
    return name
_AS_TAG = re.compile(r"AS\s+\$([A-Za-z_]\w*)?\$", re.I)


def body_after(text, start):
    """The body text of a function whose header ends at `start`, or None.

    Read by hand rather than by one regex because the closing dollar tag has to
    be the opening one, and an empty tag (AS $$) cannot be matched by a
    backreference.
    """
    m = _AS_TAG.search(text, start)
    if not m:
        return None
    tag = "$%s$" % (m.group(1) or "")
    end = text.find(tag, m.end())
    if end < 0:
        return None
    return text[m.end():end]
_DECL = re.compile(
    r"^\s*--\s*ACKNOWLEDGED-OVERWRITE:\s*(.+?)\s+([0-9a-f]{32})\s+(\d+)\s*"
    r"(?:--\s*(.*))?$", re.I)


def _matching_paren(text, open_at):
    depth = 0
    for i in range(open_at, len(text)):
        if text[i] == "(":
            depth += 1
        elif text[i] == ")":
            depth -= 1
            if depth == 0:
                return i
    return -1


def _split_top(text):
    out, depth, cur = [], 0, []
    for ch in text:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            out.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    tail = "".join(cur)
    if tail.strip():
        out.append(tail)
    return out


def function_identity(schema, name, arglist):
    """'public.f(uuid,integer)' from a DDL argument list.

    Raises Refused when an argument cannot be read: an identity this tool cannot
    compute is a function it cannot protect, and a preflight that skips what it
    cannot parse protects nothing.
    """
    types = []
    for part in _split_top(arglist):
        part = re.split(r"\s+DEFAULT\s+", part, flags=re.I)[0].strip()
        if not part:
            continue
        toks = part.split()
        mode = toks[0].lower() if toks else ""
        if mode in ("in", "out", "inout", "variadic"):
            toks = toks[1:]
            # OUT and TABLE parameters are not part of a function's identity,
            # so to_regprocedure would not resolve them; INOUT is.
            if mode in ("out", "table"):
                continue
        if not toks:
            raise Refused("empty argument in %s.%s(%s)" % (schema, name, arglist))
        first = toks[0].lower().strip('"')
        if first in _TYPE_WORDS or first.endswith("[]"):
            types.append(" ".join(toks))
        elif len(toks) == 1:
            raise Refused("argument %r in %s.%s has no type" % (part, schema, name))
        else:
            types.append(" ".join(toks[1:]))
    return "%s.%s(%s)" % (schema, name, ",".join(t.strip() for t in types))


def _statement_end(text, start):
    """The index of the next statement terminator after `start`, at paren depth 0.

    Starts one past `start`, which is the closing paren of the argument list:
    counting that paren again left the depth at -1 and the terminator was never
    found, so every statement looked like it ended at the end of the file.
    """
    depth = 0
    for i in range(start + 1, len(text)):
        ch = text[i]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        elif ch == ";" and depth == 0:
            return i
    return len(text)


def function_definitions(text):
    """[(identity, md5, length, line, body)] for every function the text defines.

    DDL that sits inside EXECUTE inside a DO block is found too, because the
    text is literal in the file either way. `length` counts characters, which is
    what pg_proc's length(prosrc) counts, so the two numbers are comparable.
    """
    out = []
    for m in _DEF_HEAD.finditer(text):
        schema, name = _unquote(m.group(1)), _unquote(m.group(2))
        line = text.count("\n", 0, m.start()) + 1
        open_at = m.end() - 1
        close_at = _matching_paren(text, open_at)
        if close_at < 0:
            raise Refused("unbalanced argument list in %s.%s at line %d"
                          % (schema, name, line))
        ident = function_identity(schema, name, text[open_at + 1:close_at])
        # The body must be this statement's, not the next statement's: a function
        # with no AS literal of its own (RETURNS int LANGUAGE sql RETURN 1) would
        # otherwise capture whatever the following definition's AS introduces.
        stop = _statement_end(text, close_at)
        raw = body_after(text, close_at)
        if raw is None or text.find("$", close_at) > stop:
            raise Refused("cannot find the body of %s at line %d inside its own "
                          "statement. The preflight refuses a function it cannot "
                          "read" % (ident, line))
        out.append((ident, hashlib.md5(raw.encode("utf-8")).hexdigest(),
                    len(raw), line, raw))
    return out


_DROP_MEMBER = re.compile(r"(%s)\.(%s)\s*\(" % (_IDENT, _IDENT), re.I)


def replaced_functions(text):
    """Identities the text defines or drops, in file order."""
    seen, out = set(), []
    for ident, _md5, _length, _line, _body in function_definitions(text):
        if ident not in seen:
            seen.add(ident)
            out.append(ident)
    for m in _DROP_HEAD.finditer(text):
        # DROP FUNCTION a(x), b(y) drops two, and each name is its own: re-reading
        # the schema and name at every comma, because reusing the first one made
        # the second identity a signature of the first function.
        stop = _statement_end(text, text.index(")", m.end()) if ")" in text[m.end():] else m.end())
        window = text[m.start():stop]
        for n in _DROP_MEMBER.finditer(window):
            open_at = m.start() + n.end() - 1
            close_at = _matching_paren(text, open_at)
            if close_at < 0:
                raise Refused("unbalanced argument list in %s.%s at line %d"
                              % (n.group(1), n.group(2),
                                 text.count("\n", 0, m.start()) + 1))
            ident = function_identity(_unquote(n.group(1)), _unquote(n.group(2)),
                                      text[open_at + 1:close_at])
            if ident not in seen:
                seen.add(ident)
                out.append(ident)
    return out


def parse_declarations(text):
    """[(identity, hash, reason, line)] from the file's declaration lines.

    A line that carries the marker and does not parse is a refusal, not a
    comment: a declaration the tool cannot read is one it would otherwise
    ignore.
    """
    out = []
    for number, line in enumerate(text.splitlines(), 1):
        if ACK_MARK not in line:
            continue
        m = _DECL.match(line)
        if not m:
            raise Refused(
                "line %d carries %s but does not parse. The form is:\n"
                "  %s public.f(uuid) <32 hex characters> <length in characters> "
                "-- why this body is being replaced" % (number, ACK_MARK, ACK_MARK))
        reason = (m.group(4) or "").strip()
        if not reason:
            raise Refused("line %d declares an acknowledged overwrite with no "
                          "reason. Say why the body is being replaced." % number)
        out.append((m.group(1).strip(), m.group(2).lower(), int(m.group(3)),
                    reason, number))
    return out


_INDEX = {}


def tree_index():
    """{identity: [(digits, filename, line, md5, length, body)]} over the
    migrations directory, in numeric order. One pass per process.

    A file the scanner cannot read is skipped rather than guessed at. That
    direction is the safe one: a skipped definition makes the expected body look
    older, so a function is reported as differing when it might not be, and the
    run refuses rather than overwrites.
    """
    if _INDEX:
        return _INDEX
    for path in sorted(MIGRATIONS_DIR.glob("*.sql")):
        try:
            _version, name, digits = parse_filename(path)
            text = path.read_text(encoding="utf-8", errors="replace")
            defs = function_definitions(text)
        except (Refused, OSError):
            continue
        for ident, digest, length, line, body in defs:
            _INDEX.setdefault(ident, []).append(
                (digits, name, line, digest, length, body, _version))
    for ident in _INDEX:
        _INDEX[ident].sort()
    return _INDEX


def preflight_diff(replaced, expected, actual, declarations):
    """(problems, accepted) for one migration.

    replaced     identities the file defines or drops
    expected     {ident: (md5, length, file, line) or None}
    actual       {ident: (md5, length) or None}; None when absent on the target
    declarations [(ident, hash, reason, line)] parsed from the file
    """
    problems, accepted, seen = [], [], set()
    for ident, digest, reason, line in declarations:
        if ident in seen:
            problems.append(("duplicate", ident, digest,
                             "declared more than once (line %d)" % line))
            continue
        seen.add(ident)
        if ident not in replaced:
            problems.append(("not_replaced", ident, digest,
                             "line %d declares a function this migration does "
                             "not replace or drop" % line))
            continue
        if actual.get(ident) is None:
            problems.append(("absent", ident, digest,
                             "line %d declares a function that does not exist on "
                             "the target, so there is nothing to overwrite" % line))
            continue
        if actual[ident][0] != digest:
            problems.append(("hash", ident, digest,
                             "line %d declares %s but the target's body is %s"
                             % (line, digest, actual[ident][0])))
            continue
        exp = expected.get(ident)
        if exp is not None and exp[0] == digest:
            problems.append(("not_differing", ident, digest,
                             "line %d declares an overwrite, but the target's "
                             "body already matches %s, the newest definition in "
                             "its applied history - the declaration is stale"
                             % (line, exp[2])))
            continue
        accepted.append((ident, digest, reason, line))
    for ident in replaced:
        current = actual.get(ident)
        if current is None or ident in seen:
            continue
        exp = expected.get(ident)
        if exp is not None and exp[0] == current[0]:
            continue
        problems.append(("undeclared", ident, current[0], ""))
    return problems, accepted


def render_preflight_refusal(migration, problems, expected, actual):
    """The whole refusal, as the operator reads it: what was about to run, that
    nothing was written, and the exact lines to add to the file."""
    out = []
    out.append("refused: %s would overwrite function bodies that are not in this "
               "database's applied history." % migration.name)
    out.append("")
    out.append("Nothing has been written. This refusal happens before the "
               "transaction opens, so the database is exactly as it was.")
    out.append("")
    out.append("the migration that was about to run:")
    out.append("  %s  (version %s, %d bytes, md5 %s)"
               % (migration.name, migration.version,
                  len(migration.text.encode("utf-8")), migration.md5))
    out.append("")
    undeclared = [p for p in problems if p[0] == "undeclared"]
    if undeclared:
        out.append("bodies it would replace that this database's applied history "
                   "does not account for:")
        out.append("")
        for _kind, ident, digest, _note in undeclared:
            cur = actual[ident]
            exp = expected.get(ident)
            out.append("  %s" % ident)
            out.append("    target  %s  (%d characters)" % (cur[0], cur[1]))
            if exp is None:
                out.append("    history  no definition in the applied history")
            else:
                out.append("    history  %s  (%d characters) from %s:%d"
                           % (exp[0], exp[1], exp[2], exp[3]))
        out.append("")
        out.append("Add one line per function to %s, carrying the hash of the "
                   "body it replaces and a reason:" % migration.name)
        out.append("")
        for _kind, ident, digest, _note in undeclared:
            out.append("  %s %s %s -- <why this body is being replaced>"
                       % (ACK_MARK, ident, digest))
        out.append("")
        out.append("The hash is the body: if the target's body changes again the "
                   "line stops matching and the run refuses again.")
    other = [p for p in problems if p[0] != "undeclared"]
    if other:
        if undeclared:
            out.append("")
        out.append("declarations in %s that do not hold:" % migration.name)
        out.append("")
        for kind, ident, digest, note in other:
            out.append("  %s  [%s] %s" % (ident, kind, note))
    return "\n".join(out)


def verified_bodies(transport, wanted):
    """{identity: (md5, length, body) or None} plus how many were present.

    The verification is the point of this function. psql, the management API and a
    direct driver each normalize differently, and a transport that loses a multiline
    body or drops a projection field yields a value that compares like a body and is
    not one. The database is asked for md5(prosrc), length(prosrc) and prosrc in one
    row; the text is hashed here; a disagreement is a refusal, never a comparison.

    Keyed on the identity this tool computed, never on the text Postgres prints for
    regprocedure: that text is unqualified whenever the schema is on search_path, so
    a match on it made every function look absent.
    """
    if not wanted:
        return {}, 0
    literal = ", ".join(sql_literal(i) for i in wanted)
    rows = read(
        transport,
        "SELECT want.ident, coalesce(md5(p.prosrc), ''), "
        "coalesce(length(p.prosrc), 0), coalesce(p.prosrc, ''), "
        "CASE WHEN p.oid IS NULL THEN 'f' ELSE 't' END "
        "FROM (SELECT unnest(ARRAY[%s]) AS ident) want "
        "LEFT JOIN pg_proc p ON p.oid = to_regprocedure(want.ident)" % literal,
        read_only=True)
    bodies, present = {}, 0
    for row in rows:
        if len(row) < 5:
            raise Refused(
                "refused: the target's reply did not carry five columns for %d "
                "function(s), so a body cannot be verified against the hash the "
                "database computed. Nothing was written" % len(wanted))
        ident = row[0]
        if str(row[4]).strip().lower() not in ("t", "true", "1"):
            bodies[ident] = None
            continue
        text = row[3]
        if (hashlib.md5(text.encode("utf-8")).hexdigest() != row[1]
                or len(text) != int(row[2])):
            raise Refused(
                "refused: the transport delivered %d characters for %s and the "
                "database has %s. The bytes do not hash to what the database "
                "computed, so comparing them would be comparing a corruption. "
                "Nothing was written" % (len(text), ident, row[2]))
        bodies[ident] = (row[1], int(row[2]), text)
        present += 1
    for ident in wanted:
        bodies.setdefault(ident, None)
    return bodies, present


def file_bodies(text):
    """{identity: (md5, length)} of the bodies this file itself defines."""
    out = {}
    for ident, digest, length, _line, _body in function_definitions(text):
        out[ident] = (digest, length)
    return out


def preflight_diff(replaced, expected, own, actual, declarations):
    """(problems, accepted, inert) for one migration. No reconstruction anywhere.

    replaced      identities the file defines or drops
    expected      {ident: (md5, length, file, line) or None}: the newest definition
                  among the migrations this target has applied
    own           {ident: (md5, length)}: the body this file itself installs
    actual        {ident: (md5, length, body) or None}: the target's verified body
    declarations  [(ident, md5, length, reason, line)] parsed from the file

    A declaration is accepted when the target's body is the one it names. It is
    inert, and reported with the arm that made it inert, when the target already
    holds the file's own body or has no such function, because those are the
    ordinary states of a database this file has not been applied to. Anything else
    is a problem.
    """
    problems, accepted, inert = [], [], []
    seen = set()
    for ident, digest, length, reason, line in declarations:
        if ident in seen:
            problems.append(("duplicate", ident, digest,
                             "declared more than once (line %d)" % line))
            continue
        seen.add(ident)
        if ident not in replaced:
            problems.append(("not_replaced", ident, digest,
                             "line %d declares a function this migration does not "
                             "replace or drop" % line))
            continue
        current = actual.get(ident)
        if current is None:
            inert.append((ident, "the target has no such function", line))
            continue
        if current[0] != digest or current[1] != length:
            problems.append(("hash", ident, digest,
                             "line %d declares %s (%d characters) but the target's "
                             "body is %s (%d characters)"
                             % (line, digest, length, current[0], current[1])))
            continue
        exp = expected.get(ident)
        if exp is not None and exp[0] == digest:
            inert.append((ident, "the target's body is what its applied history "
                                 "already defines", line))
            continue
        accepted.append((ident, digest, reason, line))
    for ident in replaced:
        current = actual.get(ident)
        if current is None or ident in seen:
            continue
        exp = expected.get(ident)
        if exp is not None and exp[0] == current[0]:
            continue
        mine = own.get(ident)
        if mine is not None and mine[0] == current[0]:
            continue
        problems.append(("undeclared", ident, current[0], ""))
    return problems, accepted, inert


def render_preflight_refusal(migration, problems, expected, actual):
    """The whole refusal, as the operator reads it: what was about to run, that
    nothing was written, and the exact lines to add to the file."""
    out = []
    out.append("refused: %s would overwrite function bodies that are not in this "
               "database's applied history." % migration.name)
    out.append("")
    out.append("Nothing has been written. This refusal happens before the "
               "transaction opens, so the database is exactly as it was.")
    out.append("")
    out.append("the migration that was about to run:")
    out.append("  %s  (version %s, %d bytes, md5 %s)"
               % (migration.name, migration.version,
                  len(migration.text.encode("utf-8")), migration.md5))
    out.append("")
    undeclared = [p for p in problems if p[0] == "undeclared"]
    if undeclared:
        out.append("bodies it would replace that this database's applied history "
                   "does not account for:")
        out.append("")
        for _kind, ident, digest, _note in undeclared:
            cur = actual[ident]
            exp = expected.get(ident)
            out.append("  %s" % ident)
            out.append("    target  %s  (%d characters)" % (cur[0], cur[1]))
            if exp is None:
                out.append("    history  no definition in the applied history")
            else:
                out.append("    history  %s  (%d characters) from %s:%d"
                           % (exp[0], exp[1], exp[2], exp[3]))
        out.append("")
        out.append("Add one line per function to %s, carrying the hash and the "
                   "length of the body it replaces and a reason:" % migration.name)
        out.append("")
        for _kind, ident, digest, _note in undeclared:
            out.append("  %s %s %s %d -- <why this body is being replaced>"
                       % (ACK_MARK, ident, digest, actual[ident][1]))
        out.append("")
        out.append("The hash and the length are the body: if the target's body "
                   "changes again the line stops matching and the run refuses again.")
    other = [p for p in problems if p[0] != "undeclared"]
    if other:
        if undeclared:
            out.append("")
        out.append("declarations in %s that do not hold:" % migration.name)
        out.append("")
        for kind, ident, digest, note in other:
            out.append("  %s  [%s] %s" % (ident, kind, note))
    return "\n".join(out)


def applied_versions(transport):
    """(digits set, version set) from the ledger.

    Two sets because the ledger's oldest rows carry a name in the version column
    (001_initial_schema) while the newer ones are bare numbers, and because a
    suffixed migration is a different migration: 424a is applied only if 424a has
    a row, never because 424 has one.
    """
    digits, versions = set(), set()
    for row in read(transport, "SELECT version FROM %s" % LEDGER, read_only=True):
        version = (row[0] if row else "") or ""
        versions.add(version)
        m = re.match(r"^([0-9]+)", version)
        if m:
            digits.add(int(m.group(1)))
    if digits:
        # The baseline has no row of its own: production's ledger starts at
        # 001_initial_schema, so mapping the applied set from the ledger alone
        # leaves 000_baseline outside the history and every function defined only
        # there looks unaccounted for. It is applied whenever anything above it is.
        digits.add(0)
    return digits, versions


def is_applied(version, digits, applied_digits, applied_strings):
    m = re.match(r"^([0-9]+)([A-Za-z]*)$", version)
    if not m:
        return version in applied_strings
    number, letters = int(m.group(1)), m.group(2)
    if letters:
        return version in applied_strings
    return number in applied_digits


def preflight(transport, migrations):
    """Refuse before anything writes when a migration would replace a body that is
    neither what its applied history defines nor what the file itself installs.

    Read-only. Returns the number of migrations refused, and leaves on each
    Migration the bodies the plan verified, for the guard inside the batch.
    """
    if not migrations:
        return 0
    applied_digits, applied_strings = applied_versions(transport)
    refused = 0
    compared = 0
    for migration in migrations:
        replaced = replaced_functions(migration.text)
        declarations = parse_declarations(migration.text)
        mine = file_bodies(migration.text)
        migration.planned_bodies = {}
        if not replaced and not declarations:
            print("preflight: %s replaces no function; nothing to compare"
                  % migration.name)
            continue
        wanted = sorted(set(replaced) | {d[0] for d in declarations})
        actual, present = verified_bodies(transport, wanted)
        # Present and absent are both planned: a function the target does not have
        # yet can be created by another writer between this read and the batch, and
        # the file's CREATE OR REPLACE would then overwrite it with nothing
        # compared. Absence is a state the guard can hold the target to.
        for ident, body in actual.items():
            migration.planned_bodies[ident] = (
                None if body is None else (body[0], body[1]))
        expected = {}
        for ident in wanted:
            best = None
            for (d, name, line, digest, length, _body,
                 version) in tree_index().get(ident, []):
                if d >= migration.digits:
                    break
                if is_applied(version, applied_digits, applied_digits,
                              applied_strings):
                    best = (digest, length, name, line)
            expected[ident] = best
        problems, accepted, inert = preflight_diff(replaced, expected, mine,
                                                   actual, declarations)
        compared += len(replaced)
        # Counted and printed, because a check that reports nothing is
        # indistinguishable from a check that compared nothing.
        print("preflight: %s replaces %d function(s), %d of them present on the "
              "target, %d declared, %d accepted, %d inert, %d differing"
              % (migration.name, len(replaced), present, len(declarations),
                 len(accepted), len(inert), len(problems)))
        for ident, arm, line in inert:
            print("preflight: %s line %d is inert: %s" % (ident, line, arm))
        if problems:
            refused += 1
            print("")
            print(render_preflight_refusal(migration, problems, expected, actual),
                  file=sys.stderr)
    print("preflight: %d function(s) compared against this database's applied "
          "history, every one of them bytes verified against the hash the "
          "database computed" % compared)
    if refused:
        print("\nrefused: %d of %d file(s) would discard a body this database's "
              "applied history does not account for. Nothing was written."
              % (refused, len(migrations)), file=sys.stderr)
    return refused


def ack_guard(migration):
    """The in-transaction re-check of every body the plan verified.

    Not only the declared ones: a body that matched its history at plan time can
    be replaced before the batch runs, and that overwrite would be silent. A body
    can change between those two runs, and a check that can be raced is a check
    that will be raced. This runs inside the same transaction as the migration
    text, before it, so each body either still matches or nothing is written.
    A function that was absent at plan time must still be absent.
    """
    planned = getattr(migration, "planned_bodies", {}) or {}
    if not planned:
        return ""
    lines = ["DO $body_guard$", "DECLARE", "  v_md5 text;", "  v_len bigint;", "BEGIN"]
    for ident, spec in sorted(planned.items()):
        lines.append("  SELECT md5(prosrc), length(prosrc) INTO v_md5, v_len "
                     "FROM pg_proc WHERE oid = to_regprocedure(%s);"
                     % sql_literal(ident))
        if spec is None:
            lines.append(
                "  IF v_md5 IS NOT NULL THEN\n"
                "    RAISE EXCEPTION 'refused: %s was absent at the plan and "
                "exists now, so this file would overwrite a body nothing "
                "compared';\n"
                "  END IF;" % ident.replace("%", "%%"))
            continue
        digest, length = spec
        lines.append(
            "  IF v_md5 IS DISTINCT FROM %s OR v_len IS DISTINCT FROM %d THEN\n"
            "    RAISE EXCEPTION 'refused: the body of %s changed after the plan - "
            "planned %s, now %%/%%', coalesce(v_md5, 'missing'), v_len;\n"
            "  END IF;" % (sql_literal(digest), length,
                           ident.replace("%", "%%"), digest))
    lines.append("END")
    lines.append("$body_guard$;")
    lines.append("")
    return "\n".join(lines)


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


def check_dependencies(transport, migrations, declared, problems=None, probe=True):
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
              "check")
        return 0
    recorded_versions = recorded(transport, wanted_versions, read_only=True)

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
    present = probe_objects(transport, wanted) if wanted else {}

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
            if md5 != text_md5:
                return (V_DIFFERS, True)
            # A matching text is not evidence that the file is in effect: a
            # rollback that kept its registry row leaves the row, the recorded
            # text and the file all agreeing while the objects are gone. The
            # probe is name-level, so this is reported rather than failed.
            if objects and any(not present.get(key) for key in objects):
                return (V_MATCH_MISSING, False)
            return (V_MATCH, False)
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
                              V_PRESENT_UNRECORDED, V_MATCH_MISSING):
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
        if verdict in (V_TEXT_GONE, V_TEXT_GONE_MISSING, V_MATCH_MISSING) \
                and objects[migration.version]:
            keys = objects[migration.version]
            line += " (%d/%d probed objects found)" % (
                sum(1 for key in keys if present.get(key)), len(keys))
        if migration.version in truncated:
            line += " (probe stopped at %d objects)" % PROBE_MAX_PER_FILE
        print(line)
        if verdict in (V_UNCLEAR, V_PENDING_NO_PROBE):
            unchecked.append(migration.name)

    compared = (counts.get(V_MATCH, 0) + counts.get(V_DIFFERS, 0)
                + counts.get(V_MATCH_MISSING, 0))
    probed = sum(counts.get(v, 0) for v in
                 (V_TEXT_GONE, V_TEXT_GONE_MISSING, V_PRESENT_UNRECORDED, V_PENDING))
    print("")
    for verdict in (V_MATCH, V_MATCH_MISSING, V_DIFFERS, V_EXCUSED, V_TEXT_GONE,
                    V_TEXT_GONE_MISSING, V_UNCLEAR, V_PRESENT_UNRECORDED, V_PENDING,
                    V_PENDING_NO_PROBE):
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
    if counts.get(V_MATCH_MISSING):
        print("")
        print("RECORDED, TEXT MATCHES, OBJECTS MISSING (%d): the registry row and the "
              "file agree, and an object the file creates is not in the database. A "
              "rollback that kept its row looks exactly like this, and so does a later "
              "migration that dropped or replaced the object. Read the file before "
              "deciding which." % counts[V_MATCH_MISSING])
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
    if counts.get(V_MATCH_MISSING):
        print("no text disagreement found in what could be checked, and %d file(s) "
              "match their recorded text while objects they create are missing."
              % counts[V_MATCH_MISSING])
    else:
        print("no disagreement found in what could be checked%s."
              % ("" if not excused else
                 ", and %d named disagreement(s) excused above" % len(excused)))
    return 0


def describe(migration, hw, reason):
    print("  %s" % migration.name)
    print("    version %s, number %d, md5 %s"
          % (migration.version, migration.digits, migration.md5))
    print("    %s" % ("REFUSED: " + reason if reason else
                     "would apply (high-water is %d)" % hw))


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

    # The transport's own parse, against the exact shape psql emits. A trailing
    # newline kept on the last field made every successful apply report a
    # disagreement it had invented.
    md5 = "4f514ba48075679d477714a0910f62e5"
    one = parse_psql_rows("942\x1f942_name\x1f%s\n" % md5)
    case("the last field of the last row carries no trailing newline",
         one == [["942", "942_name", md5]])
    two = parse_psql_rows("a\x1fb\n\x1ec\x1fd\n")
    case("a record separator between rows keeps both rows clean",
         two == [["a", "b\n"], ["c", "d"]])
    multi = parse_psql_rows("1\x1fBEGIN;\nSELECT 1;\n\x1e2\x1fx\n")
    case("a value containing newlines stays one field",
         multi == [["1", "BEGIN;\nSELECT 1;\n"], ["2", "x"]])
    case("no rows is no rows", parse_psql_rows("") == [])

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
    case("the row is written before COMMIT",
         batch.index("INSERT INTO " + LEDGER) < batch.rindex("COMMIT;"))
    case("the batch records the version and the whole stem",
         "'878'" in batch and "'878_probe'" in batch)
    case("the batch records the file text", "ARRAY[$migration_body_878$SELECT 1;$migration_body_878$]" in batch)
    case("the guard refuses at or below high-water", "high-water" in batch)
    case("the guard refuses an already recorded version", "already recorded" in batch)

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
    # Was [key], {} - a match with nothing probed present. That is now the
    # reported state below, so the clean match has to name its objects present.
    case("recorded text that matches is a match",
         verdict_for("794", "abc", {"794": ("794_x", "abc")}, [key], {key: True})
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
    case("a matching text with a missing object is reported, not passed",
         verdict_for("794", "abc", {"794": ("794_x", "abc")}, [key], {key: False})
         == (V_MATCH_MISSING, False))
    case("a matching text with every object present still matches",
         verdict_for("794", "abc", {"794": ("794_x", "abc")}, [key], {key: True})
         == (V_MATCH, False))
    case("a matching text with a missing object fails only under strict",
         not fails(V_MATCH_MISSING) and fails(V_MATCH_MISSING, strict=True))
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

    # -- Acknowledged overwrites ------------------------------------------------
    # No reconstruction: the target's verified bytes are compared against the body
    # its applied history defines and against the body the file itself installs.
    SAME, OTHER = "1" * 32, "2" * 32
    THIRD = hashlib.md5(b"y" * 9).hexdigest()
    fn = "public._ops_scope_region(uuid)"
    hist = {fn: (SAME, 10, "800_a.sql", 4)}
    own = {fn: (OTHER, 12)}

    class _M:
        version, name, digits = "1002", "1002_ack.sql", 1002
        md5 = "3" * 32
        text = ""
        recorded_text = ""

    case("a body that matches its applied history passes with no declaration",
         preflight_diff([fn], hist, own, {fn: (SAME, 10, "x" * 10)}, [])
         == ([], [], []))
    third = {fn: (THIRD, 9, "y" * 9)}
    probs, acc, inert = preflight_diff([fn], hist, own, third, [])
    case("a body that is neither the history's nor the file's refuses",
         [p[0] for p in probs] == ["undeclared"] and not acc)
    ref = render_preflight_refusal(_M(), probs, hist, third)
    case("the refusal says nothing was written, names both bodies, and prints the "
         "line with hash and length",
         "Nothing has been written" in ref and fn in ref and SAME in ref
         and THIRD in ref and ("%s %s %s 9" % (ACK_MARK, fn, THIRD)) in ref)
    probs, acc, inert = preflight_diff([fn], hist, own, third,
                                       [(fn, THIRD, 9, "replaced on purpose", 3)])
    case("a declared body that is the target's is accepted",
         not probs and [a[0] for a in acc] == [fn])
    probs, _acc, _inert = preflight_diff([fn], hist, own, third,
                                         [(fn, SAME, 10, "stale", 3)])
    case("a declaration whose hash and length are not the target's refuses",
         [p[0] for p in probs] == ["hash"])
    probs, acc, inert = preflight_diff([fn], hist, own, {fn: (OTHER, 12, "z" * 12)}, [])
    case("a target that already holds the file's own body is not a difference",
         not probs and not acc and not inert)
    probs, acc, inert = preflight_diff([fn], hist, own, {fn: None},
                                       [(fn, SAME, 10, "why", 3)])
    case("a declaration on a target with no such function is inert and says so",
         not probs and inert and "no such function" in inert[0][1])
    probs, acc, inert = preflight_diff([fn], hist, own, {fn: (SAME, 10, "x" * 10)},
                                       [(fn, SAME, 10, "why", 3)])
    case("a declaration the applied history already satisfies is inert and says so",
         not probs and inert and "applied history" in inert[0][1])
    probs, _acc, _inert = preflight_diff([fn], hist, own, {fn: (SAME, 10, "x" * 10)},
                                         [("public.other()", THIRD, 9, "r", 3)])
    case("a declaration for a function the file does not replace refuses",
         [p[0] for p in probs] == ["not_replaced"])
    probs, _acc, _inert = preflight_diff([fn], hist, own, third,
                                         [(fn, THIRD, 9, "r", 3), (fn, THIRD, 9, "r", 4)])
    case("the same function declared twice refuses", "duplicate" in
         [p[0] for p in probs])

    # The transport's bytes are verified against the hash the database computed.
    class _T:
        target = "stub"
        def __init__(self, row):
            self.row = row
        def read_only_rows(self, sql):
            return [self.row]
    good = [fn, THIRD, "9", "y" * 9, "t"]
    bodies, present = verified_bodies(_T(good), [fn])
    case("a body whose bytes hash to what the database computed is accepted",
         bodies[fn] == (THIRD, 9, "y" * 9) and present == 1)
    case("a body that does not hash to what the database computed refuses",
         refused(lambda: verified_bodies(_T([fn, THIRD, "9", "y" * 8, "t"]), [fn])))
    case("a reply missing the body column refuses",
         refused(lambda: verified_bodies(_T([fn, THIRD, "9", "t"]), [fn])))
    case("an absent function is None, not an empty body",
         verified_bodies(_T([fn, "", "0", "", "f"]), [fn])[0][fn] is None)

    # The guard inside the batch re-checks every body the plan saw, not only the
    # declared ones: a body that changes between the plan and the apply refuses.
    _M.text = "CREATE OR REPLACE FUNCTION public.f(uuid) RETURNS int LANGUAGE sql " \
              "AS $$ select 1 $$;\n"
    _M.planned_bodies = {fn: (THIRD, 9)}
    batch = build_batch(_M())
    case("the batch re-checks every planned body by hash and length",
         "$body_guard$" in batch and THIRD in batch and "v_len" in batch
         and "to_regprocedure('public._ops_scope_region(uuid)')" in batch)
    case("the re-check sits before the migration text",
         batch.index("$body_guard$") < batch.index("CREATE OR REPLACE"))
    _M.planned_bodies = {"public._preflight_absent(uuid)": None}
    batch = build_batch(_M())
    case("a function absent at the plan must still be absent inside the batch",
         "$body_guard$" in batch and "was absent at the plan" in batch
         and "changed after the plan" not in batch)
    _M.planned_bodies = {}
    case("a file with nothing planned carries no re-check",
         "$body_guard$" not in build_batch(_M()))

    case("a declaration that does not parse is refused",
         refused(lambda: parse_declarations(
             "%s public.f uuid 9 replaced\n" % ACK_MARK)))
    case("a declaration with no length is refused",
         refused(lambda: parse_declarations(
             "%s public.f(uuid) %s why\n" % (ACK_MARK, SAME))))
    case("a declaration with no reason is refused",
         refused(lambda: parse_declarations(
             "%s public.f(uuid) %s 9\n" % (ACK_MARK, SAME))))
    case("a declaration reads identity, hash, length and reason",
         parse_declarations("%s public.f(uuid) %s 9 -- why\n"
                            % (ACK_MARK, SAME)) == [(fn.replace("_ops_scope_region", "f"),
                                                     SAME, 9, "why", 1)])
    case("arguments read as an identity: names dropped, defaults dropped, OUT "
         "dropped",
         function_identity("public", "f", "p_id uuid, n integer DEFAULT 0, "
                           "OUT ok boolean") == "public.f(uuid,integer)")
    case("a definition the scanner cannot read is a refusal, not a skip",
         refused(lambda: function_definitions(
             "CREATE OR REPLACE FUNCTION public.f(uuid) RETURNS int LANGUAGE "
             "sql RETURN 1;\n")))
    case("an empty dollar tag is read",
         [d[0] for d in function_definitions(
             "CREATE OR REPLACE FUNCTION public.f(uuid) RETURNS int LANGUAGE "
             "sql AS $$ select 1 $$;\n")] == ["public.f(uuid)"])
    case("a definition inside EXECUTE inside DO is read",
         [d[0] for d in function_definitions(
             "DO $do$ BEGIN EXECUTE $ddl$CREATE OR REPLACE FUNCTION "
             "public.g(text) RETURNS void LANGUAGE sql AS $b$ select $b$;"
             "$ddl$; END $do$;\n")] == ["public.g(text)"])
    case("a DROP of two signatures protects both",
         replaced_functions(
             "DROP FUNCTION public.a(uuid), public.b(uuid, integer);\n")
         == ["public.a(uuid)", "public.b(uuid,integer)"])
    case("a quoted definition is indexed like a bare one",
         [d[0] for d in function_definitions(
             'CREATE OR REPLACE FUNCTION "public"."Bar"(x integer)\n'
             'RETURNS integer LANGUAGE sql AS $$\nSELECT 1\n$$;\n')]
         == ["public.Bar(integer)"])
    case("a quoted DROP protects the quoted name, and both members of a pair",
         replaced_functions(
             'DROP FUNCTION "public"."a"(uuid), "public"."b"(uuid, integer);\n')
         == ["public.a(uuid)", "public.b(uuid,integer)"])
    case("a quoted name with a doubled quote inside is unquoted",
         replaced_functions('DROP FUNCTION public."we""ird"(uuid);\n')
         == ['public.we"ird(uuid)'])
    case("a function with no body of its own refuses instead of taking the next "
         "statement's",
         refused(lambda: function_definitions(
             "CREATE OR REPLACE FUNCTION public.a(uuid) RETURNS int LANGUAGE sql "
             "RETURN 1;\nCREATE OR REPLACE FUNCTION public.b(uuid) RETURNS int "
             "LANGUAGE sql AS $$ select 1 $$;\n")))
    # A suffixed migration is a different migration.
    case("424a is not applied because 424 is",
         not is_applied("424a", {424}, {424}, {"424"}))
    case("424a is applied when its own row is there",
         is_applied("424a", {424}, {424}, {"424", "424a"}))
    case("a bare number is applied when its digits are",
         is_applied("881", {881}, {881}, set()))

    failures = sum(1 for _, ok in cases if not ok)
    for label, ok in cases:
        print("self-test %s: %s" % ("ok" if ok else "FAIL", label))
    if failures:
        print("self-test: %d of %d cases wrong" % (failures, len(cases)))
        return 1
    print("self-test: %d cases ok" % len(cases))
    return 0


# ---------------------------------------------------------------------------
def main(argv):
    parser = argparse.ArgumentParser(
        description="Apply migrations to a database, and record them, atomically.")
    parser.add_argument("files", nargs="*", help="migration files under supabase/migrations")
    parser.add_argument("--target", help="postgresql://user@host:5432/db or project:<ref>")
    parser.add_argument("--apply", action="store_true",
                        help="write; without it the run only plans")
    parser.add_argument("--confirm", help="the versions being applied, restated: 878,879")
    parser.add_argument("--print-sql", action="store_true", help="print the exact batch")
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
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args(argv)

    if args.self_test:
        return self_test()

    if not args.files:
        parser.error("name at least one migration file")
    if not args.target:
        print("refused: --target is required. There is no default target and no "
              "fallback to DATABASE_URL or SUPABASE_DB_URL: the database a "
              "migration lands on has to be named on purpose.", file=sys.stderr)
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

    try:
        # Every file is checked before a transport is constructed, so a refusal
        # cannot land on the far side of a connection - let alone of a commit.
        migrations = resolve_all(args.files, args.allow_uncommitted,
                                 check_transactions=not args.verify)
        versions = [m.version for m in migrations]
        transport = transport_for(args.target)
        database, server, _user = prove_target(transport)
        refuse_shape_dump_onto_source(transport, migrations, database, server)

        if args.verify:
            return verify(transport, migrations, probe=not args.no_probe,
                          strict=args.strict)

        hw, decisions = plan(transport, migrations)
        print("%s -> %s" % (attribution(), transport.target))
        print("registry high-water: %d" % hw)
        refused = [m for m, reason in decisions if reason]
        for migration, reason in decisions:
            describe(migration, hw, reason)

        # A migration that replaces a function discards whatever body the target
        # holds. Refuse when that body is not in the target's applied history,
        # before anything connects to write.
        blocked = preflight(transport, [m for m, reason in decisions if not reason])
        if blocked:
            return 1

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
        unmet = check_dependencies(transport, migrations, declared, problems,
                                   probe=not args.no_probe)
        if unmet:
            print("\nrefused: %d declared dependenc%s not satisfied on this "
                  "target. Nothing was written."
                  % (unmet, "y is" if unmet == 1 else "ies are"), file=sys.stderr)
            return 1

        if args.print_sql:
            for migration in migrations:
                print("\n-- %s\n%s" % (migration.name, build_batch(migration)))

        if refused:
            print("\nrefused: %d of %d file(s) would not be applied. Nothing was "
                  "written." % (len(refused), len(decisions)), file=sys.stderr)
            return 1

        if not args.apply:
            print("\nplan only: nothing was written. Add --apply --confirm %s to "
                  "apply." % ",".join(versions))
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
            print("%s: %s" % ("ok" if rc == 0 else "FAILED", message))
            worst = max(worst, rc)
            if rc != 0:
                print("stopped at the first failure; later files were not "
                      "attempted.", file=sys.stderr)
                break
        if worst == 0:
            print("all requested migrations applied and recorded.")
        return worst

    except Refused as exc:
        print("refused: %s" % exc, file=sys.stderr)
        return 1 if args.apply else 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
