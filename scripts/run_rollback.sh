#!/usr/bin/env bash
# Run one rollback the only way it is safe to run one.
#
# A rollback has no applier. The documented way to run one is a person with
# psql, and plain psql prints a guard's error, keeps going, and runs the DDL
# after it - so the guard never guarded anything and the object it was meant to
# protect is gone anyway. This wraps the file in one transaction with
# ON_ERROR_STOP set, so a raise aborts the file and nothing commits, and it does
# not trust the exit code: an ERROR line in the output fails the run even when
# psql says 0.
#
#   ROLLBACK_DB_URL='postgresql://user@host:5432/dbname' \
#     scripts/run_rollback.sh supabase/rollback/449_customer_surface_hardening_rollback.sql
#
# It refuses, before connecting:
#   * a file outside supabase/rollback once the path is resolved - ../ and a
#     symlink pointing out of the directory are both refused - or one that is
#     not a .sql file;
#   * an empty file, a top-level COMMIT/ROLLBACK/END/ABORT, a top-level BEGIN
#     that is not one of the named exceptions, or a psql meta-command, which can
#     end the transaction or run a file this check never sees
#     (tool/check_rollback_file.py);
#   * a run with no explicit target: ROLLBACK_DB_URL must name a host and a
#     database. There is no default, and no fallback to DATABASE_URL or
#     SUPABASE_DB_URL, because the variable that is usually set is the one that
#     points at production.
# and after it runs:
#   * an output that contains an ERROR line, even when the exit code is zero.
#
# It takes the applier's advisory lock, inside the same transaction and before the
# file's first statement, because the file's read is the decision: a rollback reads
# a function body, decides, and replaces it. apply_migration.py serialises the same
# way, on hashtext('delwaqty.apply_migration'), taken before its own registry
# re-check. Without this, a rollback and a forward apply can run against one
# database at the same time, each believing it holds the operation.
#
# The same string and the same call form on purpose. A different key would exclude
# only itself, and the two-int form (pg_advisory_xact_lock(int, int)) lives in a
# different space entirely and would exclude nothing at all. The name reads as an
# apply and now covers a rollback as well; renaming it is the advisory-lock-family
# work, and it has to be taken by both tools in one change, old key then new, or an
# applier that is already running stops excluding a rollback that has moved.
#
# No lock_timeout: this script's failure path says the outcome is unknown, and that
# would be a lie for a lock that was never taken. Waiting is the correct behaviour
# for a rollback queued behind an apply, and it is visible in the printed line.
#
# What it does not claim: a nonzero exit means the outcome is unknown, not that
# nothing committed. psql returns nonzero for a lost connection as readily as
# for a failed statement, and a transaction whose COMMIT never came back may
# still have landed. The failure message says so, and it does not invite a
# retry, because a second run of a rollback that partly applied is a second
# change to the schema.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

refuse() {
    printf 'run_rollback: refused: %s\n' "$*" >&2
    exit 2
}

[ "$#" -eq 1 ] || refuse "exactly one rollback file, by path. Usage: scripts/run_rollback.sh supabase/rollback/<n>_<name>_rollback.sql"
file="$1"

