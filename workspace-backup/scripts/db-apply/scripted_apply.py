#!/usr/bin/env python3
"""Scripted DB apply for Delwaqty prod (Supabase ref bttnlkmwhorjamzemwda).

Applies merged migrations to prod via psql (direct Postgres connection),
replacing the ~29-minute manual dashboard path with a minutes-long scripted
run. Follows the 676 pattern exactly: each migration runs as ONE transaction
(BEGIN + file contents + ledger INSERT + COMMIT), fetched VERBATIM from
live master, with blob-sha verification and live verification after each
apply. Stops on the first failure; nothing is half-applied.

TARGET
  host     db.bttnlkmwhorjamzemwda.supabase.co
  port     5432
  user     postgres
  database postgres

PASSWORD — NEVER stored, NEVER written to any file/log/output:
  * Set the PGPASSWORD environment variable, OR
  * run interactively and type it at the prompt (no echo, getpass).
  The password is passed to psql ONLY via the PGPASSWORD env var of the
  psql subprocess. It is never a command-line argument and never logged.
  The STORED (vault) DB password CANNOT be used by this script: website
  logins are not retrievable as surrogates from this sandbox (authd 403),
  and Postgres SCRAM auth cannot be proxied by a surrogate string anyway.
  The owner (or whoever holds the DB password) must supply it at runtime.

SAFETY (all enforced, none optional):
  * Banned numbers (694-697, 699, 701-703) are REFUSED outright.
  * A migration already in the ledger is SKIPPED (ALREADY-APPLIED), never
    re-applied.
  * The file is fetched from live master ONLY (raw.githubusercontent.com);
    no local file is ever substituted. Its git blob sha is compared against
    the GitHub API sha for that file; a mismatch aborts.
  * The file must contain no top-level BEGIN/COMMIT/ROLLBACK (the script
    wraps the batch in the transaction itself).
  * Every apply runs with psql ON_ERROR_STOP=1 inside one transaction, so
    any error rolls the whole migration back.
  * After each apply: ledger row present + key objects verified (for
    migrations with a built-in object map; otherwise ledger-only + a note).

USAGE
  python3 scripted_apply.py --test-connection
      Connection test only. This IS the password verification:
      "PASSWORD OK" (connected) or "PASSWORD WRONG" (auth error).
      Exit 0 = OK, 1 = wrong, 2 = network/other error.

  python3 scripted_apply.py --dry-run 749 691
      Fetch + resolve + sha-verify + parse only. No DB connection, no
      password needed, nothing applied. Prints what WOULD be applied.

  python3 scripted_apply.py 749 691 692
      Apply migrations 749, 691, 692 in the given order. Numbers are
      resolved to filenames via the GitHub API; full filenames
      (e.g. 749_settlement_fix.sql) are also accepted.
      Prompts once for confirmation unless --yes is given.

  python3 scripted_apply.py --yes 749
      Same, without the confirmation prompt (for non-interactive runs).

EXIT CODES
  0  success (all applied + verified, or connection OK)
  1  password wrong / apply or verification failure (first failure stops)
  2  usage error / network error / GitHub fetch error / refused migration
"""

import getpass
import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
from datetime import datetime, timezone

HOST = "db.bttnlkmwhorjamzemwda.supabase.co"
PORT = 5432
USER = "postgres"
DB = "postgres"
REPO = "delwaqtyapp/delwaqty"
RAW_BASE = f"https://raw.githubusercontent.com/{REPO}/master/supabase/migrations"
API_DIR = f"https://api.github.com/repos/{REPO}/contents/supabase/migrations"
LEDGER = "supabase_migrations.schema_migrations"

# Never merge / never apply (owner-approved money sequence only; these
# numbers were never assigned). LESSON-008: "Free != allowed".
BANNED = {694, 695, 696, 697, 699, 701, 702, 703}

PSQL_TIMEOUT_S = 600          # per psql invocation
HTTP_TIMEOUT_S = 30           # per GitHub fetch

# ---------------------------------------------------------------------------
# Verification map: migration number -> list of (label, sql, kind, expected)
# kind "eq": psql output (stripped) must equal expected string.
# kind "ge": psql output parsed as int must be >= expected int.
# Only migrations whose objects were verified against a trusted source
# (apply pack / package files) are mapped. Anything else gets ledger-only
# verification + an explicit note.
# ---------------------------------------------------------------------------
def _tbl(name):
    return ("table " + name,
            f"SELECT to_regclass('public.{name}') IS NOT NULL", "eq", "t")

