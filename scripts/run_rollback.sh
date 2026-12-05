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
#   * a file outside supabase/rollback, or one that is not a .sql file;
#   * an empty file, a top-level COMMIT/ROLLBACK/END, or a top-level BEGIN that
#     is not one of the named exceptions (tool/check_rollback_file.py);
#   * a run with no explicit target: ROLLBACK_DB_URL must name a host and a
#     database. There is no default, and no fallback to DATABASE_URL or
#     SUPABASE_DB_URL, because the variable that is usually set is the one that
#     points at production.
# and after it runs:
#   * an output that contains an ERROR line, even when the exit code is zero.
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
case "$path" in
    "$ROOT"/supabase/rollback/*) ;;
    *) refuse "$file is not under supabase/rollback - this runner applies rollbacks, nothing else" ;;
esac
case "$path" in
    *.sql) ;;
    *) refuse "$file is not a .sql file" ;;
esac

url="${ROLLBACK_DB_URL:-}"
[ -n "$url" ] || refuse "ROLLBACK_DB_URL is not set. There is no default and no fallback to DATABASE_URL or SUPABASE_DB_URL: the database a rollback lands on has to be named on purpose"
[[ "$url" =~ ^postgres(ql)?://[^/]+/.+ ]] || refuse "ROLLBACK_DB_URL must name a host and a database, not just a host"
[ -z "${PGSERVICE:-}" ] || refuse "PGSERVICE is set, which can retarget the connection behind ROLLBACK_DB_URL. Unset it and name the database explicitly"

# The file's own shape: empty, top-level COMMIT/ROLLBACK, top-level BEGIN.
python3 "$ROOT/tool/check_rollback_file.py" "$path" || exit $?

target="$(printf '%s' "$url" | sed -E 's#^postgres(ql)?://([^@/]*@)?([^/]+)/([^?]+).*#\3/\4#')"
printf 'run_rollback: %s -> %s\n' "${path#"$ROOT"/}" "$target"

out="$(mktemp)"
trap 'rm -f "$out"' EXIT

psql "$url" -X -q -v ON_ERROR_STOP=1 --single-transaction -f "$path" >"$out" 2>&1
rc=$?
cat "$out"

if [ "$rc" -ne 0 ]; then
    printf 'run_rollback: FAILED (psql exit %d). The transaction was rolled back; nothing was committed.\n' "$rc" >&2
    exit "$rc"
fi

# The whole defect: an error printed, and the file carried on. The exit code is
# not the evidence; the output is.
# psql prefixes its errors with the file and line ("psql:path:6: ERROR: ..."),
# so the pattern cannot anchor at the start of the line. Anchoring it there is
# why the first version of this check passed a run whose output was full of
# ERROR lines.
if grep -qE '(^|[[:space:]])(ERROR|FATAL|PANIC):' "$out"; then
    printf 'run_rollback: FAILED. psql exited 0 but the output contains an error line, so the file did not run clean. Treat the rollback as not applied.\n' >&2
    exit 1
fi

printf 'run_rollback: committed %s\n' "${path#"$ROOT"/}"
