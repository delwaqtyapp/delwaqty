#!/usr/bin/env bash
# Guards must be RAISE, not ASSERT.
#
# plpgsql.check_asserts is a session setting. With it off, an ASSERT is skipped and the
# migration runs on past its own guard - a cap applied to a function that is not there, a
# postcheck that checks nothing. Four files in this repository state the rule in words
# (1001:52, 881:51, 985:68, 999:155); eleven files above production's ceiling used ASSERT
# anyway.
#
# Which of the eleven this harness runs, and which it does not. Cases 2-4 and 6-9 are the
# seven whose guard is the first thing the file reaches on an empty database, so the message
# it refuses with is the guard's own. The other four - 892, 906, 910 and 984 - are converted
# and have no case here: their guards sit behind objects an empty database does not have (a
# policy-pin function, a view, or a body that only exists after the file's own DDL), so the
# file stops on a missing relation before it reaches the guard and the message would be the
# server's, not the guard's. A green run here does not speak for those four.
#
# This harness proves the property the rule is about, not the text of the rule:
#
#   case 1  an ASSERT under check_asserts=off does NOT fire        (the class, demonstrated)
#   case 2  900 refuses with check_asserts=off, exact message      (and creates nothing)
#   case 3  903 refuses with check_asserts=off, exact message      (and creates nothing)
#   case 4  929 refuses with check_asserts=off, exact message      (and creates nothing)
#   case 5  900 refuses with check_asserts=on, the SAME message    (the control)
#
# Case 1 is the red arm: it shows that the defect this change removes is real, on this
# server, in this run. Without it the other four could be green for any reason.
#
# SAFETY: disposable databases only. The URL host must parse as localhost, 127.0.0.1 or
# ::1, or be a unix socket, and it must name exactly ONE host - a multi-host URI is refused
# because libpq tries each host in turn and the database could land on any of them; the
# production and staging project refs are refused anywhere in the URL; the connection
# environment (PGHOSTADDR, PGPORT, PGSERVICE, PGSERVICEFILE, PGPASSFILE, PGHOST, PGUSER,
# PGDATABASE, PGOPTIONS) is cleared before every connection, because any of them overrides
# the URI; HARNESS_CONFIRM_DISPOSABLE=yes is required. The database is CREATE-first with a
# random name and only a database this run created is dropped.
#
# Usage: HARNESS_CONFIRM_DISPOSABLE=yes ./guards_raise_not_assert_harness.sh "<url>" [--selfcheck]
# Exit: 0 pass, 1 safety refusal, 2 a case failed, 3 output drifted from expected.txt.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MIG_DIR="$HERE/../migrations"

refuse() { echo "REFUSED: $*" >&2; exit 1; }

[ "${HARNESS_CONFIRM_DISPOSABLE:-}" = "yes" ] || refuse "set HARNESS_CONFIRM_DISPOSABLE=yes to run this against a disposable database"

URL="${1:-}"
[ -n "$URL" ] || refuse "usage: $0 <postgres url> [--selfcheck]"
SELFCHECK="${2:-}"

case "$URL" in
  *bttnlkmwhorjamzemwda*|*adcgqoccrgauqdoplsgg*) refuse "the production or staging project ref appears in the URL" ;;
esac

# host parse: unix socket (empty host) or exactly localhost / 127.0.0.1 / [::1]
hostpart="${URL#*://}"
hostpart="${hostpart#*@}"
hostpart="${hostpart%%/*}"
hostpart="${hostpart%%\?*}"
hostport="$hostpart"
# A URI may name several hosts and libpq tries them in order: `host1,host2` passes a check that
# reads the first host only, then connects to whichever answers, and the CREATE DATABASE below
# lands on one of them. One host, or nothing, and say which was found.
case "$hostport" in
  *,*) refuse "the connection URL names more than one host ('$hostport'); libpq tries each in turn, so the database this harness creates could land on any of them. Give exactly one local host" ;;
