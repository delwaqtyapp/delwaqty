#!/usr/bin/env bash
# Run every rollback in the tree, and report which ones cannot run.
#
# Measured 2026-12-26: 319 rollback files, 17 referenced by any test, and none executed by the DB job -
# the chain applies supabase/migrations and nothing else. So 302 rollbacks had never been run once. A
# rollback is what someone reaches for when production is broken; one that has never run is a plan, not
# a tool.
#
# This is a REPORT, not a gate. It exits 0 when the sweep ran, whatever the rollbacks did, because a
# job that reddens forty rollbacks on its first night must not be able to block tomorrow's queue. The
# list it prints is the triage input; each failing rollback becomes a ticket, and only after that list
# is empty or deliberately accounted for does anything gate on it.
#
# Order: newest first. Rolling a migration back while the ones built on it are still applied is not a
# supported operation - 1398's rollback refuses it in its own words - so the sweep goes down the chain
# and, after each rollback that worked, reapplies that migration so the next file meets the database it
# expects.
#
# Stated limits, because a report that hides them is a report you cannot size:
#   * A rollback that fails because a later dependent is applied is counted as a failure, not excused.
#     That is deliberate: the question is whether the rollback runs in this tree, and the answer is no.
#   * The sweep runs on a disposable database built by the chain job. It proves the rollback runs
#     against a database in that state, not against production's.
#   * A reapply that fails STOPS the sweep, and the summary says how many files were not swept. A
#     rollback that applied and was not put back leaves the database without that migration, so every
#     file after it would be judged against a database that is not the chain - numbers, not
#     measurements.
#   * A rollback whose forward migration cannot be found is a GAP, never a success. The chain is now
#     missing that migration and nothing put it back, and the sweep says so on its own line.
set -uo pipefail

SELF_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SELF_DIR/.." && pwd)
DB_URL="${ROLLBACK_DB_URL:-}"
RUNNER="$ROOT/scripts/run_rollback.sh"
APPLIER="$ROOT/tool/apply_migration.py"
REPORT=""
FAIL_ON_ERROR=0
SELF_TEST=0
PSQL="${PSQL:-psql}"

usage() {
  echo "usage: tool/sweep_rollbacks.sh --db-url URL [--runner PATH] [--applier PATH] [--psql PATH] [--report PATH] [--fail-on-error] | --self-test" >&2
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --db-url) DB_URL=${2:-}; shift 2 ;;
    --runner) RUNNER=${2:-}; shift 2 ;;
    --applier) APPLIER=${2:-}; shift 2 ;;
    --report) REPORT=${2:-}; shift 2 ;;
    --psql) PSQL=${2:-}; shift 2 ;;
    --fail-on-error) FAIL_ON_ERROR=1; shift ;;
    --self-test) SELF_TEST=1; shift ;;
    *) usage ;;
  esac
done

sanitize() {
  # Postgres error text goes into an artifact, a step summary and an issue body. A carriage return
  # rewrites a line in a terminal and an ESC sequence can hide text, and psql passes both through
  # unchanged. Everything written anywhere below is stripped to printable text first: the report is
  # something a person reads, not a copy of a terminal.
  sed -e 's/\x1b\[[0-9;]*[A-Za-z]//g' | tr -d '\000-\037' | cut -c1-400
}

first_error() {
  local f=$1 line
  line=$(grep -m1 -E '(^|: )(ERROR|FATAL):' "$f" 2>/dev/null)
  [ -n "$line" ] || line=$(head -1 "$f" 2>/dev/null)
  printf '%s' "$line" | sanitize
}

