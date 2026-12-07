#!/usr/bin/env bash
# 1080's rollback refuses, and it refuses for the right reason in each state.
#
# A raise that always fires can still be wrong about why it fired: this file raises a
# different sentence depending on whether 1080 was applied, and a bad pin would make it
# claim "1080 was never applied here" on a database where it was. An operator would read a
# confident, false sentence and stop looking. So each state is exercised and the message
# is asserted, not just the nonzero exit.
#
#   A. where 1080 is applied (the CI chain database): the refusal, naming 837 and the
#      finite-price guard.
#   B. where cashier_sync_push does not exist at all: "only for a target where 1080 was
#      applied", so an operator knows the file is not for this database.
#   C. where cashier_sync_push exists with some other body: "this is not the body 1080
#      installed", which is the pin doing its job rather than the pin being wrong.
#
#   ROLLBACK_DB_URL='postgresql://user@host:5432/db' tool/rollback_1080_refusal_test.sh
#
# States B and C are built in a scratch database this script creates and drops, so they
# cost one empty database, not a second chain.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FILE="supabase/rollback/1080_pos_sync_refuses_non_positive_lines_rollback.sql"
CHAIN_URL="${ROLLBACK_DB_URL:-}"
SCRATCH_DB="rollback_probe_1080_$$"

if [ -z "$CHAIN_URL" ]; then
  echo "refusing: set ROLLBACK_DB_URL to a database where the chain is applied" >&2
  exit 2
fi
if [ ! -f "$ROOT/$FILE" ]; then
  echo "refusing: $FILE is missing" >&2
  exit 2
fi

# The pins in the rollback are character counts, and length(prosrc) only counts characters
# on a UTF-8 database. On a SQL_ASCII one it counts bytes, the pin reads wrong, and the file
# would answer "this is not the body 1080 installed" on a database where 1080 is applied -
# the exact false sentence this test exists to catch, produced by the database instead of
# the file. Proven the hard way: the same body reads 39405 characters and 39439 bytes.
enc=$(psql "$CHAIN_URL" -At -c "show server_encoding;" 2>/dev/null)
if [ "$enc" != "UTF8" ]; then
  echo "refusing: server_encoding is '${enc:-unknown}', not UTF8. The pins in this file are character counts; on a non-UTF8 database they read as bytes and the refusal message would name the wrong reason." >&2
  exit 2
fi

scratch_url() { printf '%s' "$CHAIN_URL" | sed -E "s#/[^/?]+(\?.*)?\$#/${SCRATCH_DB}\1#"; }

psql_admin() { psql "$CHAIN_URL" -v ON_ERROR_STOP=1 -q "$@"; }

fail=0
expect() { # name expected-substring url
  local name="$1" want="$2" url="$3" out rc
  out=$(cd "$ROOT" && ROLLBACK_DB_URL="$url" scripts/run_rollback.sh "$FILE" 2>&1); rc=$?
  if [ "$rc" -eq 0 ]; then
    echo "FAIL $name: the rollback exited 0, so it did not refuse"; fail=1; return
  fi
  if ! printf '%s' "$out" | grep -qF "$want"; then
    echo "FAIL $name: refused, but not with the expected sentence"; fail=1
    printf '%s\n' "$out" | sed -n '1,12p' | sed 's/^/    /'
    return
  fi
  echo "PASS $name"
}

# A. the chain database, where 1080 is applied.
expect "A 1080 applied -> the refusal" \
  "1080 rollback refuses: the body it would restore (837" "$CHAIN_URL"

# B and C need a database this script owns.
psql_admin -c "drop database if exists $SCRATCH_DB;" >/dev/null 2>&1
if ! psql_admin -c "create database $SCRATCH_DB;" >/dev/null 2>&1; then
  echo "FAIL B/C: could not create the scratch database $SCRATCH_DB"; fail=1
else
  SB="$(scratch_url)"
  # B. nothing installed at all.
  expect "B no cashier_sync_push -> not for this database" \
    "only for a target where 1080 was applied" "$SB"

  # C. a body that is not 1080's.
  psql "$SB" -v ON_ERROR_STOP=1 -q -c \
    "create function public.cashier_sync_push(uuid,jsonb,uuid,text) returns jsonb language plpgsql as \$f\$ begin return '{}'::jsonb; end \$f\$;" \
    >/dev/null 2>&1 || { echo "FAIL C: could not create the stub function"; fail=1; }
  expect "C another body -> the pin refuses" \
    "this is not the body 1080 installed" "$SB"
fi
psql_admin -c "drop database if exists $SCRATCH_DB;" >/dev/null 2>&1

if [ "$fail" -ne 0 ]; then
  echo "rollback 1080 refusal test: FAILED" >&2
  exit 1
fi
echo "rollback 1080 refusal test: all states refused with the sentence that names why"
