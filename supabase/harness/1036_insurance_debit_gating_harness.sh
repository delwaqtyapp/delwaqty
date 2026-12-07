#!/usr/bin/env bash
# 1036 harness: the settle's own ledger row gates its debit, and the case that proves it needs a
# second session.
#
# The pgTAP-style test next to this file (supabase/tests/1036_insurance_debit_gated_by_ledger_test.sql)
# runs on one connection and cannot show this: the hazard is a payout row that is invisible to the
# caller's snapshot and lands first. So the arms below run two real sessions.
#
#   arm 0  THE DEFECT, on the body 1036 replaces (1024's). Session A inserts this order's
#          'refund_payout' row and debits the account, and holds it uncommitted. Session B calls
#          the settle: it passes the guard (the row is not visible), passes the balance check (the
#          debit is not visible), debits, and blocks on merchant_insurance_ledger_order_kind_uidx
#          until A commits - then ON CONFLICT DO NOTHING drops its insert and it still answers
#          {"ok": true}. The merchant's balance moves twice and one ledger row exists.
#
#   arm 1  THE FIX, on 1036's body, same two sessions. B's insert blocks first; when A commits the
#          insert reports zero rows, B answers {"already": true} and does not debit. The balance
#          moves once.
#
#   arm 2  THE NEGATIVE RESULT, and it is here because it is the reason the fix is defence and not
#          a rescue: eight concurrent calls of the settle against one order, no other writer. One
#          debit, seven "already", one ledger row. The orders row lock serialises them, so the
#          defect is NOT reachable through this RPC alone.
#
#   arm 3  THE ROLLBACK ROUND TRIP. Apply the rollback, which restores 1024's body to the byte, and
#          arm 0's two sessions go red again on the restored body.
#
# Nothing is re-typed: the control body is extracted from 1024's migration and the body under test
# is the 1036 migration file itself, both read out of the tree at run time.
#
# SAFETY: the same guards as 877_lock_order_harness.sh and 439_harness.sh - the endpoint host must
# be exactly localhost / 127.0.0.1 / [::1], the production and staging project refs are refused
# anywhere in the URL, HARNESS_CONFIRM_DISPOSABLE=yes is required, and the database this run
# creates is dropped on exit.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MIG_1024="$HERE/../migrations/1024_refund_cap_is_what_is_left_of_the_invoice.sql"
MIG_1036="$HERE/../migrations/1036_insurance_debit_is_gated_by_its_own_ledger_row.sql"
MIG_ROLLBACK="$HERE/../rollback/1036_insurance_debit_is_gated_by_its_own_ledger_row_rollback.sql"
STUB="$HERE/1036_stub_schema.sql"

M='11111111-0000-0000-0000-0000000000aa'
O0='22222222-0000-0000-0000-000000000001'
O1='22222222-0000-0000-0000-000000000002'
O2='22222222-0000-0000-0000-000000000003'
O3='22222222-0000-0000-0000-000000000004'
CUST='33333333-0000-0000-0000-0000000000cc'
ADMIN='44444444-0000-0000-0000-0000000000dd'
MU='55555555-0000-0000-0000-0000000000ee'

ADMIN_URL="${1:?usage: 1036_insurance_debit_gating_harness.sh <admin-db-url>}"
fail_safety() { echo "SAFETY REFUSAL: $1" >&2; exit 1; }
fail_case()   { echo "CASE FAILURE: $1" >&2; exit 2; }

[ "${HARNESS_CONFIRM_DISPOSABLE:-}" = "yes" ] \
  || fail_safety "set HARNESS_CONFIRM_DISPOSABLE=yes to confirm a disposable database"
case "$ADMIN_URL" in
  *bttnlkmwhorjamzemwda*) fail_safety "PROD project ref detected in target URL";;
  *adcgqoccrgauqdoplsgg*) fail_safety "staging project ref detected; staging is not disposable";;
esac
case "$ADMIN_URL" in
  *\?*|*'&'*|*'#'*) fail_safety "URI query parameters and fragments are not allowed";;
esac
for V in PGHOST PGHOSTADDR PGPORT PGUSER PGDATABASE PGSERVICE PGSERVICEFILE PGPASSFILE PGOPTIONS PGCONNECT_TIMEOUT PGSSLMODE PGTARGETSESSIONATTRS; do
  unset "$V" || true
done
HOSTPORT="$(printf '%s' "$ADMIN_URL" | sed -E 's#^[a-zA-Z][a-zA-Z0-9+.-]*://([^/@]*@)?([^/]*)/.*$#\2#')"
HOST="$(printf '%s' "$HOSTPORT" | sed -E 's/^(\[[0-9a-fA-F:]+\]|[^:]+)(:[0-9]+)?$/\1/')"
case "$HOST" in
  localhost|127.0.0.1|"[::1]") ;;
  *) fail_safety "host must be exactly localhost, 127.0.0.1 or [::1]; refusing to run against this URL";;