def _rpc(name):
    return ("rpc " + name,
            "SELECT count(*) FROM pg_proc p JOIN pg_namespace n "
            "ON n.oid = p.pronamespace WHERE n.nspname = 'public' "
            f"AND p.proname = '{name}'", "ge", 1)

VERIFY_MAP = {
    704: [
        _tbl("product_selling_units"),
        ("products unit columns",
         "SELECT count(*) FROM information_schema.columns "
         "WHERE table_schema='public' AND table_name='products' "
         "AND column_name IN ('base_unit_kind','min_money_amount','stock_grams')",
         "eq", "3"),
        ("rpc get_my_product_units",
         "SELECT to_regprocedure('public.get_my_product_units(uuid)') IS NOT NULL",
         "eq", "t"),
        ("cashier pin drift rows",
         "SELECT count(*) FROM public.cashier_policy_pin_drift()", "eq", "0"),
    ],
    726: [
        ("merchants demo columns",
         "SELECT count(*) FROM information_schema.columns "
         "WHERE table_schema='public' AND table_name='merchants' "
         "AND column_name IN ('is_demo','is_demo_hidden')", "eq", "2"),
        ("rpc admin_set_merchant_demo",
         "SELECT to_regprocedure('public.admin_set_merchant_demo(uuid,boolean)') IS NOT NULL",
         "eq", "t"),
        ("rpc admin_hide_demo_merchant",
         "SELECT to_regprocedure('public.admin_hide_demo_merchant(uuid)') IS NOT NULL",
         "eq", "t"),
        ("rpc admin_restore_demo_merchant",
         "SELECT to_regprocedure('public.admin_restore_demo_merchant(uuid)') IS NOT NULL",
         "eq", "t"),
        ("rpc admin_purge_demo_merchant",
         "SELECT to_regprocedure('public.admin_purge_demo_merchant(uuid,text)') IS NOT NULL",
         "eq", "t"),
        ("merchants_public hides hidden demos",
         "SELECT pg_get_viewdef('public.merchants_public'::regclass, true) "
         "LIKE '%is_demo_hidden%'", "eq", "t"),
    ],
    744: [
        _tbl("admin_appointment_grants"),
        ("rpc grant_appointment_right",
         "SELECT to_regprocedure('public.grant_appointment_right(uuid,text,uuid)') IS NOT NULL",
         "eq", "t"),
        ("rpc revoke_appointment_right",
         "SELECT to_regprocedure('public.revoke_appointment_right(uuid,text,uuid)') IS NOT NULL",
         "eq", "t"),
        ("marker 744 R3/R4 in _admin_exec_create",
         "SELECT position('/* 744 R3/R4 */' IN pg_get_functiondef("
         "to_regprocedure('public._admin_exec_create(uuid,uuid,uuid,uuid,text)'))) > 0",
         "eq", "t"),
        ("marker 744 R1 in grant_admin_permission",
         "SELECT position('/* 744 R1 */' IN pg_get_functiondef("
         "to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'))) > 0",
         "eq", "t"),
        ("marker 744 G4 in grant_admin_permission",
         "SELECT position('/* 744 G4 */' IN pg_get_functiondef("
         "to_regprocedure('public.grant_admin_permission(uuid,text,uuid)'))) > 0",
         "eq", "t"),
    ],
    749: [
        _tbl("delivery_batches"),
        _tbl("commission_rates"),
        _tbl("grace_periods"),
        _tbl("settlement_requests"),
        _tbl("merchant_remittance_tokens"),
        _tbl("merchant_trip_tokens"),
        _tbl("driver_tips_ledger"),
        _tbl("driver_insurance_accounts"),
        _tbl("merchant_insurance_accounts"),
        _rpc("merchant_stop_remittance"),
        _rpc("captain_confirm_remittance_qr"),
        _rpc("driver_record_tip"),
        _rpc("request_insurance_settlement"),
        _rpc("owner_decide_settlement_request"),
        _rpc("owner_set_commission_rate"),
        _rpc("owner_set_grace_hours"),
        _rpc("admin_settle_customer_refusal"),
        _rpc("merchant_accept_underinsured_captain"),
        _rpc("merchant_create_remittance_token"),
        _rpc("captain_confirm_delivery_code"),
        _rpc("captain_confirm_trip_start"),
        _rpc("driver_accept_batch"),
        ("orders delivery_code columns",
         "SELECT count(*) FROM information_schema.columns "
         "WHERE table_schema='public' AND table_name='orders' "
         "AND column_name IN ('delivery_code','delivery_code_used_at')",
         "eq", "2"),
    ],
}

