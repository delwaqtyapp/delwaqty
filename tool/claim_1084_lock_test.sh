#!/usr/bin/env bash
# Proves the claim's FOR UPDATE lock actually blocks a second claimant.
#
# The file says the pending row is locked before the secret is checked and held through the
# conversion, because two simultaneous retries would otherwise both verify and both convert -
# one claim becoming two device rows. That is the one assertion in this design that protects
# money from a RACE rather than from a mistake, so it is exercised here rather than reasoned
# about: a session takes the row's lock and holds it, a second session calls the claim with a
# statement timeout, and the test asserts the second BLOCKED (it timed out) instead of
# answering. Then the lock is released and the same call succeeds, so the test cannot pass by
# the call being broken for some other reason.
#
# Usage: PGURL=postgresql://postgres:postgres@localhost:54322/postgres ./tool/claim_1084_lock_test.sh
set -uo pipefail

PGURL="${PGURL:-postgresql://postgres:postgres@localhost:54322/postgres}"
SCRATCH="lock1084_$$"
fail() { echo "FAIL: $*" >&2; exit 1; }

psql -X -q "$PGURL" -c "DROP DATABASE IF EXISTS $SCRATCH;" >/dev/null 2>&1
psql -X -q -v ON_ERROR_STOP=1 "$PGURL" -c "CREATE DATABASE $SCRATCH;" >/dev/null || fail "could not create the scratch database"
trap 'psql -X -q "$PGURL" -c "DROP DATABASE IF EXISTS $SCRATCH;" >/dev/null 2>&1' EXIT
URL="${PGURL%/*}/$SCRATCH"

psql -X -q -v ON_ERROR_STOP=1 "$URL" >/dev/null <<'SQL' || fail "scratch setup failed"
CREATE SCHEMA auth;
CREATE SCHEMA extensions;
CREATE TABLE public.users (id uuid PRIMARY KEY, account_status text, email text, phone text);
CREATE TABLE public.cashier_devices (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), merchant_id uuid NOT NULL,
  name text NOT NULL, branch_id uuid, secret_salt bytea NOT NULL, secret_hash bytea NOT NULL,
  permissions jsonb, registered_by uuid, UNIQUE (merchant_id, name));
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
  $fn$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $fn$;
CREATE FUNCTION public._cashier_device_secret_hash(p_salt bytea, p_secret text) RETURNS bytea
  LANGUAGE sql IMMUTABLE AS $fn$ SELECT decode(md5(coalesce(p_secret,'') || encode(p_salt,'hex')), 'hex') $fn$;
CREATE FUNCTION extensions.gen_random_bytes(n integer) RETURNS bytea LANGUAGE sql VOLATILE AS
  $fn$ SELECT decode(string_agg(lpad(to_hex((random()*255)::int),2,'0'),''),'hex') FROM generate_series(1, n) $fn$;
-- The shop path is not what this test is about: 796's real body needs the merchant tables.
CREATE FUNCTION public.cashier_create_shop(p_name text, p_type text) RETURNS jsonb
  LANGUAGE sql VOLATILE AS $fn$ SELECT jsonb_build_object('ok', true, 'shop_id',
    '11111111-1111-4111-8111-111111111111'::uuid, 'created', true) $fn$;
SQL

psql -X -q -v ON_ERROR_STOP=1 "$URL" -f supabase/migrations/1083_cashier_enrol_device_for_unclaimed_shop.sql >/dev/null 2>&1 \
  || fail "1083 did not apply"
psql -X -q -v ON_ERROR_STOP=1 "$URL" -f supabase/migrations/1084_cashier_claim_local_shop.sql >/dev/null 2>&1 \
  || fail "1084 did not apply"

USER_ID="22222222-2222-4222-8222-222222222222"
psql -X -q -v ON_ERROR_STOP=1 "$URL" -c "INSERT INTO public.users VALUES ('$USER_ID','active','z@example.invalid',NULL);" >/dev/null \
  || fail "could not seed the user"

ENROL=$(psql -X -At -v ON_ERROR_STOP=1 "$URL" <<SQL
SELECT set_config('request.jwt.claim.sub','$USER_ID',false);
SELECT public.cashier_enrol_pending_device('local-lock','كاشير')::text;
SQL
) || fail "enrolment failed"
PENDING=$(sed -n 2p <<<"$ENROL" | python3 -c 'import sys,json;print(json.load(sys.stdin)["pending_device_id"])')
SECRET=$(sed -n 2p <<<"$ENROL" | python3 -c 'import sys,json;print(json.load(sys.stdin)["device_secret"])')
[ -n "$PENDING" ] && [ -n "$SECRET" ] || fail "enrolment returned no credential: $ENROL"
echo "enrolled a pending credential for a shop on this PC"

