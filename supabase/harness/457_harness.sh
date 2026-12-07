#!/usr/bin/env bash
# 457 harness: refund requests, on the SHIPPED behaviour.
#
# On THROWAWAY clones of h435_template, applying the REAL 457 and then the REAL
# 1124 (twice each):
#   request side  the customer path is closed at the handoff. A delivered order
#                 is refused RETURN_AFTER_HANDOFF whether or not the QR was
#                 used, and a pre-handoff order is still refused NOT_DELIVERED.
#                 No refused call writes a refund_requests row or an audit row.
#   review side   the admin queue still works on rows created BEFORE 1124:
#                 permission gate, reject, approve credits once and marks the
#                 order refunded, partial approve keeps it paid, self-review
#                 blocked, RLS and grants unchanged.
#   RED           a copy whose handoff guard is narrowed from OR to AND (the
#                 shape of someone "tightening" it) must FAIL the suite.
#
# The acceptance case is gone on purpose. 1124 removed the customer return path
# after the handoff by owner ruling; a harness that still asserted a delivered
# order is accepted would be an instruction to the next lane to restore it.
#
# SAFETY: localhost only, prod/staging refs refused, HARNESS_CONFIRM_DISPOSABLE=yes.
# Usage: HARNESS_CONFIRM_DISPOSABLE=yes ./457_harness.sh "postgres://postgres@localhost:54322/postgres"
# Exit: 0 pass; 1 safety refusal; 2 case failed.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
MIG="$HERE/../migrations/457_refund_requests.sql"
MIG1124="$HERE/../migrations/1124_no_customer_return_after_handoff.sql"
TEMPLATE="h435_template"
ADMIN_URL="${1:?usage: 457_harness.sh <admin-db-url>}"
fail_safety() { echo "SAFETY REFUSAL: $1" >&2; exit 1; }
fail_case() { echo "CASE FAILURE: $1" >&2; exit 2; }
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
mk() { local n="zz457${1}_$(date +%s)_$RANDOM"
  psql "$ADMIN_URL" -X -q -c "CREATE DATABASE \"$n\" TEMPLATE \"$TEMPLATE\"" >/dev/null || fail_case "clone failed"
  CREATED+=("$n"); printf '%s' "$ADMIN_URL" | sed -E "s#/[a-zA-Z0-9_\"'-]+\$#/$n#"; }
OWN=00000000-0000-0000-0000-000000457a01   # platform owner (reviewer)
CUS=00000000-0000-0000-0000-000000457a02   # customer
OTH=00000000-0000-0000-0000-000000457a03   # another customer
REV=00000000-0000-0000-0000-000000457a04   # non-owner staff reviewer
O_OK=00000000-0000-0000-0000-0000004570a1  # delivered+paid, 100
O_PEND=00000000-0000-0000-0000-0000004570a2 # pending
O_UNPAID=00000000-0000-0000-0000-0000004570a3 # delivered, unpaid
O_OLD=00000000-0000-0000-0000-0000004570a4 # delivered+paid, 20 days old
O_PART=00000000-0000-0000-0000-0000004570a5 # delivered+paid, 100 (partial approve)
O_OWN=00000000-0000-0000-0000-0000004570a6 # the owner's own order (self review)
O_REJ=00000000-0000-0000-0000-0000004570a7 # reject then re-request
prep() { psql "$1" -X -q -v ON_ERROR_STOP=1 -c "
  CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS \$f\$ SELECT coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''), nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', ''))::uuid \$f\$;
  INSERT INTO auth.users(id,email) VALUES ('$OWN','o457@x.i'),('$CUS','c457@x.i'),('$OTH','t457@x.i'),('$REV','r457@x.i');
  INSERT INTO public.users(id,email,role) VALUES ('$OWN','o457@x.i','owner'),('$CUS','c457@x.i','customer'),('$OTH','t457@x.i','customer'),('$REV','r457@x.i','admin') ON CONFLICT(id) DO UPDATE SET role=EXCLUDED.role;
  INSERT INTO public.orders(id,user_id,status,payment_status,subtotal,total_amount,created_at,merchant_name) VALUES
   ('$O_OK','$CUS','delivered','paid',100,100,now(),'m'),
   ('$O_PEND','$CUS','pending','paid',100,100,now(),'m'),
   ('$O_UNPAID','$CUS','delivered','pending',100,100,now(),'m'),
   ('$O_OLD','$CUS','delivered','paid',100,100,now()-interval '20 days','m'),
   ('$O_PART','$CUS','delivered','paid',100,100,now(),'m'),
   ('$O_OWN','$OWN','delivered','paid',100,100,now(),'m'),
   ('$O_REJ','$CUS','delivered','paid',100,100,now(),'m');" || fail_case "prep failed"; }