esac
# [::1] carries colons of its own, so the two forms are parsed separately and
# anything that is neither is refused rather than guessed at: a bracketed host
# with an optional port, or a bare host with an optional port. `[::1]:5432` used
# to be left whole by a suffix strip and then refused as a bad host, which fails
# closed but makes the comment above a promise the code did not keep.
if [[ "$hostport" =~ ^(\[[0-9a-fA-F:.]+\])(:[0-9]+)?$ ]]; then
  host="${BASH_REMATCH[1]}"
elif [[ "$hostport" =~ ^([^:]*)(:[0-9]+)?$ ]]; then
  host="${BASH_REMATCH[1]}"
else
  refuse "the host part of the connection URL ('$hostport') is neither host:port nor [ipv6]:port; give exactly one local host"
fi
case "$host" in
  ""|"localhost"|"127.0.0.1"|"[::1]") : ;;
  *) refuse "host must be localhost, 127.0.0.1, ::1 or a unix socket; got '$host'" ;;
esac

# A connection option in the query string overrides the path database: `?dbname=x` makes a URL
# that names one database connect to another. This harness decides what to run against by
# rewriting the path, so a query string makes the rewrite a lie and there is no safe reading of
# it. Refused before anything connects, which is the only place the refusal is worth anything.
case "$URL" in
  *\?*) refuse "the connection URL carries a query string; a libpq option in it (dbname= above all) overrides the path database, so this harness cannot tell which database it would run against" ;;
esac

# A connection option in the ENVIRONMENT overrides the one in the URI, and PGHOSTADDR is the
# sharp one: libpq prefers it to the host in the URL, so an inherited value makes an accepted
# localhost URI connect somewhere else - and CREATE DATABASE is the statement that follows.
# PGSERVICE/PGSERVICEFILE reach a service file that names another host, and PGPASSFILE hands
# libpq a credential for whatever it reaches. This is the same family as the URI check above:
# fixing one name and leaving the mechanism is how it comes back.
scrub_env() {
  for v in PGHOST PGHOSTADDR PGPORT PGUSER PGDATABASE PGSERVICE PGSERVICEFILE PGPASSFILE PGOPTIONS; do
    unset "$v"
  done
}
scrub_env

# Every statement after the disposable database exists goes to it. $URL is for the two that
# cannot: CREATE DATABASE (nothing to connect to yet) and the DROP in cleanup (a session cannot
# drop the database it is attached to). Any other use of $URL is the defect coming back.
psql_q() { psql "$DBURL" -X -q -v ON_ERROR_STOP=1 -tAc "$1" 2>&1; }

DB="guards_harness_$$_$RANDOM"
psql "$URL" -X -q -v ON_ERROR_STOP=1 -c "CREATE DATABASE $DB" >/dev/null 2>&1 \
  || refuse "could not create the throwaway database"
# No query string can survive the check above, so the rewrite is the whole story: the path
# component is replaced and nothing else is carried over.
DBURL="${URL%/*}/$DB"
[ "$DBURL" != "$URL" ] || refuse "could not derive a database URL from '$URL'; it needs a path component naming a database"
cleanup() { scrub_env; psql "$URL" -X -q -c "DROP DATABASE IF EXISTS $DB" >/dev/null 2>&1 || true; }
trap cleanup EXIT

out=""
ok()  { out+="$1: OK"$'\n'; }
bad() { out+="$1: FAILED - $2"$'\n'; }

# case 1: the class. An ASSERT under check_asserts=off does not fire.
if psql "$DBURL" -X -q -v ON_ERROR_STOP=1 \
     -c "SET plpgsql.check_asserts = off" \
     -c "DO \$x\$ BEGIN ASSERT false, 'this must not fire'; END \$x\$;" >/dev/null 2>&1; then
  ok "case1-assert-skipped-when-off"
else
  bad "case1-assert-skipped-when-off" "the ASSERT fired with check_asserts off, so this server does not demonstrate the class"
fi

