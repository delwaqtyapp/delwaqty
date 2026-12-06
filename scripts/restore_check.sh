#!/usr/bin/env bash
# restore_check.sh - prove a dump is a backup by restoring it and checking what came back.
#
# Run it the same way locally and in CI, so the checks cannot drift:
#
#   ./restore_check.sh --dump prod_20261207T011700Z.dump \
#       --sha256 prod_20261207T011700Z.dump.sha256 \
#       --pg-url "postgresql://postgres@localhost:5432/postgres" \
#       --compare-url "$SUPABASE_DB_URL" \
#       --runbook /downloads/delwaqty-migration-run-book.md
#
# What it does:
#   1. verifies the dump's sha256 if a .sha256 is given or sits next to it
#   2. decrypts if the file is .age or .gpg (passphrase from the environment)
#   3. restores it into a fresh throwaway database on --pg-url
#   4. measures three things: object fingerprint, money-table row counts, registry state
#   5. compares them against a live read-only source (--compare-url) or a recorded
#      expectation file (--expect), and prints PASS / STALE / FAIL per check
#   6. appends one dated line to the run book
#
# What a mismatch means:
#   restored > source      FAIL. The dump holds rows or objects the source does not.
#                          That is not a stale dump, it is a wrong one.
#   restored < source      STALE. The source moved after the dump was taken. Normal
#                          for a nightly dump that predates today's migrations.
#   object missing         FAIL. A table or function that exists in both should be
#                          there; its absence means the restore did not complete.
#
# Exit: 0 all checks PASS or STALE, 1 any FAIL or an error in the mechanics.
#
# Not covered by a logical dump of schema: Storage objects, cron jobs, realtime
# publications, and the auth service's own configuration. Those are re-created
# from the platform, not from this file.

set -uo pipefail

PG_BIN="${PG_BIN:-}"
PGBIN() { if [ -n "$PG_BIN" ]; then echo "$PG_BIN/$1"; else command -v "$1" || echo "$1"; fi; }
PSQL=$(PGBIN psql); PGRESTORE=$(PGBIN pg_restore)

DUMP=""; SHA=""; PGURL=""; COMPARE=""; EXPECT=""; RUNBOOK=""; KEEP=0
REQUIRE_CMP=0; DIAG=""
DBNAME=""; ROLES="anon authenticated service_role authenticator supabase_admin dashboard_user"
MONEY="orders driver_earnings direct_handoffs delivery_handoff_challenges delivery_incidents \
wallets wallet_transactions merchant_commission_ledger merchant_commission_topups \
merchant_wallet_changes platform_settlements platform_commissions payment_transactions \
pos_debt_ledger topup_requests order_payments merchant_commission_accounts"

die() { echo "restore_check: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --dump) DUMP="$2"; shift 2;;
    --sha256) SHA="$2"; shift 2;;
    --pg-url) PGURL="$2"; shift 2;;
    --compare-url) COMPARE="$2"; shift 2;;
    --expect) EXPECT="$2"; shift 2;;
    --runbook) RUNBOOK="$2"; shift 2;;
    --roles) ROLES="$2"; shift 2;;
    --money-tables) MONEY="$2"; shift 2;;
    --auth-stub) AUTH_STUB="$2"; shift 2;;
    --auth-stub-rows) AUTH_STUB_ROWS="$2"; shift 2;;
    --require-comparison) REQUIRE_CMP=1; shift;;
    --diag-dir) DIAG="$2"; shift 2;;
    --keep) KEEP=1; shift;;
    -h|--help) sed -n '2,40p' "$0"; exit 0;;
    *) die "unknown argument: $1";;
  esac
done

[ -n "$DUMP" ] || die "--dump is required"
[ -f "$DUMP" ] || die "no such dump: $DUMP"
AUTH_STUB="${AUTH_STUB:-}"; AUTH_STUB_ROWS="${AUTH_STUB_ROWS:-}"