LOG_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        "scripted_apply.log")


def log(msg):
    """Timestamped log line to stdout AND to the log file. The password is
    never passed through here."""
    line = f"[{datetime.now(timezone.utc).strftime('%H:%M:%S')}Z] {msg}"
    print(line, flush=True)
    try:
        with open(LOG_FILE, "a", encoding="utf-8") as fh:
            fh.write(line + "\n")
    except OSError:
        pass


def git_blob_sha(content: bytes) -> str:
    header = f"blob {len(content)}\0".encode("ascii")
    return hashlib.sha1(header + content).hexdigest()


def http_get(url):
    req = urllib.request.Request(
        url, headers={"User-Agent": "delwaqty-scripted-apply/1.0",
                      "Accept": "application/vnd.github+json"})
    try:
        with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT_S) as resp:
            return resp.status, resp.read()
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read()
    except Exception as exc:  # noqa: BLE001 - network errors are reported, not raised
        raise RuntimeError(f"HTTP fetch failed for {url}: {exc}") from exc


def fetch_master_listing():
    """GitHub API directory listing of supabase/migrations on master.
    Returns {filename: blob_sha}. Raises RuntimeError on failure."""
    status, body = http_get(API_DIR)
    if status != 200:
        raise RuntimeError(
            f"GitHub API listing failed (HTTP {status}): {body[:200]!r}. "
            "Unauthenticated API limit is 60 req/hour; wait or retry.")
    try:
        entries = json.loads(body.decode("utf-8"))
    except json.JSONDecodeError as exc:
        raise RuntimeError(f"GitHub API listing is not JSON: {exc}") from exc
    out = {}
    for entry in entries:
        if entry.get("type") == "file" and entry.get("name", "").endswith(".sql"):
            out[entry["name"]] = entry.get("sha", "")
    return out


def resolve_migration(arg, listing):
    """Resolve a CLI arg (number or filename) to (number, filename, stem).
    listing: {filename: blob_sha} from the master API listing."""
    if re.fullmatch(r"\d+", arg):
        num = int(arg)
        matches = [n for n in listing if n.startswith(f"{num}_") and n.endswith(".sql")]
        if not matches:
            raise RuntimeError(f"Migration {num}: no file on live master "
                               f"matching '{num}_*.sql'. Is it merged?")
        if len(matches) > 1:
            raise RuntimeError(f"Migration {num}: ambiguous on master: {matches}")
        filename = matches[0]
    else:
        filename = arg if arg.endswith(".sql") else arg + ".sql"
        m = re.match(r"(\d+)_", filename)
        if not m:
            raise RuntimeError(f"Cannot parse a migration number from {filename!r}. "
                               "Pass a number (e.g. 749) or a file like 749_settlement_fix.sql.")
        num = int(m.group(1))
        if filename not in listing:
            raise RuntimeError(f"File {filename} is NOT on live master. "
                               "Only merged files can be applied.")
    if num in BANNED:
        raise RuntimeError(f"Migration {num} is BANNED (never assigned, "
                           "never merge/apply). Refusing. See LESSON-008.")
    stem = filename[:-4]
    return num, filename, stem


def ledger_name(stem):
    """'749_settlement_fix' -> 'settlement_fix' (the 212 convention)."""
    return re.sub(r"^\d+_", "", stem, count=1)


def strip_dollar_quoted(content):
    """Remove dollar-quoted string bodies ($$...$$, $tag$...$tag$) so that
    PL/pgSQL block BEGINs inside DO blocks / function bodies are not
    mistaken for top-level transaction control."""
    return re.sub(r"(\$[A-Za-z_][A-Za-z0-9_]*\$).*?\1", "",
                  content, flags=re.DOTALL)


# A standalone transaction statement: BEGIN / COMMIT / ROLLBACK /
# START TRANSACTION, with a trailing semicolon. A PL/pgSQL block BEGIN
# never carries a semicolon, so the semicolon is the discriminator.
_TXN_RE = re.compile(
    r"^\s*(BEGIN(\s+WORK|\s+TRANSACTION)?"
    r"|COMMIT(\s+WORK|\s+TRANSACTION)?"
    r"|ROLLBACK(\s+WORK|\s+TRANSACTION)?"
    r"|START\s+TRANSACTION)\s*;",
    re.IGNORECASE)