# cases 2-4: each file refuses on an empty database with check_asserts off.
run_refusal() { # <case> <file> <expected message>
  local case="$1" file="$2" msg="$3" err rc
  err=$(PGOPTIONS='-c plpgsql.check_asserts=off' psql "$DBURL" -X -q -v ON_ERROR_STOP=1 \
          -f "$MIG_DIR/$file" 2>&1); rc=$?
  if [ $rc -eq 0 ]; then bad "$case" "$file applied with check_asserts off"; return; fi
  case "$err" in
    *"$msg"*) ok "$case" ;;
    *) bad "$case" "refused, but not with the expected message: $(printf '%s' "$err" | head -2 | tr '\n' ' ')" ;;
  esac
}

run_refusal "case2-900-refuses-when-off" "900_incremental_pull_cursor_cap.sql" \
  "900: cashier_sync_pull is missing, so there is nothing to cap"
run_refusal "case3-903-refuses-when-off" "903_incremental_pull_one_snapshot.sql" \
  "903: cashier_sync_pull is missing, so there is nothing to read in one snapshot"
run_refusal "case4-929-refuses-when-off" "929_pos_customer_balances.sql" \
  "929 precondition failed: pos_customers is missing"

run_refusal "case6-898-refuses-when-off" "898_products_updated_at_trigger.sql" \
  "898: products is missing"
run_refusal "case7-999-refuses-when-off" "999_zero_value_return_records_the_goods.sql" \
  "999 needs 984: pos_returns does not exist"
run_refusal "case8-1160-refuses-when-off" "1160_locked_wallet_can_still_sell.sql" \
  "locked wallet: _trg_wallet_lock_merchant_write is missing (533 not applied)"
run_refusal "case9-1161-refuses-when-off" "1161_pull_tombstone_strictly_after_cursor.sql" \
  "pull tombstone: cashier_sync_pull(uuid,timestamptz,timestamptz,bigint) is missing - the fourth parameter is the ledger cursor and it is a bigint"

# nothing was created by any of the three
if [ "$(psql_q "SELECT to_regprocedure('public.cashier_sync_pull(uuid,timestamptz,timestamptz,bigint)') IS NULL")" = "t" ]; then
  ok "case4b-nothing-created"
else
  bad "case4b-nothing-created" "the four-argument cashier_sync_pull exists, so a refusal let DDL through"
fi

# case 5: control. Same refusal with check_asserts at its default.
err=$(psql "$DBURL" -X -q -v ON_ERROR_STOP=1 -f "$MIG_DIR/900_incremental_pull_cursor_cap.sql" 2>&1); rc=$?
if [ $rc -ne 0 ] && case "$err" in *"900: cashier_sync_pull is missing, so there is nothing to cap"*) true ;; *) false ;; esac; then
  ok "case5-900-refuses-when-on"
else
  bad "case5-900-refuses-when-on" "the same message did not come back with check_asserts on"
fi

if [ "$SELFCHECK" = "--selfcheck" ]; then
  # The precondition is a comment until something runs it: point the harness at a URL carrying
  # ?dbname= and require the refusal. The child gets no --selfcheck, so it cannot recurse.
  urlguard=$(HARNESS_CONFIRM_DISPOSABLE=yes "$0" "${URL}?dbname=definitely_not_this_database" 2>&1); urc=$?
  if [ $urc -eq 1 ] && case "$urlguard" in *"carries a query string"*) true ;; *) false ;; esac; then
    out="case0-url-with-query-refused: OK"$'\n'"$out"
  else
    out="case0-url-with-query-refused: FAILED - a URL carrying ?dbname= was not refused (rc=$urc): $(printf '%s' "$urlguard" | head -1)"$'\n'"$out"
  fi
  printf '%s' "$out"
  if diff -q <(printf '%s' "$out") "$HERE/guards_raise_not_assert_harness.expected.txt" >/dev/null; then
    echo "selfcheck: output matches expected.txt"
    exit 0
  fi
  echo "selfcheck: output drifted from expected.txt" >&2
  diff <(printf '%s' "$out") "$HERE/guards_raise_not_assert_harness.expected.txt" >&2
  exit 3
fi

case "$out" in
  *FAILED*) exit 2 ;;
esac
exit 0