esac
for f in "$MIG_1024" "$MIG_1036" "$MIG_ROLLBACK" "$STUB"; do
  [ -f "$f" ] || fail_safety "missing file: $f"
done

TMP="$(mktemp -d)"
NEWDB=""
cleanup() {
  [ -n "$NEWDB" ] && psql "$ADMIN_URL" -q -c "DROP DATABASE IF EXISTS $NEWDB" >/dev/null 2>&1
  rm -rf "$TMP"
}
trap cleanup EXIT

NEWDB="h1036_$$"
psql "$ADMIN_URL" -q -v ON_ERROR_STOP=1 -c "CREATE DATABASE $NEWDB" >/dev/null 2>&1 \
  || fail_safety "could not create a throwaway database (is the target reachable and disposable?)"
DBURL="${ADMIN_URL%/*}/$NEWDB"

q() { psql "$DBURL" -q -tA -v ON_ERROR_STOP=1 -c "$1"; }
qfile() { psql "$DBURL" -q -v ON_ERROR_STOP=1 -f "$1"; }

# body_of <file> <function-name>: the CREATE OR REPLACE FUNCTION block, exactly as the tree ships it.
body_of() {
  python3 - "$1" "$2" <<'PY'
import re, sys
path, name = sys.argv[1], sys.argv[2]
s = open(path, encoding='utf-8').read()
i = s.find('CREATE OR REPLACE FUNCTION public.%s(' % name)
if i < 0:
    sys.exit('missing %s in %s' % (name, path))
m = re.search(r'\$([A-Za-z_]*)\$', s[i:])
tag = m.group(0)
j = s.find(tag, i + m.end())
while j != -1:
    k = j + len(tag)
    if re.match(r'\s*;', s[k:k+10]):
        sys.stdout.write(s[i:k+1] + '\n')
        break
    j = s.find(tag, k)
else:
    sys.exit('unterminated %s in %s' % (name, path))
PY
}

SETTLE='admin_settle_customer_refund_from_merchant_insurance'

fixture() {
  q "INSERT INTO public.users(id,email) VALUES
       ('$ADMIN','admin@example.invalid'),('$CUST','cust@example.invalid'),('$MU','mu@example.invalid')
     ON CONFLICT (id) DO NOTHING" >/dev/null
  q "INSERT INTO public.merchants(id,owner_user_id,name,status,is_open,delivery_fee)
       VALUES ('$M','$MU','harness shop','active',true,0) ON CONFLICT (id) DO NOTHING" >/dev/null
  q "INSERT INTO public.merchant_insurance_accounts(merchant_id,balance)
       VALUES ('$M',1000) ON CONFLICT (merchant_id) DO UPDATE SET balance = 1000" >/dev/null
  # one order per arm: the ledger is append-only by trigger (749), so a case cannot reset an
  # earlier arm's payout row away - each arm gets its own invoice instead of deleting history.
  q "INSERT INTO public.orders(id,user_id,merchant_id,status,payment_status,subtotal,total_amount)
       VALUES ('$O0','$CUST','$M','delivered','paid',100,100),
              ('$O1','$CUST','$M','delivered','paid',100,100),
              ('$O2','$CUST','$M','delivered','paid',100,100),
              ('$O3','$CUST','$M','delivered','paid',100,100) ON CONFLICT (id) DO NOTHING" >/dev/null
}

reset_case() {
  q "UPDATE public.merchant_insurance_accounts SET balance = 1000 WHERE merchant_id = '$M'" >/dev/null
  q "UPDATE public.orders SET payment_status = 'paid' WHERE id = '$1'" >/dev/null
}

balance() { q "SELECT balance FROM public.merchant_insurance_accounts WHERE merchant_id = '$M'"; }
rows()    { q "SELECT count(*) FROM public.merchant_insurance_ledger WHERE order_id = '$1' AND kind = 'refund_payout'"; }

# case_b <order> <label>: two sessions. A writes the payout row and debits, uncommitted; B calls
# the settle.
case_b() {
  local o="$1" label="$2" out
  reset_case "$o"

  psql "$DBURL" -q -v ON_ERROR_STOP=1 >"$TMP/a.log" 2>&1 <<SQL &
BEGIN;
INSERT INTO public.merchant_insurance_ledger (merchant_id, kind, order_id, amount, balance_after, reason, actor_id)
VALUES ('$M','refund_payout','$o',-100.00,900.00,'payout row from a writer that does not hold the order lock',NULL);
UPDATE public.merchant_insurance_accounts SET balance = balance - 100.00 WHERE merchant_id = '$M';
SELECT pg_sleep(3);
COMMIT;
SQL
  local a_pid=$!
  sleep 1
  out="$(psql "$DBURL" -q -tA -v ON_ERROR_STOP=1 -c "
    SET statement_timeout = '20s';
    SET request.jwt.claim.sub = '$ADMIN';
    SELECT public.$SETTLE('$o', 100, 'customer refund');" 2>&1 | tail -1)"
  wait "$a_pid"
  printf '%s\n' "  $label"
  printf '%s\n' "    settle answered: $out"
  printf '%s\n' "    merchant balance: $(balance) (started at 1000.00)"
  printf '%s\n' "    payout rows for the order: $(rows "$o")"
  BAL="$(balance)"; ROWS="$(rows "$o")"; ANSWER="$out"
}