forward_files() { # <rollback path> -> the forward migrations to reapply, ascending, one per line
  local base lo hi rest cand f d exact
  base=$(basename "$1")
  [[ $base =~ ^([0-9]+)_(.*)_rollback\.sql$ ]] || return 0
  lo=${BASH_REMATCH[1]}
  rest=${BASH_REMATCH[2]}
  # The forward file is the rollback's own name without _rollback, which is the rule the tree
  # actually follows - including names whose middle is a number, like 910_704_repair_align_prod.
  # Deriving the name by splitting off a second number got that file wrong and reported a real
  # forward file as missing.
  exact="$ROOT/supabase/migrations/${lo}_${rest}.sql"
  if [ -f "$exact" ]; then printf '%s\n' "$exact"; return 0; fi
  # Two rollbacks do not name their forward file: 569's forward is ..._per_merchant.sql, and
  # 505_512 restores eight migrations, not one. A second number that is LARGER than the first is a
  # range; one that is smaller is part of the name and was already tried above. For a range,
  # reapply every migration in it, ascending - the order the chain applied them in.
  hi=$lo
  if [[ $rest =~ ^([0-9]+)_ ]]; then
    cand=${BASH_REMATCH[1]}
    [ "$((10#$cand))" -gt "$((10#$lo))" ] && hi=$cand
  fi
  for f in "$ROOT"/supabase/migrations/*.sql; do
    [ -f "$f" ] || continue
    d=$(basename "$f" | sed -n 's/^\([0-9][0-9]*\)_.*/\1/p')
    [ -n "$d" ] || continue
    if [ "$((10#$d))" -ge "$((10#$lo))" ] && [ "$((10#$d))" -le "$((10#$hi))" ]; then
      printf '%s\t%s\n' "$d" "$f"
    fi
  done | sort -n -k1 | cut -f2
}

# The ledger row for a version, deleted immediately before the reapply that needs it gone.
# apply_migration.py refuses a version already recorded (:1236-1240) and refuses one at or below the
# registry's high-water (:924-929), and 0 of 319 rollback files delete their own row - 984's even
# prints an ACTION REQUIRED telling an operator to delete it by hand. Without this the reapply is
# refused on every night, the database keeps the rolled-back state, and every later file is judged
# against a database that is not the chain. Versions are passed as psql variables and quoted by psql,
# so a filename with a quote in it cannot become SQL.
ledger_delete() { # <url> <stem> <digits> -> rows deleted
  LC_ALL=C "$PSQL" "$1" -X -q -v ON_ERROR_STOP=1 -v stem="$2" -v digits="$3" -t -A \
    -c "WITH d AS (DELETE FROM supabase_migrations.schema_migrations WHERE version IN (:'stem', :'digits') RETURNING 1) SELECT count(*) FROM d;" 2>&1
}

ledger_has() { # <url> <stem> <digits> -> rows present
  LC_ALL=C "$PSQL" "$1" -X -q -v ON_ERROR_STOP=1 -v stem="$2" -v digits="$3" -t -A \
    -c "SELECT count(*) FROM supabase_migrations.schema_migrations WHERE version IN (:'stem', :'digits');" 2>&1
}