[ -n "$PGURL" ] || die "--pg-url is required (the throwaway cluster to restore into)"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/restorecheck.XXXXXX")
chmod 700 "$WORK"
PLAIN="$WORK/restored.dump"
DIAG="${DIAG:-${TMPDIR:-/tmp}/restorecheck-diag-$STAMP}"
# The logs are the only record of why a restore failed, and they sit next to the
# plaintext dump. Copy the text out before the directory goes; never the dump.
cleanup() {
  rc=$?
  if [ "$rc" != 0 ] || [ "$KEEP" = 1 ]; then
    mkdir -p "$DIAG" 2>/dev/null && chmod 700 "$DIAG" 2>/dev/null
    for f in "$WORK"/*.log "$WORK"/*.txt; do
      [ -f "$f" ] && cp -f "$f" "$DIAG"/ 2>/dev/null
    done
    echo "restore_check: diagnostics kept in $DIAG" >&2
  fi
  rm -rf "$WORK"
  exit $rc
}
trap cleanup EXIT

# ---- 1. integrity of the artifact -------------------------------------------
SUMSTATE="not checked"
if [ -z "$SHA" ] && [ -f "$DUMP.sha256" ]; then SHA="$DUMP.sha256"; fi
if [ -n "$SHA" ]; then
  [ -f "$SHA" ] || die "sha256 file not found: $SHA"
  want=$(awk '{print $1}' "$SHA" | head -1)
  got=$(sha256sum "$DUMP" | awk '{print $1}')
  [ "$want" = "$got" ] || die "sha256 mismatch: file $got, recorded $want"
  SUMSTATE="sha256 ok"
fi

# ---- 2. decrypt --------------------------------------------------------------
case "$DUMP" in
  *.age)
    command -v age >/dev/null || die "dump is .age but age is not installed"
    [ -n "${AGE_IDENTITY:-}" ] || die "set AGE_IDENTITY to the age identity file"
    age -d -i "$AGE_IDENTITY" -o "$PLAIN" "$DUMP" || die "age could not decrypt $DUMP"
    ;;
  *.gpg|*.asc)
    command -v gpg >/dev/null || die "dump is gpg-encrypted but gpg is not installed"
    [ -n "${BACKUP_PASSPHRASE:-}" ] || die "set BACKUP_PASSPHRASE to decrypt $DUMP"
    printf '%s' "$BACKUP_PASSPHRASE" | gpg --batch --yes --quiet --passphrase-fd 0 \
      --output "$PLAIN" --decrypt "$DUMP" || die "gpg could not decrypt $DUMP"
    ;;
  *) cp "$DUMP" "$PLAIN" ;;
esac

$PGRESTORE --list "$PLAIN" > "$WORK/toc.txt" 2>"$WORK/toc.err" \
  || die "not a readable archive: $(head -2 "$WORK/toc.err")"
TOC_ENTRIES=$(grep -c ';' "$WORK/toc.txt")

# ---- 3. throwaway database ---------------------------------------------------
if [ -n "${DBNAME:-}" ]; then DBNAME_SET=1; else DBNAME="restorecheck_$STAMP"; fi
admin() { $PSQL "$PGURL" -Atq -v ON_ERROR_STOP=1 -c "$1"; }
if [ -n "${DBNAME_SET:-}" ] && [ "$(admin "SELECT count(*) FROM pg_database WHERE datname='$DBNAME'")" != "0" ]; then
  die "database $DBNAME already exists on the target cluster and was named by the caller; refusing to drop a database this run did not create"
fi
admin "DROP DATABASE IF EXISTS \"$DBNAME\"" >/dev/null 2>&1
admin "CREATE DATABASE \"$DBNAME\"" >/dev/null || die "could not create $DBNAME on the target cluster"

# ?sslmode=require and friends are part of how the target is reached; dropping
# them silently turns a TLS connection into a plaintext one.
URL_QS=""
case "$PGURL" in *\?*) URL_QS="?${PGURL#*\?}";; esac
base="${PGURL%%\?*}"; base="${base%/*}"
TARGET="$base/$DBNAME$URL_QS"
q() { $PSQL "$TARGET" -Atq -c "$1" 2>/dev/null; }

# Roles the dump's ACLs name. Missing roles make pg_restore fail on privileges
# rather than on data, which would look like a broken dump when it is a bare target.
for r in $ROLES; do
  if [ "$(admin "SELECT count(*) FROM pg_roles WHERE rolname='$r'")" = "0" ]; then
    admin "CREATE ROLE \"$r\" NOLOGIN" >/dev/null 2>&1 || true
  fi
done

# ---- 4. restore --------------------------------------------------------------
# THREE PHASES, NOT ONE PASS. This is the order-critical part of the whole script.
#
# public holds 14 foreign keys into auth.users. pg_restore creates them in the post-data
# phase and validates them against rows already present, so the auth stub rows have to
# land after --section=data and before --section=post-data. A single
# `pg_restore --single-transaction` creates those constraints too early and fails with 14
# foreign-key violations that look like a broken dump. They are not. Do not collapse this
# back into one call, and do not "fix" it by dropping the constraints.
#
#   a. auth_stub.sql        schema auth, auth.uid(), auth.role(), auth.users,
#                           auth.sessions, auth.refresh_tokens   (before pre-data)
#   b. --section=pre-data   tables, types, functions (no constraints yet)
#   c. --section=data       rows
#   d. auth_stub_rows.sql   the stub users, built from public.users
#   e. --section=post-data  indexes, foreign keys, policies, triggers, views
#
# The 187 policies and 4 views that call auth.uid() are post-data too, which is the other
# reason (a) cannot move later.
RESTORE_LOG="$WORK/restore.log"
: > "$RESTORE_LOG"
STUB_OK=0

restore_fail() { # $1 = what failed, $2 = log file
  echo "RESTORE FAILED at $1. First errors:"
  grep -i "error" "$2" 2>/dev/null | head -5
  echo "Full log in $2; the throwaway database $DBNAME was left in place for inspection."
  KEEP=1
  exit 1
}

# The nightly dump carries --schema=auth. Preloading the stub on top of an
# archive that already creates the auth schema makes the pre-data phase fail on
# its own scaffolding, and the failure looks like a broken dump.
if [ -n "$AUTH_STUB" ] && $PGRESTORE --list "$PLAIN" 2>/dev/null | grep -qE ' SCHEMA - auth( |$)'; then
  echo "restore_check: the archive carries the auth schema; not preloading the stub" >&2
  AUTH_STUB=""; AUTH_STUB_ROWS=""
fi
if [ -n "$AUTH_STUB" ]; then
  [ -f "$AUTH_STUB" ] || die "no such auth stub: $AUTH_STUB"
  [ -f "$AUTH_STUB_ROWS" ] || die "no such auth stub rows file: $AUTH_STUB_ROWS"
  $PSQL "$TARGET" -q -v ON_ERROR_STOP=1 -f "$AUTH_STUB" > "$WORK/stub_schema.log" 2>&1 \
    || restore_fail "the auth stub schema" "$WORK/stub_schema.log"
  STUB_OK=1
fi

for sec in pre-data data post-data; do
  $PGRESTORE --dbname="$TARGET" --no-owner --exit-on-error --section=$sec \
    --verbose "$PLAIN" >> "$RESTORE_LOG" 2>&1 \
    || restore_fail "the $sec phase" "$RESTORE_LOG"
  if [ "$sec" = "data" ] && [ "$STUB_OK" = "1" ]; then
    $PSQL "$TARGET" -q -v ON_ERROR_STOP=1 -f "$AUTH_STUB_ROWS" > "$WORK/stub_rows.log" 2>&1 \
      || restore_fail "inserting the auth stub rows (between data and post-data)" "$WORK/stub_rows.log"
  fi
done
RESTORED=$(grep -c "creating\|COPY\|processing item" "$RESTORE_LOG")

# ---- 5. measure --------------------------------------------------------------
# One row, seven numbers. Every one of them is a fact about the whole database, not a
# sample of it - a 107 MB dump that holds 63k rows is almost entirely schema, so a check
# that looks at a few tables proves almost nothing about the file.
measure() { # $1 = psql base url for that database
  local U="$1"
  $PSQL "$U" -Atq -F'|' -c "
    SELECT
      (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='public'),
      (SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='public' AND c.relkind IN ('r','v','m','p')),
      (SELECT count(*) FROM supabase_migrations.schema_migrations),
      (SELECT coalesce(max(version),'-') FROM supabase_migrations.schema_migrations WHERE version ~ '^[0-9]+\$'),
      (SELECT coalesce(md5(string_agg(h, '' ORDER BY h)), '-') FROM (
         -- Identity by schema, name and argument types. An oid is assigned at
         -- restore time, so an oid in the fingerprint makes a perfect restore
         -- look like a changed database.
         SELECT n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || '):' || md5(p.prosrc) AS h
           FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
          WHERE n.nspname='public') s),
      (SELECT count(*) FROM pg_constraint k JOIN pg_class c ON c.oid=k.conrelid
         JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE k.contype='f' AND n.nspname='public' AND NOT k.convalidated),
      (SELECT count(*) FROM pg_constraint k JOIN pg_class c ON c.oid=k.conrelid
         JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE k.contype='f' AND n.nspname='public')
  "
}

r_line=$(measure "$TARGET") || die "the measurement query failed on the restored database, so nothing below would have been asserted"
[ -n "$r_line" ] || die "could not measure the restored database (did supabase_migrations restore?)"
IFS='|' read -r r_funcs r_rels r_reg r_regmax r_fbody r_fkunval r_fktotal <<< "$r_line"

money_counts() { # $1 = url; prints "table=count" per line
  local U="$1"
  for t in $MONEY; do
    local c
    if ! c=$($PSQL "$U" -Atq -c "SELECT count(*) FROM public.\"$t\""); then c=ERROR; fi
    [ -n "$c" ] && echo "$t=$c"
  done
}

money_counts "$TARGET" > "$WORK/money_restored.txt"
[ -s "$WORK/money_restored.txt" ] || die "no money tables found in the restored database"

# Every base table's exact count, generated from that database's own catalog. One round
# trip per side, and it covers all ~206 tables rather than the handful in $MONEY.
all_counts() { # $1 = url; prints "table=count" per line
  local U="$1"
  $PSQL "$U" -Atq -F'=' -c "
    SELECT c.relname,
           (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', n.nspname, c.relname), false, true, '')))[1]::text::int
      FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
     WHERE c.relkind='r' AND n.nspname IN ('public','supabase_migrations')
     ORDER BY 1"
}

# Sequences: a restore whose sequences sit behind their data is a database that fails on
# its first insert after cutover, and nothing else in this script would notice.
seq_state() { # $1 = url; prints "seq=last_value|owner_max" per line
  local U="$1"
  $PSQL "$U" -Atq -F'=' -c "
    SELECT s.sequencename || '=' ||
      coalesce((xpath('/row/c/text()', query_to_xml(format('select last_value as c from %I.%I', s.schemaname, s.sequencename), false, true, '')))[1]::text, '0') || '|' ||
      coalesce((xpath('/row/c/text()', query_to_xml(format('select coalesce(max(%I),0) as c from %s', a.attname, dep.refobjid::regclass), false, true, '')))[1]::text, '0')
      FROM pg_sequences s
      JOIN pg_class sc ON sc.relname=s.sequencename
       AND sc.relnamespace=(SELECT oid FROM pg_namespace WHERE nspname=s.schemaname)
      JOIN pg_depend dep ON dep.objid=sc.oid AND dep.classid='pg_class'::regclass
       AND dep.deptype IN ('a','i')
      JOIN pg_class d ON d.oid=dep.refobjid
      JOIN pg_attribute a ON a.attrelid=d.oid AND a.attnum=dep.refobjsubid
     WHERE s.schemaname='public'"
}

# ---- 6. compare --------------------------------------------------------------
VERDICT="PASS"; NOTES=""

if [ -n "$COMPARE" ]; then
  s_line=$(measure "$COMPARE") || die "the measurement query failed on the comparison source, so a mismatch would have read as a stale dump"
  [ -n "$s_line" ] || die "could not read the comparison source; is --compare-url a read-only URL that can read supabase_migrations?"
  IFS='|' read -r s_funcs s_rels s_reg s_regmax s_fbody s_fkunval s_fktotal <<< "$s_line"
  money_counts "$COMPARE" > "$WORK/money_source.txt"

  cmp_num() { # name restored source
    if [ "$2" -gt "$3" ]; then VERDICT="FAIL"; NOTES="$NOTES
  $1: restored $2 > source $3 (the dump holds more than the source does)";
    elif [ "$2" -lt "$3" ]; then [ "$VERDICT" = "PASS" ] && VERDICT="STALE"
      NOTES="$NOTES
  $1: restored $2 < source $3 (source moved after the dump)"; fi
  }
  cmp_num "functions" "$r_funcs" "$s_funcs"
  cmp_num "relations" "$r_rels" "$s_rels"
  cmp_num "registry rows" "$r_reg" "$s_reg"
  [ "$r_regmax" = "$s_regmax" ] || { [ "$VERDICT" = "PASS" ] && VERDICT="STALE"
    NOTES="$NOTES
  registry max: restored $r_regmax, source $s_regmax"; }

  while IFS='=' read -r t rc; do
    if [ "$rc" = "ERROR" ]; then
      VERDICT="FAIL"; NOTES="$NOTES
  $t: could not be counted in the restore (the query failed)"
      continue
    fi
    sc=$(awk -F= -v k="$t" '$1==k{print $2}' "$WORK/money_source.txt")
    [ -n "$sc" ] || { VERDICT="FAIL"; NOTES="$NOTES
  $t: present in the restore, absent from the source"; continue; }
    cmp_num "$t rows" "$rc" "$sc"
  done < "$WORK/money_restored.txt"

  # Foreign keys: report the count, not just a zero. One unvalidated key out of 299 is a
  # restore that loaded rows out of order, and the number tells the reader which happened.
  if [ "${r_fkunval:-0}" -gt 0 ] 2>/dev/null; then
    VERDICT="FAIL"; NOTES="$NOTES
  foreign keys: $r_fkunval of $r_fktotal unvalidated in the restore (must be 0)"
  fi

  # Function bodies. This is the mass of the archive: 1,657 functions against 63k rows.
  # A dump that lost every body passes every count check in this script.
  if [ "$r_fbody" != "$s_fbody" ]; then
    [ "$VERDICT" = "PASS" ] && VERDICT="STALE"
    NOTES="$NOTES
  function bodies: restored $r_fbody, source $s_fbody (source moved after the dump, or bodies were lost)"
  fi

  # Every base table, exact counts, both sides, generated from each catalog.
  all_counts "$TARGET"  > "$WORK/all_restored.txt" \
    || die "the table-count query failed on the restored database; an empty file here would read as a clean comparison"
  all_counts "$COMPARE" > "$WORK/all_source.txt" \
    || die "the table-count query failed on the comparison source"
  awk -F= 'NR==FNR{s[$1]=$2;next}{r[$1]=$2}
    END{
      for(t in s){ if(!(t in r)) print "FAIL missing_in_restore " t " source=" s[t];
                   else if(r[t]+0>s[t]+0) print "FAIL more_in_restore " t " restored=" r[t] " source=" s[t];
                   else if(r[t]+0<s[t]+0) print "STALE fewer_in_restore " t " restored=" r[t] " source=" s[t] }
      for(t in r) if(!(t in s)) print "FAIL absent_from_source " t " restored=" r[t]
    }' "$WORK/all_source.txt" "$WORK/all_restored.txt" | sort > "$WORK/table_diffs.txt"
  if [ -s "$WORK/table_diffs.txt" ]; then
    if grep -q '^FAIL' "$WORK/table_diffs.txt"; then VERDICT="FAIL"
    elif [ "$VERDICT" = "PASS" ]; then VERDICT="STALE"; fi
    NOTES="$NOTES
$(grep -c . "$WORK/table_diffs.txt") table(s) differ; first 10:
$(head -10 "$WORK/table_diffs.txt" | sed 's/^/    /')"
  fi

  # Sequences: a restore whose sequences sit behind their data fails on the first insert
  # after cutover, and nothing else here would notice.
  seq_state "$TARGET" > "$WORK/seq_restored.txt" \
    || die "the sequence query failed on the restored database"
  if [ -s "$WORK/seq_restored.txt" ]; then
    seq_bad=$(awk -F'[=|]' '$2+0 < $3+0 {print $1 " last_value=" $2 " max=" $3}' "$WORK/seq_restored.txt")
    if [ -n "$seq_bad" ]; then
      VERDICT="FAIL"
      NOTES="$NOTES
  sequences behind their data (next insert would collide):
$(echo "$seq_bad" | head -10 | sed 's/^/    /')"
    fi
  fi
elif [ -n "$EXPECT" ]; then
  [ -f "$EXPECT" ] || die "expectation file not found: $EXPECT"
  # A malformed file made every lookup below return empty, and an empty lookup
  # reads as "no expectation", which is a pass.
  python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$EXPECT" 2>/dev/null \
    || die "the expectation file is not valid JSON, so nothing in it would have been asserted: $EXPECT"
  j() { python3 -c "import json,sys;print(json.load(open('$EXPECT')).get('$1',''))" 2>/dev/null; }
  for pair in "functions:$r_funcs" "relations:$r_rels" "registry_rows:$r_reg"; do
    k=${pair%%:*}; v=${pair#*:}; e=$(j "$k")
    [ -n "$e" ] || continue
    if [ "$v" -gt "$e" ]; then VERDICT="FAIL"; NOTES="$NOTES
  $k: restored $v > expected $e";
    elif [ "$v" -lt "$e" ]; then [ "$VERDICT" = "PASS" ] && VERDICT="STALE"
      NOTES="$NOTES
  $k: restored $v < expected $e"; fi
  done
  e=$(j registry_max); [ -n "$e" ] && [ "$r_regmax" != "$e" ] && { [ "$VERDICT" = "PASS" ] && VERDICT="STALE"
    NOTES="$NOTES
  registry max: restored $r_regmax, expected $e"; }
else
  [ "$REQUIRE_CMP" = 1 ] && die "--require-comparison was given but neither --compare-url nor --expect was, so the run would have asserted nothing and still exited 0"
  VERDICT="MEASURED"
  NOTES="$NOTES
  no --compare-url or --expect given, so nothing was asserted; these are the numbers to record"
fi

# ---- 7. report ---------------------------------------------------------------
echo "restore_check $STAMP"
echo "  dump            $DUMP ($SUMSTATE, $TOC_ENTRIES TOC entries)"
echo "  restored into   $DBNAME"
echo "  functions       $r_funcs"
echo "  relations       $r_rels"
echo "  registry        $r_reg rows, max numeric $r_regmax"
echo "  function bodies $r_fbody"
echo "  foreign keys    $((r_fktotal - r_fkunval)) of $r_fktotal validated"
echo "  sequences       $(awk -F'[=|]' '$2+0 >= $3+0' "$WORK/seq_restored.txt" 2>/dev/null | wc -l) at or ahead of their data"
echo "  money tables    $(tr '\n' ' ' < "$WORK/money_restored.txt")"
echo "  verdict         $VERDICT$NOTES"

if [ -n "$RUNBOOK" ]; then
  {
    echo ""
    echo "## $(date -u '+%Y-%m-%d %H:%M') UTC - restore check: $VERDICT"
    echo ""
    echo "- dump: \`$(basename "$DUMP")\`, $SUMSTATE, $TOC_ENTRIES TOC entries"
    echo "- restored into \`$DBNAME\` on the throwaway cluster: auth stub, then pg_restore --section=pre-data, --section=data, stub rows, --section=post-data, no errors"
    echo "- functions $r_funcs, relations $r_rels, registry $r_reg rows with max numeric $r_regmax, function-body hash $r_fbody, foreign keys $((r_fktotal - r_fkunval))/$r_fktotal validated"
    echo "- money tables: $(tr '\n' ' ' < "$WORK/money_restored.txt")"
    echo "- verdict **$VERDICT**${NOTES:+ -$NOTES}"
  } >> "$RUNBOOK"
  echo "  run book        line appended to $RUNBOOK"
fi

if [ "$KEEP" = "0" ]; then
  admin "DROP DATABASE IF EXISTS \"$DBNAME\"" >/dev/null 2>&1
fi

case "$VERDICT" in
  FAIL) exit 1;;
  *) exit 0;;
esac
