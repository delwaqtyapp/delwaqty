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
# The third case is the population. The read compares the list it was given, so a list that has
# lost a cell inspects less than the file claims and prints the all-clear in the same shape as a
# clean production - and no other check in the repository reads this list, so nothing else would
# notice. Case 3 runs a doctored copy with one cell removed and requires exactly one row saying the
# count is short. The copy is edited in the temp dir; the file under test is never modified.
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

# 4. The population assertion, on a doctored copy with one pinned cell removed. Twelve is the
#    number of VALUES rows the doctored list holds, not "fewer than thirteen": the copy is made by
#    deleting exactly one cell, so a different count means the doctoring itself went wrong and this
#    case is testing something other than a short list.
#
#    The cell removed is the _storage_doc_admin_scope(uuid,text) / authenticated one, and it is
#    NOT the last row on purpose. The last row carries no trailing comma, so deleting it leaves
#    "..., true)," followed by ")" and the copy does not parse: psql under ON_ERROR_STOP=1 then
#    exits non-zero, this case prints "the doctored copy did not run", and the step goes red for a
#    syntax error instead of for the population branch. The copy is parsed below before it is run,
#    because a case whose failure mode is a syntax error looks exactly like a case that works until
#    someone reads the output.
SHORT=12
sed "/('public\._storage_doc_admin_scope(uuid,text)', *'authenticated', true)/d" "$READ" > "$tmp/short.sql"
rows_in_copy=$(grep -c "^  ('public\." "$tmp/short.sql" || true)
if [ "$rows_in_copy" -ne "$SHORT" ]; then
  echo "FAIL: the doctored copy holds $rows_in_copy pinned cell(s), expected $SHORT - the sed did not" >&2
  echo "      remove exactly the one cell this case removes, so the population case is not being run:" >&2
  fail=1
elif ! python3 "$ROOT/tool/check_sql_parse.py" "$tmp/short.sql" > "$tmp/short.parse" 2>&1; then
  echo "FAIL: the doctored copy does not parse, so this case would be testing a syntax error rather" >&2
  echo "      than the population branch:" >&2
  cat "$tmp/short.parse" >&2
  fail=1
else
  psql "$DB" -At -F'|' -v ON_ERROR_STOP=1 -f "$tmp/short.sql" > "$tmp/short.out" 2> "$tmp/short.err"
  rc=$?
  cat "$tmp/short.err" >&2
  if [ "$rc" -ne 0 ]; then
    echo "FAIL: the doctored copy did not run (psql exit $rc):" >&2
    cat "$tmp/short.out" >&2
    fail=1
  elif [ "$(wc -l < "$tmp/short.out")" -ne 1 ]; then
    echo "FAIL: expected exactly one row from the population assertion on a $SHORT-cell list, got:" >&2
    cat "$tmp/short.out" >&2
    fail=1
  elif ! grep -qxF "POPULATION|cells_inspected|expected 13|$SHORT" "$tmp/short.out"; then
    echo "FAIL: the population assertion did not report the short list; it printed:" >&2
    cat "$tmp/short.out" >&2
    fail=1
  else
    echo "ok: a $SHORT-cell list emits the population row, so a short list cannot pass as clean"
    sed 's/^/    /' "$tmp/short.out"
  fi
fi

# 5. The duplicate shape, which is the case a row count cannot see: the list still holds THIRTEEN
#    rows but only TWELVE distinct (function, role) pairs. It is the shape a merge resolution
#    produces - one line duplicated, another dropped - so a count of rows agrees with the claim of
#    thirteen while a cell has gone. The copy replaces the last pinned cell with a copy of the cell
#    above it, so the row count stays 13 and only the distinct count falls.
#
#    This case proves the fix rather than the claim: on the count(*) arm the copy holds thirteen
#    rows, the arm stays silent, and this case fails. Parsed before it is run, for the same reason
#    as case 4.
DUP_ROWS=13
DUP_DISTINCT=12
sed "s/^  ('public\._is_country_admin_uid(uuid)', *'authenticated', true)$/  ('public._storage_doc_admin_scope(uuid,text)',   'authenticated', true)/" "$READ" > "$tmp/dup.sql"
rows_in_dup=$(grep -c "^  ('public\." "$tmp/dup.sql" || true)
distinct_in_dup=$(grep "^  ('public\." "$tmp/dup.sql" | awk -F"'" '{print $2"|"$4}' | sort -u | wc -l)
if [ "$rows_in_dup" -ne "$DUP_ROWS" ] || [ "$distinct_in_dup" -ne "$DUP_DISTINCT" ]; then
  echo "FAIL: the duplicate copy holds $rows_in_dup row(s) and $distinct_in_dup distinct cell(s)," >&2
  echo "      expected $DUP_ROWS and $DUP_DISTINCT - the doctoring did not produce the shape this" >&2
  echo "      case exists for, so the population branch is not being tested against a duplicate:" >&2
  fail=1
elif ! python3 "$ROOT/tool/check_sql_parse.py" "$tmp/dup.sql" > "$tmp/dup.parse" 2>&1; then
  echo "FAIL: the duplicate copy does not parse, so this case would be testing a syntax error:" >&2
  cat "$tmp/dup.parse" >&2
  fail=1
else
  psql "$DB" -At -F'|' -v ON_ERROR_STOP=1 -f "$tmp/dup.sql" > "$tmp/dup.out" 2> "$tmp/dup.err"
  rc=$?
  cat "$tmp/dup.err" >&2
  if [ "$rc" -ne 0 ]; then
    echo "FAIL: the duplicate copy did not run (psql exit $rc):" >&2
    cat "$tmp/dup.out" >&2
    fail=1
  elif [ "$(wc -l < "$tmp/dup.out")" -ne 1 ]; then
    echo "FAIL: expected exactly one row from the population assertion on a $DUP_ROWS-row," >&2
    echo "      $DUP_DISTINCT-distinct list, got:" >&2
    cat "$tmp/dup.out" >&2
    fail=1
  elif ! grep -qxF "POPULATION|cells_inspected|expected 13|$DUP_DISTINCT" "$tmp/dup.out"; then
    echo "FAIL: the population assertion did not report the duplicate; it printed:" >&2
    cat "$tmp/dup.out" >&2
    fail=1
  else
    echo "ok: a $DUP_ROWS-row list holding $DUP_DISTINCT distinct cells emits the population row,"
    echo "    so a duplicated line cannot stand in for a dropped one"
    sed 's/^/    /' "$tmp/dup.out"
  fi
fi

exit "$fail"
