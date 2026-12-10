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
#   5. compares them against the manifest the dump wrote beside itself (--counts, the
#      nightly's prod_*.counts.tsv), or a live read-only source (--compare-url), or a
#      recorded expectation file (--expect), and prints PASS / STALE / FAIL per check.
#      --counts is the one to use: it fails closed, and it needs no second credential.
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

DUMP=""; SHA=""; PGURL=""; COMPARE=""; EXPECT=""; RUNBOOK=""; COUNTS=""; KEEP=0
DROPEXT="pg_cron pg_net"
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
    --counts) COUNTS="$2"; shift 2;;
    --dbname) DBNAME="$2"; shift 2;;
    --drop-extensions) DROPEXT="$2"; shift 2;;
    --expect) EXPECT="$2"; shift 2;;
    --runbook) RUNBOOK="$2"; shift 2;;
    --roles) ROLES="$2"; shift 2;;
    --money-tables) MONEY="$2"; shift 2;;
    --auth-stub) AUTH_STUB="$2"; shift 2;;
    --auth-stub-rows) AUTH_STUB_ROWS="$2"; shift 2;;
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
trap 'rm -rf "$WORK"' EXIT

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

# Extensions the target server does not ship cannot be created by pg_restore, and the dump
# names them. They are deferred by name and the count is printed - not silently dropped, and
# not "handled" by removing anything else. An extension entry outside this list is left in
# the TOC and fails the restore loudly, which is the correct outcome: it means the archive
# needs something the proof target cannot provide, and the next person should see that.
DEFERRED=""
filter_toc() {
  : > "$WORK/toc.filtered"
  local line ext drop
  while IFS= read -r line; do
    drop=0
    for ext in $DROPEXT; do
      case "$line" in
        *"EXTENSION - $ext "*|*"COMMENT - EXTENSION $ext "*|*"ACL - EXTENSION $ext "*) drop=1 ;;
      esac
    done
    if [ "$drop" = "1" ]; then DEFERRED="$DEFERRED$line
"; else printf '%s\n' "$line" >> "$WORK/toc.filtered"; fi
  done < "$WORK/toc.txt"
}
filter_toc
DEFERRED_COUNT=$(printf '%s' "$DEFERRED" | grep -c . || true)
echo "extension entries deferred by name: ${DEFERRED_COUNT:-0}$(for e in $DROPEXT; do printf '%s' "$DEFERRED" | grep -q "EXTENSION - $e " && printf ' %s' "$e"; done)"

# ---- 3. throwaway database ---------------------------------------------------
DBNAME="${DBNAME:-restorecheck_$STAMP}"
admin() { $PSQL "$PGURL" -Atq -v ON_ERROR_STOP=1 -c "$1"; }
admin "DROP DATABASE IF EXISTS \"$DBNAME\"" >/dev/null 2>&1
admin "CREATE DATABASE \"$DBNAME\"" >/dev/null || die "could not create $DBNAME on the target cluster"