case "$file" in
    /*) path="$file" ;;
    *) path="$ROOT/$file" ;;
esac

[ -f "$path" ] || refuse "no such file: $file"

# Containment is about the file that runs, not the string that names it. A
# textual prefix check passes supabase/rollback/../../outside.sql, and any
# symlink inside supabase/rollback that points out of it. Resolve both sides,
# compare the resolved paths, and give the resolved path to the checker and to
# psql, so the file that is validated is the file that runs.
path="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$path")" \
    || refuse "could not resolve the path of $file"
rollback_dir="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$ROOT/supabase/rollback")" \
    || refuse "could not resolve supabase/rollback"
case "$path" in
    "$rollback_dir"/*) ;;
    *) refuse "$file is not under supabase/rollback - this runner applies rollbacks, nothing else" ;;
esac
case "$path" in
    *.sql) ;;
    *) refuse "$file is not a .sql file" ;;
esac

url="${ROLLBACK_DB_URL:-}"
[ -n "$url" ] || refuse "ROLLBACK_DB_URL is not set. There is no default and no fallback to DATABASE_URL or SUPABASE_DB_URL: the database a rollback lands on has to be named on purpose"
[[ "$url" =~ ^postgres(ql)?://([^/?#@]*@)?[^/?#]+/[^/?#]+ ]] || refuse "ROLLBACK_DB_URL must name a host and a database. postgresql://user@/db and postgresql://host/?dbname=db both pass a loose check and then take the missing half from the environment, so the rollback can land on a database nobody named"
[ -z "${PGSERVICE:-}" ] || refuse "PGSERVICE is set, which can retarget the connection behind ROLLBACK_DB_URL. Unset it and name the database explicitly"

# The file's own shape: empty, top-level COMMIT/ROLLBACK, top-level BEGIN.
python3 "$ROOT/tool/check_rollback_file.py" "$path" || exit $?

# The target line is built from parsed fields, never from the URL. A redaction
# that fails - an empty path with the database in a query parameter, say - would
# print the password into a log that outlives the run, so nothing here can fall
# back to the original string: a URL that will not parse into a host and a
# database is refused rather than echoed.
target="$(printf '%s' "$url" | python3 -c '
import sys, urllib.parse
raw = sys.stdin.read().strip()
try:
    parts = urllib.parse.urlsplit(raw)
    host = parts.hostname or ""
    database = parts.path.lstrip("/")
    user = parts.username or ""
    port = parts.port
except ValueError:
    host = database = ""
if not host or not database:
    print("")
else:
    print("%s@%s%s/%s" % (user, host, ":%d" % port if port else "", database))
')"
[ -n "$target" ] || refuse "ROLLBACK_DB_URL does not parse into a host and a database, so it will not be printed or connected with"
printf 'run_rollback: %s -> %s\n' "${path#"$rollback_dir"/}" "$target"

out="$(mktemp)"
trap 'rm -f "$out"' EXIT

# -c runs before -f, and --single-transaction wraps both in one transaction
# ("execute as a single transaction", psql --help), so the lock is held by the
# transaction that reads the body and replaces it, and released by its COMMIT or
# its rollback. The lock statement is first for exactly that reason - only the
# isolation level sits ahead of it, because SET TRANSACTION has to be the
# transaction's first statement.
#
# The isolation level is pinned rather than inherited. Everything below reads a
# row, decides, and writes on that decision, and the answer must not depend on
# whatever default_transaction_isolation the database was configured with. READ
# COMMITTED is the level apply_migration.py runs at, so both tools now see the
# same rows under the same rules, and a server set to REPEATABLE READ cannot give
# this transaction a snapshot taken before its lock was granted.
#
# LC_ALL=C because the checks after this call read psql's output as text - an
# ERROR line, a severity word. A localised psql prints those words translated, so
# the same failure would print a line none of those checks recognise, and exit 0
# would then be reported as success. Pinned on this one command rather than
# exported, so it cannot change how the rest of the script prints.
printf 'run_rollback: taking the applier lock delwaqty.apply_migration inside this transaction\n'
LC_ALL=C psql "$url" -X -q -v ON_ERROR_STOP=1 --single-transaction \
    -c "SET TRANSACTION ISOLATION LEVEL READ COMMITTED;" \
    -c "SELECT pg_advisory_xact_lock(hashtext('delwaqty.apply_migration'));" \
    -f "$path" >"$out" 2>&1
rc=$?
cat "$out"

if [ "$rc" -ne 0 ]; then
    # Not "nothing was committed". psql returns nonzero for a lost connection as
    # readily as for a failed statement, and a COMMIT that never came back may
    # still have landed. A state that cannot tell "did not happen" from
    # "happened and the record was lost" has to say so.
    printf 'run_rollback: FAILED (psql exit %d). The outcome is unknown: the transaction may or may not have committed, and this exit code cannot tell which. Do not re-run this file on that database until someone has looked at what is actually there.\n' "$rc" >&2
    exit "$rc"
fi

# The whole defect: an error printed, and the file carried on. The exit code is
# not the evidence; the output is.
# psql prefixes its errors with the file and line ("psql:path:6: ERROR: ..."),
# so the pattern cannot anchor at the start of the line. Anchoring it there is
# why the first version of this check passed a run whose output was full of
# ERROR lines.
if grep -qE '(^|[[:space:]])(ERROR|FATAL|PANIC):' "$out"; then
    printf 'run_rollback: FAILED. psql exited 0 but the output contains an error line. The outcome is unknown: the transaction may or may not have committed. Do not re-run this file on that database until someone has looked at what is actually there.\n' >&2
    exit 1
fi

printf 'run_rollback: committed %s\n' "${path#"$rollback_dir"/}"