apply_control() {
  # 1024's own body set: the bound the settle reads, then the settle body 1036 replaces.
  body_of "$MIG_1024" refundable_remaining > "$TMP/bound.sql"
  qfile "$TMP/bound.sql" >/dev/null
  body_of "$MIG_1024" "$SETTLE" > "$TMP/control.sql"
  qfile "$TMP/control.sql" >/dev/null
}

apply_fix() {
  qfile "$MIG_1036" >/dev/null || fail_case "1036 did not apply"
}

qfile "$STUB" >/dev/null || fail_safety "stub schema did not apply"
fixture

echo "== arm 0: the defect on 1024's body (the body 1036 replaces)"
apply_control
case_b "$O0" "two sessions, one order"
[ "$BAL" = "800.00" ] || fail_case "arm 0 expected the balance at 800.00 (two debits), got $BAL"
[ "$ROWS" = "1" ]      || fail_case "arm 0 expected exactly one payout row, got $ROWS"
case "$ANSWER" in
  *'"ok": true'*) ;;
  *) fail_case "arm 0 expected the settle to answer ok (the dropped insert is silent), got: $ANSWER";;
esac

echo
echo "== arm 1: the fix on 1036's body"
apply_fix
case_b "$O1" "two sessions, one order"
[ "$BAL" = "900.00" ] || fail_case "arm 1 expected the balance at 900.00 (one debit), got $BAL"
[ "$ROWS" = "1" ]     || fail_case "arm 1 expected exactly one payout row, got $ROWS"
case "$ANSWER" in
  *'"already": true'*) ;;
  *) fail_case "arm 1 expected the settle to answer already, got: $ANSWER";;
esac

echo
echo "== arm 2: the negative result - eight concurrent calls, no other writer"
reset_case "$O2"
for i in $(seq 1 8); do
  psql "$DBURL" -q -tA -v ON_ERROR_STOP=1 -c "
    SET statement_timeout = '20s';
    SET request.jwt.claim.sub = '$ADMIN';
    SELECT public.$SETTLE('$O2', 100, 'customer refund');" >"$TMP/p$i.out" 2>&1 &
done
wait
echo "    merchant balance: $(balance) (started at 1000.00)"
echo "    payout rows for the order: $(rows "$O2")"
OK_COUNT="$(cat "$TMP"/p*.out | grep -c '"ok": true, "refunded"' || true)"
ALREADY_COUNT="$(cat "$TMP"/p*.out | grep -c '"already": true' || true)"
echo "    answers: $OK_COUNT ok, $ALREADY_COUNT already"
[ "$(balance)" = "900.00" ] || fail_case "arm 2 expected one debit, balance 900.00, got $(balance)"
[ "$(rows "$O2")" = "1" ]   || fail_case "arm 2 expected one payout row, got $(rows "$O2")"
[ "$OK_COUNT" = "1" ] || fail_case "arm 2 expected exactly one call to debit, got $OK_COUNT"
[ "$ALREADY_COUNT" = "7" ] || fail_case "arm 2 expected seven 'already' answers, got $ALREADY_COUNT"

echo
echo "== arm 3: the rollback restores 1024's body and arm 0 goes red again"
qfile "$MIG_ROLLBACK" >/dev/null || fail_case "the rollback did not apply"
PIN="$(q "SELECT md5(prosrc)||' / '||length(prosrc) FROM pg_proc WHERE proname = '$SETTLE'")"
echo "    restored body: $PIN"
[ "$PIN" = "2c5fb0d4d39842d4d82f69a840048304 / 6254" ] || fail_case "the rollback did not restore 1024's body to the byte: $PIN"
case_b "$O3" "two sessions, one order, after the rollback"
[ "$BAL" = "800.00" ] || fail_case "arm 3 expected the defect back (balance 800.00), got $BAL"
[ "$ROWS" = "1" ]     || fail_case "arm 3 expected one payout row, got $ROWS"

echo
echo "PASS: 1036 gates the debit on its own ledger row, the RPC alone does not double debit, and the rollback reopens the defect"