base=${PGURL%/*}
TARGET="$base/$DBNAME"
q() { $PSQL "$TARGET" -Atq -c "$1" 2>/dev/null; }

# Roles the dump's ACLs name. Missing roles make pg_restore fail on privileges
# rather than on data, which would look like a broken dump when it is a bare target.
for r in $ROLES; do
  if [ "$(admin "SELECT count(*) FROM pg_roles WHERE rolname='$r'")" = "0" ]; then
    admin "CREATE ROLE \"$r\" NOLOGIN" >/dev/null 2>&1 || true
  fi
done

# A Supabase database arrives from template1 with a `public` schema already present, and the
# dump creates its own. With --exit-on-error that collision fails the pre-data phase with
# `schema "public" already exists`, which reads like a broken archive and is not. The target's
# empty schema is cleared here rather than papered over with --clean, so that a restore error
# still means the archive. The archive must carry the schema: if it does not, say so by name.
if grep -q 'SCHEMA - public' "$WORK/toc.filtered"; then
  $PSQL "$TARGET" -q -v ON_ERROR_STOP=1 -c 'DROP SCHEMA IF EXISTS public CASCADE' \
    || die "could not clear the target's own empty public schema on $TARGET"
else
  die "the archive carries no CREATE SCHEMA public entry; this is not a --schema=public dump and this proof cannot read it"
fi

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

if [ -n "$AUTH_STUB" ]; then
  [ -f "$AUTH_STUB" ] || die "no such auth stub: $AUTH_STUB"
  [ -f "$AUTH_STUB_ROWS" ] || die "no such auth stub rows file: $AUTH_STUB_ROWS"
  $PSQL "$TARGET" -q -v ON_ERROR_STOP=1 -f "$AUTH_STUB" > "$WORK/stub_schema.log" 2>&1 \
    || restore_fail "the auth stub schema" "$WORK/stub_schema.log"
  STUB_OK=1
fi

for sec in pre-data data post-data; do
  $PGRESTORE --dbname="$TARGET" --no-owner --exit-on-error --section=$sec \
    --use-list="$WORK/toc.filtered" \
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
      (SELECT coalesce(md5(string_agg(h, '' ORDER BY h)), '-') FROM (
         SELECT p.oid::text || ':' || md5(p.prosrc) AS h
           FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
          WHERE n.nspname='public') s),
      (SELECT count(*) FROM pg_constraint k JOIN pg_class c ON c.oid=k.conrelid
         JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE k.contype='f' AND n.nspname='public' AND NOT k.convalidated),
      (SELECT count(*) FROM pg_constraint k JOIN pg_class c ON c.oid=k.conrelid
         JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE k.contype='f' AND n.nspname='public')
  " 2>/dev/null
}

# The registry lives in schema supabase_migrations, which the nightly does not dump: the
# archive is --schema=public only. So it is measured in its own call, and a database that
# does not carry it reports -1 rather than failing. A CASE guard inside the query above
# does not work: Postgres resolves the subquery's relation at plan time even when the
# branch is never taken, so the whole statement errors on a database without that schema.
registry_state() { # $1 = psql base url; prints "rows|max" or "-1|-" when absent
  local U="$1"
  local present
  present=$($PSQL "$U" -Atq -c "SELECT to_regclass('supabase_migrations.schema_migrations') IS NOT NULL" 2>/dev/null)
  if [ "$present" != "t" ]; then echo "-1|-"; return; fi
  local out
  out=$($PSQL "$U" -Atq -F'|' -c "SELECT count(*), coalesce(max(version),'-') FROM supabase_migrations.schema_migrations" 2>/dev/null)
  if [ -n "$out" ]; then echo "$out"; else echo "-1|-"; fi
}

r_line=$(measure "$TARGET")
[ -n "$r_line" ] || die "could not measure the restored database; psql could not run the measurement query against $TARGET"
IFS='|' read -r r_funcs r_rels r_fbody r_fkunval r_fktotal <<< "$r_line"
IFS='|' read -r r_reg r_regmax <<< "$(registry_state "$TARGET")"

money_counts() { # $1 = url; prints "table=count" per line
  local U="$1"
  for t in $MONEY; do
    local c
    c=$($PSQL "$U" -Atq -c "SELECT count(*) FROM public.\"$t\"" 2>/dev/null)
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
     ORDER BY 1" 2>/dev/null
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
     WHERE s.schemaname='public'" 2>/dev/null
}

# ---- 6. compare --------------------------------------------------------------
VERDICT="PASS"; NOTES=""

if [ -n "$COUNTS" ]; then
  # The manifest is the dump's own record: every public table's exact count, taken on the
  # connection the dump used, encrypted beside the archive and uploaded with it. A
  # comparison against the live source cannot tell "the source moved after the dump" from
  # "the restore lost rows", so it has to call data loss STALE and exit 0. This cannot:
  # every table in the manifest must be present with exactly that count, and every table
  # in the restore must be named in the manifest, or the job fails and prints them.
  [ -f "$COUNTS" ] || die "counts manifest not found: $COUNTS"
  all_counts "$TARGET" > "$WORK/all_restored.txt"
  awk -F'\t' 'NF>=2 {print $1"=" $2}' "$COUNTS" | sort > "$WORK/manifest.txt"
  MANIFEST_TABLES=$(grep -c . "$WORK/manifest.txt")
  [ "$MANIFEST_TABLES" -ge 1 ] || die "counts manifest holds no table counts: $COUNTS"
  awk -F= 'NR==FNR{m[$1]=$2;next}{r[$1]=$2}
    END{
      for(t in m){ if(!(t in r)) print "FAIL missing_in_restore " t " manifest=" m[t];
                   else if(r[t]+0!=m[t]+0) print "FAIL count_mismatch " t " restored=" r[t] " manifest=" m[t] }
      for(t in r) if(!(t in m)) print "FAIL absent_from_manifest " t " restored=" r[t]
    }' "$WORK/manifest.txt" "$WORK/all_restored.txt" | sort > "$WORK/manifest_diffs.txt"
  if [ -s "$WORK/manifest_diffs.txt" ]; then
    VERDICT="FAIL"
    NOTES="$NOTES
  manifest: $(grep -c . "$WORK/manifest_diffs.txt") of $MANIFEST_TABLES tables disagree with the counts the dump recorded:
$(head -10 "$WORK/manifest_diffs.txt" | sed 's/^/    /')"
  else
    NOTES="$NOTES
  manifest: all $MANIFEST_TABLES tables match the counts the dump recorded, and the restore holds no table the manifest does not name"
  fi
elif [ -n "$COMPARE" ]; then
  s_line=$(measure "$COMPARE")
  [ -n "$s_line" ] || die "could not read the comparison source; is --compare-url a read-only URL the job can read?"
  IFS='|' read -r s_funcs s_rels s_fbody s_fkunval s_fktotal <<< "$s_line"
  IFS='|' read -r s_reg s_regmax <<< "$(registry_state "$COMPARE")"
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
  if [ "$r_reg" != "-1" ] && [ "$s_reg" != "-1" ]; then
    cmp_num "registry rows" "$r_reg" "$s_reg"
    [ "$r_regmax" = "$s_regmax" ] || { [ "$VERDICT" = "PASS" ] && VERDICT="STALE"
      NOTES="$NOTES
  registry max: restored $r_regmax, source $s_regmax"; }
  else
    NOTES="$NOTES
  registry: not compared; the archive is --schema=public and supabase_migrations is outside it"
  fi

  while IFS='=' read -r t rc; do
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
  all_counts "$TARGET"  > "$WORK/all_restored.txt"
  all_counts "$COMPARE" > "$WORK/all_source.txt"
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
  seq_state "$TARGET" > "$WORK/seq_restored.txt"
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
  j() { python3 -c "import json,sys;print(json.load(open('$EXPECT')).get('$1',''))" 2>/dev/null; }
  for pair in "functions:$r_funcs" "relations:$r_rels"; do
    k=${pair%%:*}; v=${pair#*:}; e=$(j "$k")
    [ -n "$e" ] || continue
    if [ "$v" -gt "$e" ]; then VERDICT="FAIL"; NOTES="$NOTES
  $k: restored $v > expected $e";
    elif [ "$v" -lt "$e" ]; then [ "$VERDICT" = "PASS" ] && VERDICT="STALE"
      NOTES="$NOTES
  $k: restored $v < expected $e"; fi
  done
  if [ "$r_reg" != "-1" ]; then
    e=$(j registry_rows); [ -n "$e" ] && [ "$r_reg" -lt "$e" ] && { [ "$VERDICT" = "PASS" ] && VERDICT="STALE"
      NOTES="$NOTES
  registry rows: restored $r_reg < expected $e"; }
    e=$(j registry_max); [ -n "$e" ] && [ "$r_regmax" != "$e" ] && { [ "$VERDICT" = "PASS" ] && VERDICT="STALE"
      NOTES="$NOTES
  registry max: restored $r_regmax, expected $e"; }
  fi
else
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
if [ "$r_reg" = "-1" ]; then
  echo "  registry        not in this dump: schema supabase_migrations is outside --schema=public"
else
  echo "  registry        $r_reg rows, max numeric $r_regmax"
fi
echo "  function bodies $r_fbody"
echo "  foreign keys    $((r_fktotal - r_fkunval)) of $r_fktotal validated"
echo "  sequences       $(awk -F'[=|]' '$2+0 >= $3+0' "$WORK/seq_restored.txt" 2>/dev/null | wc -l) at or ahead of their data"
echo "  money tables    $(tr '\n' ' ' < "$WORK/money_restored.txt")"
echo "  extensions      deferred by name: ${DEFERRED_COUNT:-0}$(for e in $DROPEXT; do printf '%s' "$DEFERRED" | grep -q "EXTENSION - $e " && printf ' %s' "$e"; done)"
[ -n "$COUNTS" ] && echo "  manifest        ${MANIFEST_TABLES:-0} table counts from $(basename "$COUNTS")"
echo "  verdict         $VERDICT$NOTES"

if [ -n "$RUNBOOK" ]; then
  {
    echo ""
    echo "## $(date -u '+%Y-%m-%d %H:%M') UTC - restore check: $VERDICT"
    echo ""
    echo "- dump: \`$(basename "$DUMP")\`, $SUMSTATE, $TOC_ENTRIES TOC entries"
    echo "- restored into \`$DBNAME\` on the throwaway cluster: auth stub, then pg_restore --section=pre-data, --section=data, stub rows, --section=post-data, no errors"
    echo "- functions $r_funcs, relations $r_rels, registry $([ "$r_reg" = "-1" ] && echo "not in this dump" || echo "$r_reg rows with max numeric $r_regmax"), function-body hash $r_fbody, foreign keys $((r_fktotal - r_fkunval))/$r_fktotal validated"
    echo "- money tables: $(tr '\n' ' ' < "$WORK/money_restored.txt")"
    echo "- verdict **$VERDICT**${NOTES:+ -$NOTES}"
  } >> "$RUNBOOK"
  echo "  run book        line appended to $RUNBOOK"
fi

if [ "$KEEP" = "0" ]; then
  # WITH (FORCE) and then a check, because a bare DROP DATABASE fails while any session is
  # attached - a pooler holds them after the client has gone - and a cleanup that fails
  # silently leaves a copy of production behind while the job reports its verdict.
  admin "DROP DATABASE IF EXISTS \"$DBNAME\" WITH (FORCE)" >/dev/null 2>&1
  if [ "$(admin "SELECT count(*) FROM pg_database WHERE datname = '$DBNAME'")" != "0" ]; then
    echo "restore_check: $DBNAME still exists after DROP DATABASE; the cleanup failed" >&2
    exit 1
  fi
fi

case "$VERDICT" in
  FAIL) exit 1;;
  *) exit 0;;
esac