claim() {  # <statement_timeout>
  psql -X -At -v ON_ERROR_STOP=1 "$URL" 2>&1 <<SQL
SELECT set_config('request.jwt.claim.sub','$USER_ID',false);
SET statement_timeout = '$1';
SELECT public.cashier_claim_local_shop('local-lock','$PENDING','$SECRET','بقالة','grocery')::text;
SQL
}

# Session A takes the row's lock and HOLDS it across its own claim, so the window is
# deterministic rather than a race the test hopes to hit. Session B calls the claim during
# that window.
#
# What distinguishes a locked claim from an unlocked one is NOT that B blocks - B's UPDATE of
# the row blocks either way, because A holds the row - it is what B comes back with and when.
# With the lock, B waits inside its own SELECT FOR UPDATE until A commits, then reads a
# claimed row and answers as a replay with A's ids. Without the lock, B reads the row as
# unclaimed immediately, tries to insert its own device, hits the unique name index, and
# answers DEVICE_NAME_TAKEN in milliseconds - a refusal about a name for a claim that
# succeeded. An earlier version of this test only asserted "B blocked" and passed against a
# claim with no lock at all, which is why the assertion is now on B's answer and its elapsed
# time together.
psql -X -q -v ON_ERROR_STOP=1 "$URL" >/tmp/lock1084_a.log 2>&1 <<SQL &
SELECT set_config('request.jwt.claim.sub','$USER_ID',false);
BEGIN;
SELECT 1 FROM public.cashier_pending_devices WHERE id = '$PENDING' FOR UPDATE;
SELECT pg_sleep(3);
SELECT public.cashier_claim_local_shop('local-lock','$PENDING','$SECRET','بقالة','grocery')::text;
COMMIT;
SQL
HOLDER=$!
sleep 1

START=$(date +%s%N)
OUT=$(claim '20s')
ELAPSED_MS=$(( ( $(date +%s%N) - START ) / 1000000 ))
if ! wait "$HOLDER"; then
  # Observed with the lock removed: the two claimants interfere at the unique device-name
  # index - one waits on the index entry, the other waits on the row - and PostgreSQL kills
  # one of them as a deadlock. That is the damage the lock prevents, so it is reported as
  # what it is rather than as an infrastructure problem.
  tail -6 /tmp/lock1084_a.log >&2
  fail "the two claimants interfered instead of queueing: without the row lock they deadlock on the device-name index"
fi

if ! grep -q '"ok": true' <<<"$OUT"; then
  echo "$OUT" >&2
  fail "the second claim did not answer as a replay: it did not wait for the lock"
fi
if ! grep -q '"already_claimed": true' <<<"$OUT"; then
  echo "$OUT" >&2
  fail "the second claim was answered as a fresh claim while the first was in flight"
fi
if [ "$ELAPSED_MS" -lt 1500 ]; then
  echo "$OUT" >&2
  fail "the second claim answered in ${ELAPSED_MS}ms - it did not wait for the row lock"
fi
echo "the second claim waited ${ELAPSED_MS}ms for the lock and answered as a replay"

A_DEVICE=$(psql -X -At "$URL" -c "SELECT claimed_device_id FROM public.cashier_pending_devices WHERE id = '$PENDING';")
B_DEVICE=$(grep -o '{"ok".*}' <<<"$OUT" | head -1 | python3 -c 'import sys,json;print(json.load(sys.stdin)["device_id"])' 2>/dev/null)
[ -n "$B_DEVICE" ] && [ "$A_DEVICE" = "$B_DEVICE" ] \
  || fail "the replay named device $B_DEVICE while the row records $A_DEVICE"
DEVICES=$(psql -X -At "$URL" -c "SELECT count(*) FROM public.cashier_devices WHERE merchant_id = '11111111-1111-4111-8111-111111111111';")
[ "$DEVICES" = "1" ] || fail "one claim produced $DEVICES device rows"

echo "PASS: the claim's row lock blocks a second claimant, and it answers as a replay with the first claim's ids"