# Rows that predate 1124. Inserted directly because 1124 is exactly what stops
# the RPC from creating them; the admin queue has to keep working on the ones
# that already exist.
seed_pre1124_rows() { psql "$1" -X -q -v ON_ERROR_STOP=1 -c "
  INSERT INTO public.refund_requests(order_id,user_id,amount,reason_code,details,status) VALUES
   ('$O_OK','$CUS',100,'missing_item','pre-1124 row','pending'),
   ('$O_REJ','$CUS',100,'quality','pre-1124 row','pending'),
   ('$O_PART','$CUS',100,'damaged','pre-1124 row','pending'),
   ('$O_OWN','$OWN',100,'other','pre-1124 row','pending');" || fail_case "pre-1124 rows failed"; }
# as URL UID SQL [role] -> prints the single result line, or 'ERR' on error
as() { local out; out=$(psql "$1" -X -At -v ON_ERROR_STOP=1 -c "select set_config('request.jwt.claims','{\"sub\":\"$2\"}',false)" -c "set role ${4:-authenticated}" -c "$3" 2>/tmp/h457.err) || { echo ERR; return 0; }; printf '%s\n' "$out" | tail -1; }
code() { as "$1" "$2" "select ($3)->>'code'"; }
val() { psql "$1" -X -At -c "$2"; }
check() { local U="$1" bad=0 r n rid
  want() { [ "$2" = "$3" ] || { echo "$1: got '$2' want '$3'"; bad=1; }; }
  # --- request_refund: closed at the handoff (1124)
  r=$(code "$U" $OTH "public.request_refund('$O_OK','missing_item')"); want "other user's order" "$r" NOT_FOUND
  r=$(code "$U" $CUS "public.request_refund('$O_PEND','late')"); want "pre-handoff keeps its reason" "$r" NOT_DELIVERED
  r=$(code "$U" $CUS "public.request_refund('$O_UNPAID','late')"); want "delivered unpaid" "$r" RETURN_AFTER_HANDOFF
  r=$(code "$U" $CUS "public.request_refund('$O_OLD','late')"); want "delivered out of window" "$r" RETURN_AFTER_HANDOFF
  r=$(code "$U" $CUS "public.request_refund('$O_OK','bogus')"); want "bad reason" "$r" INVALID_REASON
  r=$(code "$U" $CUS "public.request_refund('$O_OK','late',null,150)"); want "amount over total" "$r" RETURN_AFTER_HANDOFF
  r=$(code "$U" $CUS "public.request_refund('$O_OK','late',null,0)"); want "zero amount" "$r" RETURN_AFTER_HANDOFF
  r=$(as "$U" "" "select (public.request_refund('$O_OK','late'))->>'code'" anon); [ "$r" = ERR ] || { echo "anon can execute request_refund"; bad=1; }
  r=$(code "$U" $CUS "public.request_refund('$O_OK','missing_item','one item missing')"); want "delivered with QR" "$r" RETURN_AFTER_HANDOFF
  r=$(code "$U" $CUS "public.request_refund('$O_OK','late')"); want "delivered, second attempt" "$r" RETURN_AFTER_HANDOFF
  n=$(val "$U" "select count(*) from public.refund_requests where order_id='$O_OK'"); want "no row written by refusals" "$n" 1
  n=$(val "$U" "select count(*) from public.audit_log where action='REFUND_REQUESTED'"); want "no audit row by refusals" "$n" 0
  # --- RLS and grants
  r=$(as "$U" $CUS "insert into public.refund_requests(order_id,user_id,amount,reason_code) values ('$O_PEND','$CUS',1,'late')"); [ "$r" = ERR ] || { echo "direct insert allowed"; bad=1; }
  rid=$(val "$U" "select id from public.refund_requests where order_id='$O_OK'")
  r=$(as "$U" $CUS "update public.refund_requests set status='approved' where id='$rid'"); [ "$r" = ERR ] || { echo "direct update allowed"; bad=1; }
  r=$(as "$U" $CUS "delete from public.refund_requests where id='$rid'"); [ "$r" = ERR ] || { echo "direct delete allowed"; bad=1; }
  r=$(as "$U" "" "select count(*) from public.refund_requests" anon); [ "$r" = ERR ] || { echo "anon select allowed"; bad=1; }
  n=$(as "$U" $CUS "select count(*) from public.refund_requests"); want "customer sees own" "$n" 3
  n=$(as "$U" $OTH "select count(*) from public.refund_requests"); want "other customer sees none" "$n" 0
  n=$(as "$U" $OWN "select count(*) from public.refund_requests"); want "reviewer sees all" "$n" 4
  # --- permission gate
  r=$(code "$U" $CUS "public.admin_review_refund('$rid',true)"); want "customer review" "$r" FORBIDDEN
  r=$(code "$U" $OTH "public.admin_review_refund('$rid',true)"); want "other customer review" "$r" FORBIDDEN
  r=$(code "$U" $CUS "public.admin_list_refund_requests()"); want "customer list" "$r" FORBIDDEN
  r=$(code "$U" $OWN "public.admin_list_refund_requests()"); want "owner list" "$r" OK
  n=$(as "$U" $OWN "select jsonb_array_length((public.admin_list_refund_requests())->'requests')"); want "list content" "$n" 4
  # --- non-owner staff: no permission -> forbidden; granted -> allowed; revoked -> forbidden
  r=$(code "$U" $REV "public.admin_list_refund_requests()"); want "staff without permission" "$r" FORBIDDEN
  psql "$U" -X -q -c "insert into public.financial_permissions(user_id,permission,granted_by) values ('$REV','review_refund','$OWN')" 2>/tmp/h457.err || { echo "review_refund not grantable (CHECK)"; bad=1; }
  r=$(code "$U" $REV "public.admin_list_refund_requests()"); want "staff with permission" "$r" OK
  psql "$U" -X -q -c "update public.financial_permissions set revoked_at=now() where user_id='$REV'" 2>/dev/null
  r=$(code "$U" $REV "public.admin_list_refund_requests()"); want "staff revoked" "$r" FORBIDDEN
  n=$(val "$U" "select confdeltype from pg_constraint where conrelid='public.refund_requests'::regclass and contype='f' and confrelid='public.orders'::regclass"); want "order FK is RESTRICT" "$n" r
  # --- reject path on a pre-1124 row; the customer cannot ask again
  local rj; rj=$(val "$U" "select id from public.refund_requests where order_id='$O_REJ'")
  r=$(code "$U" $OWN "public.admin_review_refund('$rj',false)"); want "reject w/o note" "$r" NOTE_REQUIRED
  r=$(code "$U" $OWN "public.admin_review_refund('$rj',false,'not eligible')"); want "reject" "$r" OK
  r=$(code "$U" $OWN "public.admin_review_refund('$rj',true)"); want "review twice" "$r" INVALID_STATUS
  n=$(val "$U" "select count(*) from public.wallet_transactions where reference_id='$rj'"); want "reject no credit" "$n" 0
  r=$(code "$U" $CUS "public.request_refund('$O_REJ','quality')"); want "no re-request after reject" "$r" RETURN_AFTER_HANDOFF
  # --- approve full: credit once, order refunded, audited
  r=$(code "$U" $OWN "public.admin_review_refund('$rid',true,'ok')"); want "approve" "$r" OK
  n=$(val "$U" "select balance from public.wallets where user_id='$CUS'"); want "wallet credited 100" "${n%.*}" 100
  n=$(val "$U" "select count(*) from public.wallet_transactions where reference_id='$rid' and amount=100 and reference_type='refund_request'"); want "ledger row" "$n" 1
  n=$(val "$U" "select payment_status from public.orders where id='$O_OK'"); want "order refunded" "$n" refunded
  r=$(code "$U" $OWN "public.admin_review_refund('$rid',true)"); want "approve twice" "$r" INVALID_STATUS
  n=$(val "$U" "select balance from public.wallets where user_id='$CUS'"); want "no double credit" "${n%.*}" 100
  n=$(val "$U" "select count(*) from public.audit_log where action in ('REFUND_APPROVED','REFUND_REJECTED')"); want "review audited" "$n" 2
  r=$(code "$U" $CUS "public.request_refund('$O_OK','late')"); want "refunded order not re-requestable" "$r" RETURN_AFTER_HANDOFF
  # --- partial approve keeps order paid
  local pr; pr=$(val "$U" "select id from public.refund_requests where order_id='$O_PART'")
  r=$(code "$U" $OWN "public.admin_review_refund('$pr',true,null,150)"); want "approve over total" "$r" INVALID_AMOUNT
  r=$(code "$U" $OWN "public.admin_review_refund('$pr',true,null,30)"); want "approve 30" "$r" OK
  n=$(val "$U" "select payment_status from public.orders where id='$O_PART'"); want "partial stays paid" "$n" paid
  n=$(val "$U" "select balance from public.wallets where user_id='$CUS'"); want "wallet 130" "${n%.*}" 130
  # --- self review blocked
  local sr; sr=$(val "$U" "select id from public.refund_requests where order_id='$O_OWN'")
  r=$(code "$U" $OWN "public.admin_review_refund('$sr',true)"); want "self review" "$r" SELF_REVIEW_NOT_ALLOWED
  return $bad; }
apply_sql() { psql "$1" -X -q -v ON_ERROR_STOP=1 -f "$2" >/dev/null 2>&1; }
echo "== GREEN: real 457 then real 1124"
G="$(mk g)"; prep "$G"
apply_sql "$G" "$MIG" || fail_case "457 apply failed"
apply_sql "$G" "$MIG" || fail_case "457 re-apply failed"
apply_sql "$G" "$MIG1124" || fail_case "1124 apply failed"
apply_sql "$G" "$MIG1124" || fail_case "1124 re-apply failed"
seed_pre1124_rows "$G"
check "$G" || fail_case "green assertions failed"
echo "green OK: handoff closes the customer path (with and without the QR, unpaid, out of window) and writes nothing; pre-handoff still NOT_DELIVERED; admin queue still reviews pre-1124 rows - permission gate, reject, approve once, partial, self-review, RLS, grants; both migrations re-apply clean"
echo "== RED: guard narrowed from OR to AND must fail"
BROKEN=$(mktemp)
python3 - "$MIG1124" "$BROKEN" <<'PY'
import sys
src, dst = sys.argv[1], sys.argv[2]
s = open(src).read()
old = "IF v_order.delivery_code_used_at IS NOT NULL OR v_order.status = 'delivered' THEN"
new = "IF v_order.delivery_code_used_at IS NOT NULL AND v_order.status = 'delivered' THEN"
assert s.count(old) == 1, "guard anchor not found exactly once"
open(dst, "w").write(s.replace(old, new))
PY
Rd="$(mk r)"; prep "$Rd"
apply_sql "$Rd" "$MIG" || fail_case "457 apply failed (red)"
apply_sql "$Rd" "$BROKEN" || fail_case "broken 1124 apply failed"
if check "$Rd" >/tmp/h457.red 2>&1; then rm -f "$BROKEN"; fail_case "red run passed (assertions are not effective)"; fi
rm -f "$BROKEN"; echo "red OK, failed as required: $(tr '\n' ';' </tmp/h457.red)"
echo "ALL PASS"