def check_no_txn_control(content, filename):
    """The files must contain no top-level transaction control (the script
    wraps the batch). PL/pgSQL BEGINs inside DO/function bodies are fine
    and are stripped before the check."""
    stripped = strip_dollar_quoted(content)
    for i, line in enumerate(stripped.splitlines(), start=1):
        if _TXN_RE.match(line):
            raise RuntimeError(
                f"{filename}:{i}: top-level transaction control found "
                f"({line.strip()!r}). The script wraps the batch itself; "
                "refusing to apply a file that controls its own transaction.")


def sanity_check_sql(content, filename):
    if not content.strip():
        raise RuntimeError(f"{filename}: fetched file is empty.")
    head = content.lstrip()[:200].lower()
    if head.startswith("<") or "404" in head[:20] and "not found" in head:
        raise RuntimeError(f"{filename}: fetched content looks like an error "
                           "page, not SQL. Aborting.")
    if ";" not in content:
        raise RuntimeError(f"{filename}: fetched content has no statements.")


def fetch_migration_file(filename, expected_sha):
    """Fetch the exact file from live master raw URL. Returns bytes.
    Verifies the git blob sha against the API sha when one is known."""
    url = f"{RAW_BASE}/{filename}"
    status, body = http_get(url)
    if status != 200:
        raise RuntimeError(f"Fetch failed for {filename} (HTTP {status}). "
                           "The file may not be on master, or GitHub is down.")
    sanity_check_sql(body.decode("utf-8", errors="replace"), filename)
    if expected_sha:
        actual = git_blob_sha(body)
        if actual != expected_sha:
            raise RuntimeError(
                f"{filename}: blob sha mismatch! fetched {actual[:12]}... "
                f"but master API says {expected_sha[:12]}... . The fetched "
                "file is NOT the master file. Aborting — never apply a "
                "substituted file.")
        log(f"  sha verified: {actual[:12]}... == master API sha")
    else:
        log("  WARNING: no API sha available; blob-sha verification skipped "
            "(content sanity check only).")
    return body


# ---------------------------------------------------------------------------
# psql
# ---------------------------------------------------------------------------
def psql_env(password):
    env = dict(os.environ)
    env["PGPASSWORD"] = password
    return env