sweep() { # <db url> <runner> <applier> <report path or empty> -> prints the report
  local url=$1 runner=$2 applier=$3 report=$4
  local applied=0 failed=0 reapplied=0 reapply_failed=0 gaps=0 processed=0 total=0 not_swept=0
  local stopped="" id file out rc line stem digits deleted recorded ok why f
  local -a fwds
  [ -z "$report" ] || : > "$report"
  total=$(ls -1 "$ROOT"/supabase/rollback/*.sql 2>/dev/null | wc -l)
  # Newest first, by the number in the filename.
  while IFS= read -r file; do
    id=$(basename "$file" | sed -n 's/^\([0-9][0-9]*\)_.*/\1/p')
    [ -n "$id" ] || continue
    processed=$((processed+1))
    out=$(mktemp)
    ROLLBACK_DB_URL="$url" bash "$runner" "$file" > "$out" 2>&1
    rc=$?
    if [ "$rc" -ne 0 ]; then
      failed=$((failed+1))
      line="ROLLBACK $id failed: $(first_error "$out")"
      echo "$line"
      [ -z "$report" ] || printf '%s\t%s\n' "$id" "${line#ROLLBACK $id }" >> "$report"
      rm -f "$out" "$out.reapply"
      continue
    fi
    applied=$((applied+1))
    line="ROLLBACK $id applied"
    mapfile -t fwds < <(forward_files "$file")
    if [ "${#fwds[@]}" -eq 0 ]; then
      gaps=$((gaps+1))
      line="$line (reapply: NO FORWARD FILE, so the chain is missing $id and nothing put it back)"
      echo "$line"
      [ -z "$report" ] || printf '%s\t%s\n' "$id" "${line#ROLLBACK $id }" >> "$report"
      rm -f "$out" "$out.reapply"
      continue
    fi
    ok=1; why=""
    for f in "${fwds[@]}"; do
      stem=$(basename "$f" .sql)
      digits=$(printf '%s' "$stem" | sed -n 's/^\([0-9][0-9]*\)_.*/\1/p')
      deleted=$(ledger_delete "$url" "$stem" "$digits")
      if ! [[ $deleted =~ ^[0-9]+$ ]]; then
        ok=0; why="could not delete the ledger row for $stem: $(printf '%s' "$deleted" | sanitize)"; break
      fi
      if ! python3 "$applier" "$f" --target "$url" --apply --confirm "$digits" > "$out.reapply" 2>&1; then
        ok=0; why="reapply of $stem failed: $(first_error "$out.reapply")"; break
      fi
      # The exit code is not the evidence. A reapply that exits 0 without a ledger row did not land,
      # and the next file would then meet a database that is not the chain.
      recorded=$(ledger_has "$url" "$stem" "$digits")
      if [ "$recorded" != "1" ]; then
        ok=0; why="reapply of $stem exited 0 and the ledger has no row for it"; break
      fi
    done
    if [ "$ok" -eq 0 ]; then
      reapply_failed=$((reapply_failed+1))
      line="$line (reapply FAILED: $why)"
      echo "$line"
      [ -z "$report" ] || printf '%s\t%s\n' "$id" "${line#ROLLBACK $id }" >> "$report"
      stopped="$why"
      rm -f "$out" "$out.reapply"
      break
    fi
    reapplied=$((reapplied+1))
    echo "$line"
    [ -z "$report" ] || printf '%s\t%s\n' "$id" "${line#ROLLBACK $id }" >> "$report"
    rm -f "$out" "$out.reapply"
  done < <(ls -1 "$ROOT"/supabase/rollback/*.sql 2>/dev/null | sort -t/ -k1 | awk -F/ '{print $NF"\t"$0}' | sort -rn -k1 | cut -f2)
  not_swept=$((total - processed))
  echo "ROLLBACKS: $processed file(s) swept, $applied applied, $failed failed"
  echo "REAPPLY: $reapplied ok, $reapply_failed failed, $gaps with no forward file"
  # One value per line, so the workflow parses a field rather than a sentence: a reason that
  # contains a number cannot be read as the count when the count has its own line.
  echo "NOT SWEPT: $not_swept of $total file(s)"
  if [ -n "$stopped" ]; then
    echo "SWEEP: stopped - $stopped"
    echo "Past a failed reapply the database is not the chain, so the sweep stops rather than measuring the rest against it."
  else
    echo "SWEEP: complete"
  fi
  echo "This is a report: exit 0 whatever the rollbacks did. The failing list is the triage input."
  [ "$failed" -eq 0 ] || return 1
  [ "$reapply_failed" -eq 0 ] || return 1
  [ "$gaps" -eq 0 ] || return 1
  [ -z "$stopped" ] || return 1
  return 0
}

self_test() {
  local t pass=0 failn=0 out rc
  t=$(mktemp -d)
  mkdir -p "$t/tool" "$t/scripts" "$t/supabase/rollback" "$t/supabase/migrations" "$t/bin"
  # 100 and 200 have a forward file and 300 does too; 400 has none, which is the gap shape.
  : > "$t/supabase/rollback/100_a_rollback.sql"
  : > "$t/supabase/rollback/200_b_rollback.sql"
  : > "$t/supabase/rollback/300_c_rollback.sql"
  : > "$t/supabase/rollback/400_d_rollback.sql"
  : > "$t/supabase/migrations/100_a.sql"
  : > "$t/supabase/migrations/200_b.sql"
  : > "$t/supabase/migrations/300_c.sql"
  # 200's rollback fails with an ERROR line that also carries a % and a control sequence: the two
  # things that used to be able to corrupt the report.
  printf '%s\n' '#!/usr/bin/env bash' \
    'case "$1" in *200_*) printf "psql: ERROR: cannot roll back 200 (50%% of rows)\\033[31m\\r\\n" >&2; exit 3 ;; *) exit 0 ;; esac' \
    > "$t/scripts/run_rollback.sh"
  # The applier is run as `python3 <path>`, so the stub is Python, not bash: a bash stub here made
  # every reapply fail with a SyntaxError and the sweep stopped on the first file.
  printf '%s\n' 'import sys' 'sys.exit(0)' > "$t/tool/apply_migration.py"
  # A psql stub: the ledger delete reports 1 row and the presence check reports 1.
  printf '%s\n' '#!/usr/bin/env bash' 'echo 1' > "$t/bin/psql"
  chmod +x "$t/bin/psql" "$t/scripts/run_rollback.sh"
  cp "$0" "$t/tool/sweep_rollbacks.sh"
  local common="--db-url postgresql://x/y --runner $t/scripts/run_rollback.sh --applier $t/tool/apply_migration.py --psql $t/bin/psql"

  out=$(bash "$t/tool/sweep_rollbacks.sh" $common --report "$t/report.tsv" 2>&1); rc=$?
  if [ "$rc" = 0 ]; then pass=$((pass+1)); echo "PASS  sw1 a sweep with a failing rollback still exits 0"; else failn=$((failn+1)); echo "FAIL  sw1 sweep exited $rc"; fi
  if printf '%s' "$out" | grep -q 'ROLLBACKS: 4 file(s) swept, 3 applied, 1 failed'; then pass=$((pass+1)); echo "PASS  sw2 the summary counts both outcomes"; else failn=$((failn+1)); echo "FAIL  sw2 summary wrong: $out"; fi
  if printf '%s' "$out" | grep -q 'ROLLBACK 200 failed: psql: ERROR: cannot roll back 200'; then pass=$((pass+1)); echo "PASS  sw3 a failure names the file and its first error line"; else failn=$((failn+1)); echo "FAIL  sw3 the failure line is missing"; fi
  if [ "$(printf '%s' "$out" | grep -c '^ROLLBACK [0-9]*')" = 4 ]; then pass=$((pass+1)); echo "PASS  sw4 every rollback gets a line"; else failn=$((failn+1)); echo "FAIL  sw4 not every rollback was reported"; fi
  if [ "$(printf '%s' "$out" | grep -o '^ROLLBACK [0-9]*' | head -1)" = "ROLLBACK 400" ]; then pass=$((pass+1)); echo "PASS  sw5 newest first"; else failn=$((failn+1)); echo "FAIL  sw5 order was $(printf '%s' "$out" | grep -o '^ROLLBACK [0-9]*' | head -1)"; fi
  out=$(bash "$t/tool/sweep_rollbacks.sh" $common --fail-on-error 2>&1); rc=$?
  if [ "$rc" = 1 ]; then pass=$((pass+1)); echo "PASS  sw6 --fail-on-error makes a failure non-zero, for the day it becomes a gate"; else failn=$((failn+1)); echo "FAIL  sw6 --fail-on-error exited $rc"; fi
  # sw7: a rollback that applied with no forward file is a gap, not a success.
  if printf '%s' "$out" | grep -q 'REAPPLY: 2 ok, 0 failed, 1 with no forward file'; then pass=$((pass+1)); echo "PASS  sw7 an applied rollback with no forward file is counted as a gap"; else failn=$((failn+1)); echo "FAIL  sw7 gap not counted: $(printf '%s' "$out" | grep '^REAPPLY')"; fi
  if grep -q 'NO FORWARD FILE' "$t/report.tsv"; then pass=$((pass+1)); echo "PASS  sw8 the gap is named in the report, not only counted"; else failn=$((failn+1)); echo "FAIL  sw8 the gap is missing from the report"; fi
  # sw9: a % in the error text stays a % in the report, and a control sequence does not reach it.
  if grep -q 'cannot roll back 200 (50% of rows)' "$t/report.tsv"; then pass=$((pass+1)); echo "PASS  sw9 a percent sign in the error text survives the report"; else failn=$((failn+1)); echo "FAIL  sw9 the error text was mangled: $(grep 200 "$t/report.tsv")"; fi
  if ! grep -q $'\033' "$t/report.tsv" && ! grep -q $'\r' "$t/report.tsv"; then pass=$((pass+1)); echo "PASS  sw10 no escape sequence or carriage return reaches the report"; else failn=$((failn+1)); echo "FAIL  sw10 a control sequence survived into the report"; fi
  # sw11: a reapply that fails stops the sweep and says how many files were not swept. Newest first,
  # so 300 is the second file: 400 (gap) and 300 are processed, 100 and 200 are not.
  printf '%s\n' 'import sys' 'sys.exit(1 if sys.argv[1].endswith("300_c.sql") else 0)' > "$t/tool/apply_migration_fails.py"
  out=$(bash "$t/tool/sweep_rollbacks.sh" --db-url postgresql://x/y --runner "$t/scripts/run_rollback.sh" --applier "$t/tool/apply_migration_fails.py" --psql "$t/bin/psql" 2>&1); rc=$?
  if printf '%s' "$out" | grep -q '^SWEEP: stopped'; then pass=$((pass+1)); echo "PASS  sw11 a failed reapply stops the sweep"; else failn=$((failn+1)); echo "FAIL  sw11 the sweep continued after a failed reapply"; fi
  if printf '%s' "$out" | grep -q '^NOT SWEPT: 2 of 4 file(s)'; then pass=$((pass+1)); echo "PASS  sw12 it says how many files were not swept, on its own line"; else failn=$((failn+1)); echo "FAIL  sw12 the not-swept line is wrong: $(printf '%s' "$out" | grep '^NOT SWEPT')"; fi
  # sw13: a reapply that exits 0 without a ledger row did not land.
  printf '%s\n' '#!/usr/bin/env bash' 'echo 0' > "$t/bin/psql_zero"
  chmod +x "$t/bin/psql_zero"
  out=$(bash "$t/tool/sweep_rollbacks.sh" --db-url postgresql://x/y --runner "$t/scripts/run_rollback.sh" --applier "$t/tool/apply_migration.py" --psql "$t/bin/psql_zero" 2>&1)
  if printf '%s' "$out" | grep -q 'the ledger has no row for it'; then pass=$((pass+1)); echo "PASS  sw13 an exit 0 with no ledger row is a failed reapply"; else failn=$((failn+1)); echo "FAIL  sw13 a reapply with no ledger row was counted as ok"; fi
  # sw14: the forward file is the rollback's own name without _rollback, even when the name has a
  # number in the middle (910_704_repair_align_prod), and a second number larger than the first is a
  # range (505_512 restores eight migrations). Both were wrong in the first cut: the middle number
  # was read as the range end, so a real forward file was reported missing.
  local u
  u=$(mktemp -d)
  mkdir -p "$u/tool" "$u/scripts" "$u/supabase/rollback" "$u/supabase/migrations" "$u/bin"
  : > "$u/supabase/rollback/500_123_fix_rollback.sql"
  : > "$u/supabase/migrations/500_123_fix.sql"
  : > "$u/supabase/rollback/600_603_x_rollback.sql"
  for n in 600 601 602 603; do : > "$u/supabase/migrations/${n}_x.sql"; done
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$u/scripts/run_rollback.sh"
  printf '%s\n' 'import sys' 'sys.exit(0)' > "$u/tool/apply_migration.py"
  printf '%s\n' '#!/usr/bin/env bash' 'echo 1' > "$u/bin/psql"
  chmod +x "$u/bin/psql" "$u/scripts/run_rollback.sh"
  cp "$0" "$u/tool/sweep_rollbacks.sh"
  out=$(bash "$u/tool/sweep_rollbacks.sh" --db-url postgresql://x/y --runner "$u/scripts/run_rollback.sh" --applier "$u/tool/apply_migration.py" --psql "$u/bin/psql" --report "$u/r.tsv" 2>&1)
  if printf '%s' "$out" | grep -q 'REAPPLY: 2 ok, 0 failed, 0 with no forward file'; then pass=$((pass+1)); echo "PASS  sw14 a name with a number in the middle and a range name both resolve to their forward files"; else failn=$((failn+1)); echo "FAIL  sw14 forward resolution: $(printf '%s' "$out" | grep -E '^(REAPPLY|ROLLBACK)')"; fi
  rm -rf "$u"
  rm -rf "$t"
  echo "---"; echo "pass=$pass fail=$failn"
  [ "$failn" -eq 0 ]
}

if [ "$SELF_TEST" = 1 ]; then self_test; exit $?; fi
[ -n "$DB_URL" ] || { echo "::error::sweep_rollbacks.sh needs ROLLBACK_DB_URL or --db-url; it never defaults to the variable that points at production"; exit 2; }
sweep "$DB_URL" "$RUNNER" "$APPLIER" "$REPORT"
rc=$?
[ "$FAIL_ON_ERROR" = 1 ] && exit $rc
exit 0
