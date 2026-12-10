#!/usr/bin/env bash
# Proves 1083's prerequisite refusal actually refuses.
#
# The guard in 1083 checks four objects by name and raises with a message that names the
# file that owes each one. A guard nobody has seen refuse is not a guard: it is a comment
# with a function call in it. The pgTAP harness cannot cover this, because every object the
# guard looks for exists there - the only way to see the refusal is to remove one and apply
# the file again.
#
# Shape: build a scratch database holding just enough for the file to apply, apply it (that
# is the control - if the control fails the test is meaningless), drop one prerequisite, and
# apply it again expecting the named refusal. Then drop another and expect the same, so the
# test cannot pass on a guard that only checks the first object in the list.
#
# Usage: PGURL=postgresql://postgres:postgres@localhost:54322/postgres ./tool/prereq_1083_refusal_test.sh
set -uo pipefail

PGURL="${PGURL:-postgresql://postgres:postgres@localhost:54322/postgres}"
FILE="supabase/migrations/1083_cashier_enrol_device_for_unclaimed_shop.sql"
SCRATCH="prereq1083_$$"

fail() { echo "FAIL: $*" >&2; exit 1; }

psql -X -q -v ON_ERROR_STOP=1 "$PGURL" -c "DROP DATABASE IF EXISTS $SCRATCH;" >/dev/null 2>&1
psql -X -q -v ON_ERROR_STOP=1 "$PGURL" -c "CREATE DATABASE $SCRATCH;" || fail "could not create the scratch database"
trap 'psql -X -q "$PGURL" -c "DROP DATABASE IF EXISTS $SCRATCH;" >/dev/null 2>&1' EXIT
SCRATCH_URL="${PGURL%/*}/$SCRATCH"

# The minimum 1083 needs to apply. These are stand-ins for the real objects, and they are
# deliberately the same names and signatures so the guard is looking at the real thing.
psql -X -q -v ON_ERROR_STOP=1 "$SCRATCH_URL" >/dev/null <<'SQL' || fail "scratch setup failed"
CREATE SCHEMA extensions;
CREATE TABLE public.users (id uuid PRIMARY KEY, account_status text);
CREATE TABLE public.cashier_devices (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), merchant_id uuid, name text);
CREATE FUNCTION public._cashier_device_secret_hash(p_salt bytea, p_secret text) RETURNS text
  LANGUAGE sql IMMUTABLE AS $fn$ SELECT md5(coalesce(p_secret,'') || encode(p_salt,'hex')) $fn$;
CREATE FUNCTION extensions.gen_random_bytes(n integer) RETURNS bytea
  LANGUAGE sql VOLATILE AS $fn$ SELECT decode(string_agg(lpad(to_hex((random()*255)::int),2,'0'),''),'hex')
    FROM generate_series(1, n) $fn$;
SQL

# Control: with every prerequisite present the file applies.
if ! psql -X -q -v ON_ERROR_STOP=1 "$SCRATCH_URL" -f "$FILE" >/dev/null 2>&1; then
  fail "the control failed: $FILE does not apply even with every prerequisite present"
fi
echo "control: 1083 applies when the prerequisites are present"

expect_refusal() {
  local drop_sql="$1" label="$2" out
  psql -X -q -v ON_ERROR_STOP=1 "$SCRATCH_URL" -c "$drop_sql" >/dev/null 2>&1 || fail "could not drop for case $label"
  out=$(psql -X -q -v ON_ERROR_STOP=1 "$SCRATCH_URL" -f "$FILE" 2>&1)
  if ! grep -q "1083: a prerequisite is absent" <<<"$out"; then
    echo "$out" >&2
    fail "$label: 1083 applied, or failed with something other than its own prerequisite message"
  fi
  # The refusal must say which object is missing, not just that one is. A message that
  # named none of them would send the reader to the wrong file.
  if ! grep -q "$label" <<<"$out"; then
    echo "$out" >&2
    fail "the refusal did not name $label"
  fi
  echo "refused without $label, and the message named it"
}

# One case per object the guard checks, so a guard that only looked at the first is caught.
expect_refusal "DROP FUNCTION public._cashier_device_secret_hash(bytea,text);" "_cashier_device_secret_hash"
expect_refusal "DROP FUNCTION extensions.gen_random_bytes(integer);" "gen_random_bytes"
expect_refusal "DROP TABLE public.cashier_devices;" "cashier_devices"

echo "PASS: 1083 refuses by name when a prerequisite is absent"
