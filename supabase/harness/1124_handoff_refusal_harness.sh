#!/usr/bin/env bash
# 1124 harness: the customer return path closes at the handoff.
#
# ARMS
#   RED        the body shipped in 457 (today's) ACCEPTS a request on a delivered
#              order. That acceptance is the defect the ruling removes.
#   GREEN      with 1124 applied: refused RETURN_AFTER_HANDOFF whether the QR was
#              used or only the status says delivered, including the order whose
#              QR is used while the status has not caught up yet; a pre-handoff
#              order still refused NOT_DELIVERED, the same code as today; and no
#              refund_requests row written by any refused call.
#   ROLLBACK   applying supabase/rollback/1124_... puts the 457 body back and the
#              red case returns, so the refusal is the guard and not the schema.
#
# SAFETY: localhost only, throwaway databases named zz1124_*, prod/staging
# project refs refused, PG* environment unset. Nothing here touches a real
# database.
#
# Usage: HARNESS_CONFIRM_DISPOSABLE=yes ./1124_handoff_refusal_harness.sh "postgres://postgres@localhost:5432/postgres"
# Exit: 0 pass; 1 safety refusal; 2 case failed.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
MIG="$HERE/../migrations/1124_no_customer_return_after_handoff.sql"
ROLL="$HERE/../rollback/1124_no_customer_return_after_handoff_rollback.sql"
STUB="$HERE/1124_stub_schema.sql"
SRC457="$HERE/../migrations/457_refund_requests.sql"
ADMIN_URL="${1:?usage: 1124_handoff_refusal_harness.sh <admin-db-url>}"
fail_safety() { echo "SAFETY REFUSAL: $1" >&2; exit 1; }
fail_case()   { echo "CASE FAILURE: $1" >&2; exit 2; }
bad=0

[ "${HARNESS_CONFIRM_DISPOSABLE:-}" = "yes" ] || fail_safety "set HARNESS_CONFIRM_DISPOSABLE=yes"
case "$ADMIN_URL" in
  *bttnlkmwhorjamzemwda*) fail_safety "PROD project ref detected";;
  *adcgqoccrgauqdoplsgg*) fail_safety "staging project ref detected";;
  *\?*|*'&'*|*'#'*) fail_safety "URI query parameters and fragments are not allowed";;
esac
for V in PGHOST PGHOSTADDR PGPORT PGUSER PGDATABASE PGSERVICE PGSERVICEFILE PGPASSFILE PGOPTIONS PGCONNECT_TIMEOUT PGSSLMODE PGTARGETSESSIONATTRS; do unset "$V" || true; done
HOSTPORT="$(printf '%s' "$ADMIN_URL" | sed -E 's#^[a-zA-Z][a-zA-Z0-9+.-]*://([^/@]*@)?([^/]*)/.*$#\2#')"
HOST="$(printf '%s' "$HOSTPORT" | sed -E 's/^(\[[0-9a-fA-F:]+\]|[^:]+)(:[0-9]+)?$/\1/')"
case "$HOST" in localhost|127.0.0.1|"[::1]") ;; *) fail_safety "host must be localhost, got: $HOST";; esac

CREATED=()
cleanup() { for db in "${CREATED[@]:-}"; do [ -n "$db" ] && psql "$ADMIN_URL" -X -q -c "DROP DATABASE IF EXISTS \"$db\"" >/dev/null 2>&1 || true; done; }
trap cleanup EXIT

mk() { local n="zz1124_${1}_$(date +%s)_$RANDOM"
  psql "$ADMIN_URL" -X -q -c "CREATE DATABASE \"$n\"" >/dev/null || fail_case "could not create $n"
  CREATED+=("$n"); printf '%s' "$ADMIN_URL" | sed -E "s#/[a-zA-Z0-9_\"'-]+\$#/$n#"; }

CUS=00000000-0000-0000-0000-00001124a001   # the customer who owns every order below
OTH=00000000-0000-0000-0000-00001124a002   # a different customer
O_QR=00000000-0000-0000-0000-0000112400a1     # delivered + paid, QR used
O_DELIV=00000000-0000-0000-0000-0000112400a2  # delivered + paid, no QR
O_PRE=00000000-0000-0000-0000-0000112400a3    # delivering + paid, no QR (pre-handoff)
O_QRPRE=00000000-0000-0000-0000-0000112400a4  # delivering + paid, QR used, status not flipped
O_UNPAID=00000000-0000-0000-0000-0000112400a5 # delivered + unpaid

# The 457 body, extracted from the shipped file rather than retyped.
extract457() { awk '/^CREATE OR REPLACE FUNCTION public\.request_refund\(/{f=1} f{print} f&&/^END \$\$;/{exit}' "$SRC457"; }

