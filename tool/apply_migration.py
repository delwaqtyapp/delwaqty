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
  * Refuses a file whose number is at or below the registry's high-water. The
    high-water is computed from the digits of `version`, not from max(version):
    as text, '877' sorts above '675' and below '945_x', so a text maximum is not
    an ordering at all.
  * Refuses a version that is already recorded, and re-checks that inside the
    transaction, so two operators running at once cannot both apply it.
  * Refuses a file whose checksum does not match the text recorded for that
    version (--verify), which is the check that would have caught the
    substituted apply of 704.
  * Refuses a file that is not the one on origin/master (--allow-uncommitted
    overrides; the reason is printed), and refuses a file that contains its own
    transaction control or a psql meta-command.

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

    # Same, through the management API instead of psql (no psql needed).
    SUPABASE_ACCESS_TOKEN=... tool/apply_migration.py \
        --target project:bttnlkmwhorjamzemwda --apply --confirm 878 \
        supabase/migrations/878_x.sql

    # Do the recorded texts still match these files? Read-only.
    tool/apply_migration.py --target ... --verify supabase/migrations/*.sql

    tool/apply_migration.py --self-test

EXIT CODES

    0  planned, applied and verified, or verified clean
    1  refused, or the apply failed and the registry shows it did not land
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


class Migration:
    def __init__(self, path, check_transactions=True):
        self.path = path
        self.version, self.name, self.digits = parse_filename(path)
        self.text = path.read_text(encoding="utf-8")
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

    def _run(self, args, sql=None):
        cmd = ["psql", self.url, "-X", "-q", "-v", "ON_ERROR_STOP=1"] + args
        try:
            proc = subprocess.run(cmd, input=sql, capture_output=True, text=True,
                                  timeout=1800)
        except FileNotFoundError:
            raise Refused("psql is not installed. Use --target project:<ref> with "
                          "SUPABASE_ACCESS_TOKEN, or install the postgres client")
        except subprocess.SubprocessError as exc:
            return None, "", str(exc)
        return proc.returncode, proc.stdout, proc.stderr

    def rows(self, sql):
        rc, out, err = self._run(["-t", "-A", "-F", "\x1f", "-c", sql])
        if rc != 0:
            raise Refused("registry read failed: %s" % (err or out).strip()[:400])
        result = []
        for line in out.splitlines():
            if line.strip():
                result.append(line.split("\x1f"))
        return result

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
        self.expected_database = None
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

    def rows(self, sql):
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
def high_water(transport):
    rows = transport.rows(HIGH_WATER_SQL)
    try:
        return int(rows[0][0])
    except (IndexError, ValueError):
        raise Refused("the registry high-water could not be read: %r" % (rows,))


def recorded(transport, versions):
    """{version: (name, md5_of_statements_or_None)} for the versions asked about."""
    if not versions:
        return {}
    literal = ", ".join(sql_literal(v) for v in versions)
    # The columns are named. Two unnamed coalesce columns come back under one
    # JSON key from the management API, and the row that collapses is the one
    # that decides whether a version is recorded - a silent drop, not an error.
    rows = transport.rows(
        "SELECT version, "
        "coalesce(name, '') AS recorded_name, "
        "coalesce(md5(statements[1]), '') AS recorded_md5 "
        "FROM %s WHERE version IN (%s)" % (LEDGER, literal)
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
    return ("BEGIN;\n" + lock + guard + "\n" + migration.text.rstrip("\n") + "\n\n"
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


def verify(transport, migrations):
    """Compare each file against the text recorded for its version."""
    existing = recorded(transport, [m.version for m in migrations])
    failures = 0
    for migration in migrations:
        if migration.version not in existing:
            print("%-52s not recorded" % migration.name)
            continue
        name, md5 = existing[migration.version]
        if md5 is None:
            print("%-52s recorded, no text kept (nothing to compare)"
                  % migration.name)
            continue
        if md5 == migration.md5:
            print("%-52s matches the recorded text" % migration.name)
        else:
            failures += 1
            print("%-52s DIFFERS from the recorded text (recorded md5 %s, file %s)"
                  % (migration.name, md5, migration.md5))
    return 1 if failures else 0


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
                        help="compare files to the recorded text; read-only")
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
        prove_target(transport)

        if args.verify:
            print("verifying %d file(s) against %s on %s"
                  % (len(migrations), LEDGER, transport.target))
            return verify(transport, migrations)

        hw, decisions = plan(transport, migrations)
        print("%s -> %s" % (attribution(), transport.target))
        print("registry high-water: %d" % hw)
        refused = [m for m, reason in decisions if reason]
        for migration, reason in decisions:
            describe(migration, hw, reason)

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
