#!/usr/bin/env bash
# Proves tool/check_acl_drift.sql in both directions, against a chain-built database.
#
# Why this exists: the read's first version failed open. When a function is absent,
# to_regprocedure returns NULL, the lateral matches nothing, and a cell that expects NO grant
# compared equal to false and read as fine - so the two functions whose cells all expect false
# (is_supervisor_of, _is_global_admin_uid) would have been reported clean had either been dropped
# on production. The clause that fixes it is obviously right on reading, which is exactly the
# argument this repository has stopped accepting: a clause nobody has seen fire is a claim.
#
# Both halves are required. A query that returns nothing because it is broken looks identical to
# one that returns nothing because nothing has drifted, so the clean run is what makes the drop
# run mean anything.
#
# Usage: tool/prove_acl_drift_read.sh [database-url]
# The default is the local chain database the pgTAP job builds. It never touches production and
# holds no production credential.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DB="${1:-postgresql://postgres:postgres@localhost:54322/postgres}"
READ="$ROOT/tool/check_acl_drift.sql"
FN='public.is_supervisor_of(uuid,uuid)'
fail=0

# Three, not "more than zero": the pinned list holds three cells for this function - PUBLIC, anon
# and authenticated - and the number is what shows the NULL test catching every cell of an absent
# function rather than one of them. CASCADE cannot disturb the count: no other pinned function
# depends on this one, so its own three cells are the only rows a drop can produce.
EXPECTED=3

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# 1. Clean chain, empty result.
psql "$DB" -At -F'|' -v ON_ERROR_STOP=1 -f "$READ" > "$tmp/clean.out" 2> "$tmp/clean.err"
rc=$?
cat "$tmp/clean.err" >&2
if [ "$rc" -ne 0 ]; then
  echo "FAIL: the read did not run on a freshly built chain (psql exit $rc):" >&2
  cat "$tmp/clean.out" >&2
  fail=1
elif [ -s "$tmp/clean.out" ]; then
  echo "FAIL: the read found drift on a freshly built chain - either the chain is drifted or the read is wrong:" >&2
  cat "$tmp/clean.out" >&2
  fail=1
else
  echo "ok: on an undrifted chain the read returns zero rows"
fi

# 2. Drop a function whose cells all expect NO grant, and require a row for every one of them.
#    The drop runs inside a transaction that is rolled back, so the database is left exactly as it
#    was and a failure here cannot contaminate the suite that runs after it. stderr is kept out of
#    the counted stream on purpose: CASCADE emits a NOTICE per dependent object and those lines
#    must not be able to look like rows.
psql "$DB" -At -F'|' -v ON_ERROR_STOP=1 > "$tmp/dropped.out" 2> "$tmp/dropped.err" <<SQL
BEGIN;
DROP FUNCTION $FN CASCADE;
\i $READ
ROLLBACK;
SQL
rc=$?
cat "$tmp/dropped.err" >&2
if [ "$rc" -ne 0 ]; then
  echo "FAIL: the read did not run with the function dropped (psql exit $rc):" >&2
  cat "$tmp/dropped.out" >&2
  fail=1
else
  rows=$(grep -c 'is_supervisor_of' "$tmp/dropped.out" || true)
  if [ "$rows" -ne "$EXPECTED" ]; then
    echo "FAIL: expected $EXPECTED row(s) for the dropped function, got $rows - the read is not" >&2
    echo "      catching every cell of an absent function, which is the fail-open case:" >&2
    cat "$tmp/dropped.out" >&2
    fail=1
  else
    echo "ok: with $FN dropped the read returns $EXPECTED rows, all naming it"
    sed 's/^/    /' "$tmp/dropped.out"
  fi
fi

# 3. And the run must be non-empty, which is the property the job's failure condition depends on.
if [ -s "$tmp/dropped.out" ]; then
  echo "ok: the dropped-function run is non-empty, so the step's fail-on-output condition would fire"
else
  echo "FAIL: the dropped-function run was empty, so the job would have reported the all-clear" >&2
  fail=1
fi

exit "$fail"