# build <url>: stub schema, then a body, then 457's grants.
build() { local url="$1" body="$2"
  psql "$url" -X -q -v ON_ERROR_STOP=1 -f "$STUB" >/dev/null || fail_case "stub schema failed"
  if [ "$body" = "457" ]; then extract457 > /tmp/zz1124_body.sql; else cp "$body" /tmp/zz1124_body.sql; fi
  psql "$url" -X -q -v ON_ERROR_STOP=1 -f /tmp/zz1124_body.sql >/dev/null || fail_case "body failed ($body)"
  psql "$url" -X -q -v ON_ERROR_STOP=1 -c "
    REVOKE ALL ON FUNCTION public.request_refund(uuid,text,text,numeric) FROM PUBLIC, anon;
    GRANT EXECUTE ON FUNCTION public.request_refund(uuid,text,text,numeric) TO authenticated;
    INSERT INTO public.orders (id,user_id,status,payment_status,total_amount,delivery_code,delivery_code_used_at) VALUES
      ('$O_QR','$CUS','delivered','paid',100,'4821',now()),
      ('$O_DELIV','$CUS','delivered','paid',100,'7710',NULL),
      ('$O_PRE','$CUS','delivering','paid',100,'3305',NULL),
      ('$O_QRPRE','$CUS','delivering','paid',100,'9911',now()),
      ('$O_UNPAID','$CUS','delivered','unpaid',100,'1180',now());
  " >/dev/null || fail_case "fixtures failed"
}

# code <url> <order> <caller> -> the RPC's code, or OK when it accepted.
# Three -c flags, not one: psql -c with several statements prints only the last
# result, and an empty answer here would read as a pass.
code() { local url="$1" o="$2" who="$3"
  psql "$url" -X -tA -q -v ON_ERROR_STOP=1 \
    -c "SET ROLE authenticated" \
    -c "SELECT set_config('request.jwt.claim.sub','$who',false)" \
    -c "SELECT coalesce((public.request_refund('$o','late'))->>'code','OK')" 2>/dev/null \
    | tail -1 | tr -d '[:space:]'
}
want() { local label="$1" got="$2" exp="$3"
  if [ "$got" = "$exp" ]; then printf '  ok   %-46s %s\n' "$label" "$got"
  else printf '  FAIL %-46s got %s want %s\n' "$label" "${got:-<empty>}" "$exp"; bad=1; fi; }

rows() { psql "$1" -X -tA -q -c 'SELECT count(*) FROM public.refund_requests'; }

echo "== arm 1: RED on the 457 body (today's) =="
U=$(mk red); build "$U" 457
want "delivered, QR used"            "$(code "$U" "$O_QR"    "$CUS")" OK
want "delivered, no QR"              "$(code "$U" "$O_DELIV" "$CUS")" OK
want "pre-handoff"                   "$(code "$U" "$O_PRE"   "$CUS")" NOT_DELIVERED
want "QR used, status not flipped"   "$(code "$U" "$O_QRPRE" "$CUS")" NOT_DELIVERED
echo "  rows written by the 457 body: $(rows "$U") (two accepted requests)"

echo "== arm 2: GREEN on 1124 =="
G=$(mk green); build "$G" "$MIG"
want "delivered, QR used"            "$(code "$G" "$O_QR"    "$CUS")" RETURN_AFTER_HANDOFF
want "delivered, no QR"              "$(code "$G" "$O_DELIV" "$CUS")" RETURN_AFTER_HANDOFF
want "QR used, status not flipped"   "$(code "$G" "$O_QRPRE" "$CUS")" RETURN_AFTER_HANDOFF
want "delivered, unpaid"             "$(code "$G" "$O_UNPAID" "$CUS")" RETURN_AFTER_HANDOFF
want "pre-handoff (unchanged reason)" "$(code "$G" "$O_PRE"  "$CUS")" NOT_DELIVERED
want "another customer's order"      "$(code "$G" "$O_QR"    "$OTH")" NOT_FOUND
want "rows written by refused calls" "$(rows "$G")" 0
r=$(psql "$G" -X -tA -q -c "SELECT count(*) FROM public.audit_log WHERE action='REFUND_REQUESTED'")
want "audit rows for REFUND_REQUESTED" "$r" 0
r=$(psql "$G" -X -tA -q -c "BEGIN; SET LOCAL ROLE anon; SELECT count(*) FROM public.request_refund('$O_QR','late'); COMMIT;" 2>&1 | grep -c 'permission denied')
want "anon cannot execute" "$([ "$r" -ge 1 ] && echo denied || echo allowed)" denied

echo "== arm 3: ROLLBACK restores the 457 body =="
R=$(mk rollback); build "$R" "$MIG"
psql "$R" -X -q -v ON_ERROR_STOP=1 -f "$ROLL" >/dev/null || fail_case "rollback failed"
want "delivered, QR used, after rollback" "$(code "$R" "$O_QR" "$CUS")" OK
want "pre-handoff, after rollback"        "$(code "$R" "$O_PRE" "$CUS")" NOT_DELIVERED

if [ "$bad" -ne 0 ]; then echo "RESULT: FAIL"; exit 2; fi
echo "RESULT: PASS - the handoff guard is what refuses the return, and only it"