def run_psql(password, sql=None, args=None, timeout=PSQL_TIMEOUT_S):
    """Run psql. sql (str) is fed on stdin; args are extra CLI args.
    Returns (returncode, stdout, stderr). The password is never in argv."""
    cmd = ["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1",
           "-h", HOST, "-p", str(PORT), "-U", USER, "-d", DB]
    if args:
        cmd += args
    try:
        proc = subprocess.run(
            cmd, input=sql, env=psql_env(password),
            capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return (None, "", f"psql timed out after {timeout}s (killed; any open "
                         "transaction was rolled back when the session died)")
    return proc.returncode, proc.stdout, proc.stderr


def test_connection(password):
    """Connection test = password verification.
    Returns ('OK', '') | ('WRONG', detail) | ('ERROR', detail)."""
    rc, out, err = run_psql(password, args=["-t", "-A", "-c", "SELECT 1"],
                            timeout=30)
    if rc == 0 and out.strip() == "1":
        return "OK", ""
    detail = (err or out or "").strip()
    if "password authentication failed" in detail:
        return "WRONG", detail[:300]
    if "could not connect" in detail or "Connection refused" in detail \
            or "timed out" in detail or rc is None:
        return "ERROR", detail[:300]
    return "ERROR", (detail or f"psql exited rc={rc}")[:300]


def get_password():
    """PGPASSWORD env var, else an interactive no-echo prompt."""
    pw = os.environ.get("PGPASSWORD")
    if pw:
        return pw
    if not sys.stdin.isatty():
        raise RuntimeError(
            "No password available: PGPASSWORD is not set and stdin is not "
            "a terminal. Set PGPASSWORD or run interactively.")
    pw = getpass.getpass(
        f"DB password for postgres@{HOST} (never stored, never logged): ")
    if not pw:
        raise RuntimeError("Empty password supplied. Aborting.")
    return pw


def ledger_count(password, stem):
    sql = (f"SELECT count(*) FROM {LEDGER} "
           f"WHERE version = '{stem.replace(chr(39), chr(39) * 2)}';")
    rc, out, err = run_psql(password, args=["-t", "-A", "-c", sql], timeout=30)
    if rc != 0:
        raise RuntimeError(f"Ledger read failed: {(err or out).strip()[:300]}")
    return int(out.strip())


def ledger_state(password):
    sql = f"SELECT max(version), count(*) FROM {LEDGER};"
    rc, out, err = run_psql(password, args=["-t", "-A", "-F", "|", "-c", sql],
                            timeout=30)
    if rc != 0:
        raise RuntimeError(f"Ledger state read failed: {(err or out).strip()[:300]}")
    parts = out.strip().split("|")
    return parts[0] if parts else "?", parts[1] if len(parts) > 1 else "?"


def run_check(password, label, sql, kind, expected):
    rc, out, err = run_psql(password, args=["-t", "-A", "-c", sql], timeout=60)
    if rc != 0:
        return False, f"query failed: {(err or out).strip()[:200]}"
    got = out.strip()
    if kind == "eq":
        return (got == expected), f"got {got!r}, expected {expected!r}"
    if kind == "ge":
        try:
            return (int(got) >= expected), f"got {got!r}, expected >= {expected}"
        except ValueError:
            return False, f"unparsable output {got!r}"
    return False, "unknown check kind"


def apply_one(password, num, filename, content, stem):
    """Apply one migration: BEGIN + file + ledger INSERT + COMMIT, then verify.
    Returns True on success; raises RuntimeError on failure (transaction
    rolled back by psql exiting without COMMIT)."""
    name = ledger_name(stem)
    sql_text = content.decode("utf-8")
    if not sql_text.endswith("\n"):
        sql_text += "\n"
    batch = (
        "BEGIN;\n"
        + sql_text
        + f"INSERT INTO {LEDGER} (version, name, statements) "
          f"VALUES ('{stem}', '{name}', NULL);\n"
        + "COMMIT;\n"
    )
    log(f"  applying {filename} (one transaction: file + ledger INSERT)...")
    rc, out, err = run_psql(password, sql=batch)
    if rc != 0:
        detail = (err or out).strip()
        raise RuntimeError(
            f"Apply FAILED for {filename} (psql rc={rc}). Transaction rolled "
            f"back — nothing was half-applied.\n"
            f"  psql error (first 500 chars): {detail[:500]}")
    # Show any NOTICE output from the migration (backfill counts etc.).
    notices = [l for l in (out or "").splitlines()
               if l.strip().startswith(("NOTICE:", "WARNING:"))]
    for line in notices[:20]:
        log(f"  psql: {line.strip()[:200]}")
    # Verify: ledger row present.
    count = ledger_count(password, stem)
    if count < 1:
        raise RuntimeError(
            f"Verification FAILED for {filename}: ledger row for "
            f"version {stem!r} is missing after COMMIT.")
    log(f"  ledger row present for {stem!r} (count={count})")
    # Verify: key objects (mapped migrations only).
    checks = VERIFY_MAP.get(num)
    if not checks:
        log("  NOTE: no object map for this migration — ledger verification "
            "only. Run the package's own verification queries to confirm "
            "its objects.")
        return True
    failed = []
    for label, sql, kind, expected in checks:
        ok, detail = run_check(password, label, sql, kind, expected)
        log(f"  verify [{label}]: {'PASS' if ok else 'FAIL'} ({detail})")
        if not ok:
            failed.append(label)
    if failed:
        raise RuntimeError(
            f"Verification FAILED for {filename}: {len(failed)} object "
            f"check(s) failed: {failed}. The migration committed but its "
            "objects are not as expected — investigate before continuing.")
    return True


def main(argv):
    test_only = "--test-connection" in argv
    dry_run = "--dry-run" in argv
    yes = "--yes" in argv
    args = [a for a in argv
            if a not in ("--test-connection", "--dry-run", "--yes")]

    if test_only and dry_run:
        print("ERROR: --test-connection and --dry-run are mutually exclusive.",
              file=sys.stderr)
        return 2
    if not test_only and not args:
        print(__doc__.split("USAGE")[0], file=sys.stderr)
        print("ERROR: no migrations given. See usage above.", file=sys.stderr)
        return 2

    # --- password (only needed for real work, not for --dry-run) ---
    password = None
    if not dry_run:
        try:
            password = get_password()
        except RuntimeError as exc:
            log(f"ERROR: {exc}")
            return 2

    # --- connection test (this IS the password verification) ---
    if not dry_run:
        log(f"Testing connection to {HOST}:{PORT} as {USER}...")
        status, detail = test_connection(password)
        if status == "OK":
            log("PASSWORD OK — connected to prod Postgres.")
        elif status == "WRONG":
            log("PASSWORD WRONG — password authentication failed for "
                f"user {USER!r}.")
            log(f"  psql: {detail}")
            log("The password on file is wrong or was mistyped. Fix it and "
                "retry; nothing was applied.")
            return 1
        else:
            log(f"CONNECTION ERROR — could not reach the DB: {detail}")
            if ("invalid response to SSL negotiation" in detail
                    or "expected authentication request from server" in detail):
                log("HINT: this looks like a network egress/proxy intercepting "
                    "the connection instead of a Postgres server (the reply "
                    "is not Postgres protocol). Direct database connections "
                    "may be turned off for this machine — in Muse: Settings "
                    "-> Permissions -> Direct network protocols -> set "
                    "'databases' to Ask (not Deny). Or run this script from "
                    "a machine with direct Postgres access.")
            return 2
        if test_only:
            return 0

    # --- resolve + fetch (dry-run stops after this) ---
    try:
        listing = fetch_master_listing()
        log(f"Master migration listing fetched ({len(listing)} files).")
    except RuntimeError as exc:
        log(f"ERROR: {exc}")
        if dry_run:
            return 2
        # For real applies, the listing is required to resolve numbers AND
        # to sha-verify. Without it, refuse rather than apply unverified.
        log("Refusing to apply without the master listing (needed for "
            "filename resolution and blob-sha verification).")
        return 2

    plan = []
    for arg in args:
        try:
            num, filename, stem = resolve_migration(arg, listing)
        except RuntimeError as exc:
            log(f"ERROR: {exc}")
            return 2
        try:
            content = fetch_migration_file(filename, listing.get(filename, ""))
        except RuntimeError as exc:
            log(f"ERROR: {exc}")
            return 2
        text = content.decode("utf-8", errors="replace")
        try:
            check_no_txn_control(text, filename)
            sanity_check_sql(text, filename)
        except RuntimeError as exc:
            log(f"ERROR: {exc}")
            return 2
        plan.append((num, filename, stem, content))
        log(f"Ready: {filename} ({len(content)} bytes, stem {stem!r})")

    if dry_run:
        log("DRY RUN complete — nothing applied, no DB connection made.")
        for num, filename, stem, _ in plan:
            log(f"  would apply: {filename} "
                f"(ledger version {stem!r}, name {ledger_name(stem)!r})")
        return 0

    # --- pre-apply ledger state ---
    try:
        maxv, total = ledger_state(password)
        log(f"Ledger before: max(version)={maxv!r}, rows={total}")
    except RuntimeError as exc:
        log(f"ERROR: {exc}")
        return 2

    # --- already-applied filter ---
    todo = []
    for num, filename, stem, content in plan:
        try:
            count = ledger_count(password, stem)
        except RuntimeError as exc:
            log(f"ERROR: {exc}")
            return 2
        if count >= 1:
            log(f"SKIP {filename}: ALREADY-APPLIED "
                f"(ledger already has version {stem!r}).")
        else:
            todo.append((num, filename, stem, content))
    if not todo:
        log("Nothing to apply — every requested migration is already in "
            "the ledger.")
        return 0

    # --- confirmation ---
    if not yes:
        if not sys.stdin.isatty():
            log("ERROR: non-interactive run without --yes. Refusing to "
                "apply. Re-run with --yes to confirm.")
            return 2
        print("\nWill apply, in order:")
        for num, filename, stem, _ in todo:
            print(f"  - {filename} (ledger version {stem!r})")
        answer = input("Proceed? [y/N] ").strip().lower()
        if answer not in ("y", "yes"):
            log("Aborted by operator. Nothing applied.")
            return 0

    # --- apply loop (stop on first failure) ---
    for num, filename, stem, content in todo:
        log(f"== {filename} ==")
        try:
            apply_one(password, num, filename, content, stem)
        except RuntimeError as exc:
            log(f"ERROR: {exc}")
            log("STOPPED at first failure. Later migrations were NOT "
                "attempted. The failed migration rolled back.")
            return 1
        log(f"DONE {filename}")

    try:
        maxv, total = ledger_state(password)
        log(f"Ledger after: max(version)={maxv!r}, rows={total}")
    except RuntimeError as exc:
        log(f"WARNING: could not re-read ledger state: {exc}")
    log("ALL REQUESTED MIGRATIONS APPLIED + VERIFIED.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
