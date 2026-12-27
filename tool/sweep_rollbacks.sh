#!/usr/bin/env bash
# Run every rollback in the tree, descending from the newest, and then prove the chain still builds.
#
# Measured 2026-12-26 on master c869451e: 320 rollback files, 23 of them named in a test or tool, and
# none executed by the DB job - the chain applies supabase/migrations and nothing else. So 297 rollbacks
# had never been run once. A rollback is what someone reaches for when production is broken; one that
# has never run is a plan, not a tool.
#
# Both figures are re-derivable, and the command is the definition:
#   ls supabase/rollback/*.sql | wc -l
#   and, for each of those basenames, whether the name appears in any test/**, tool/**, scripts/**,
#   supabase/tests/** or .github/workflows/* file. A figure without its command is a rumour.
#
# THIS IS A REPORT, NOT A GATE. It exits 0 when the sweep ran, whatever the rollbacks did, because a
# job that reddens forty rollbacks on its first night must not be able to block tomorrow's queue.
#
# THE DESCENT, AND WHY THERE IS NO REAPPLY IN IT. Rollbacks run newest first and NOTHING is put back
# between them, so each file meets the database exactly as it stood right after its own migration ran -
# the state its author was looking at, and the state a person rolling back from the top is in.
#
# The first version reapplied each migration immediately after rolling it back, and that was wrong in a
# way that produced a false finding: 1408's rollback drops public._fulfillment_open_baskets(uuid), and
# 1415's forward migration calls that helper from a trigger, so under rollback-then-reapply the drop met
# a dependent that only existed because the harness had just put it back. The rollback was judged in a
# state nobody is ever in. Descending removes the whole class: a dependency refusal now means this
# rollback cannot run in the state its own migration left, which is a fact about the rollback.
#
# THE ASCENT is one operation at the bottom: build the chain from empty again, into a fresh database,
# and require it to succeed. That is a stronger property than "each file can be reapplied immediately
# after itself", and it is the property the next deploy depends on. A stopped descent skips it, because
# a database in the middle of a descent says nothing about whether the chain builds.
#
# Stated limits, because a report that hides them is a report you cannot size:
#   * A rollback that fails because a LATER migration is still applied is a failure, not excused. The
#     descent means later migrations are already gone by the time it runs, so a failure here is about
#     this file.
#   * The sweep runs on a disposable database built by the chain job. It proves the rollback runs against
#     a database in that state, not against production's.
#   * A failed rollback STOPS the descent, and the summary says how many files were not swept. The
#     descent is a sequence; carrying on past a failure means the next file meets a database that is not
#     the state its migration left, and numbers taken from it would not be measurements.
#   * A rollback with no forward migration in the tree is counted as a GAP. Nothing reapply-related
#     depends on it any more, but a rollback whose migration cannot be found is a tree that disagrees
#     with itself, and the count is the size of that.
set -uo pipefail

SELF_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SELF_DIR/.." && pwd)
DB_URL="${ROLLBACK_DB_URL:-}"
RUNNER="$ROOT/scripts/run_rollback.sh"
REPORT=""
ASCEND=""
FAIL_ON_ERROR=0
SELF_TEST=0

usage() {
  echo "usage: tool/sweep_rollbacks.sh --db-url URL [--runner PATH] [--ascend CMD] [--report PATH] [--fail-on-error] | --self-test" >&2
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --db-url) DB_URL=${2:-}; shift 2 ;;
    --runner) RUNNER=${2:-}; shift 2 ;;
    --ascend) ASCEND=${2:-}; shift 2 ;;
    --report) REPORT=${2:-}; shift 2 ;;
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

forward_resolve() { # <rollback path> -> "kind<TAB>path" per forward migration; nothing if unresolved
  # kind is exact (the name without _rollback), range (a second number larger than the first, with
  # every number in it present) or number (one migration with the same number, different name).
  local base lo hi rest cand f d exact n present
  base=$(basename "$1")
  [[ $base =~ ^([0-9]+)_(.*)_rollback\.sql$ ]] || return 0
  lo=${BASH_REMATCH[1]}
  rest=${BASH_REMATCH[2]}
  # The forward file is the rollback's own name without _rollback, which is the rule the tree follows -
  # including names whose middle is a number, like 910_704_repair_align_prod. Deriving the name by
  # splitting off a second number got that one wrong and reported a real forward file as missing.
  exact="$ROOT/supabase/migrations/${lo}_${rest}.sql"
  if [ -f "$exact" ]; then printf 'exact\t%s\n' "$exact"; return 0; fi
  # Two rollbacks do not name their forward file: 569's forward is ..._per_merchant.sql, and 505_512
  # restores eight migrations, not one. A second number LARGER than the first is a range only if every
  # number in it is present: 900_1500_notarange with 901-905 in the tree is not a range, and treating
  # it as one reported a rollback with no forward migration as fine. That is the direction a triage
  # list must never fail in, so an incomplete window resolves to nothing and counts as a gap.
  hi=$lo
  if [[ $rest =~ ^([0-9]+)_ ]]; then
    cand=${BASH_REMATCH[1]}
    [ "$((10#$cand))" -gt "$((10#$lo))" ] && hi=$cand
  fi
  if [ "$((10#$hi))" -gt "$((10#$lo))" ]; then
    present=0
    n=$((10#$lo))
    while [ "$n" -le "$((10#$hi))" ]; do
      if ls "$ROOT"/supabase/migrations/"$n"_*.sql >/dev/null 2>&1; then present=$((present+1)); fi
      n=$((n+1))
    done
    if [ "$present" -ne "$(( 10#$hi - 10#$lo + 1 ))" ]; then return 0; fi
    kind=range
  else
    kind=number
  fi
  for f in "$ROOT"/supabase/migrations/*.sql; do
    [ -f "$f" ] || continue
    d=$(basename "$f" | sed -n 's/^\([0-9][0-9]*\)_.*/\1/p')
    [ -n "$d" ] || continue
    if [ "$((10#$d))" -ge "$((10#$lo))" ] && [ "$((10#$d))" -le "$((10#$hi))" ]; then
      printf '%s\t%s\t%s\n' "$kind" "$d" "$f"
    fi
  done | sort -n -k2
}

sweep() { # <db url> <runner> <report path or empty> <ascent command or empty> -> prints the report
  local url=$1 runner=$2 report=$3 ascend=$4
  local applied=0 failed=0 gaps=0 processed=0 total=0 not_swept=0
  local stopped="" ascent_state="" id file out rc line f resolved kind n first last
  [ -z "$report" ] || : > "$report"
  total=$(ls -1 "$ROOT"/supabase/rollback/*.sql 2>/dev/null | wc -l)
  # Newest first, by the number in the filename. Nothing is put back between files.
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
      stopped="rollback $id failed"
      rm -f "$out"
      break
    fi
    applied=$((applied+1))
    line="ROLLBACK $id applied"
    resolved=$(forward_resolve "$file")
    if [ -z "$resolved" ]; then
      gaps=$((gaps+1))
      line="$line (no forward migration in the tree for $id)"
    else
      # What the fallback resolved, on the rollback's own line: an exact name needs no explanation, a
      # range or a same-number match does, because that is where a wrong answer would hide.
      kind=$(printf '%s' "$resolved" | cut -f1 | head -1)
      if [ "$kind" = "range" ]; then
        n=$(printf '%s\n' "$resolved" | wc -l)
        first=$(printf '%s' "$resolved" | head -1 | cut -f2)
        last=$(printf '%s' "$resolved" | tail -1 | cut -f2)
        line="$line (forward: range $first..$last, $n migration(s))"
      elif [ "$kind" = "number" ]; then
        line="$line (forward: $(printf '%s' "$resolved" | head -1 | cut -f3 | sed 's#.*/##') resolved by number, not by name)"
      fi
    fi
    echo "$line"
    [ -z "$report" ] || printf '%s\t%s\n' "$id" "${line#ROLLBACK $id }" >> "$report"
    rm -f "$out"
  done < <(ls -1 "$ROOT"/supabase/rollback/*.sql 2>/dev/null | sort -t/ -k1 | awk -F/ '{print $NF"\t"$0}' | sort -rn -k1 | cut -f2)
  not_swept=$((total - processed))

  # The ascent: the chain, from empty, once. Not run when the descent stopped - a database in the
  # middle of a descent says nothing about whether the chain builds - and not run when no command was
  # given, which is stated rather than assumed to be a pass.
  if [ -n "$stopped" ]; then
    ascent_state="skipped - the descent stopped"
  elif [ -z "$ascend" ]; then
    ascent_state="not run - no ascent command was given"
  else
    out=$(mktemp)
    bash -c "$ascend" > "$out" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ]; then
      ascent_state="ok"
    else
      why=$(first_error "$out")
      [ -n "$why" ] || why="exit $rc and no output"
      ascent_state="failed: $why"
    fi
    rm -f "$out"
  fi

  # One value per line, so the workflow parses a field rather than a sentence: a reason that contains
  # a number cannot be read as the count when the count has its own line.
  echo "ROLLBACKS: $processed file(s) swept, $applied applied, $failed failed"
  echo "GAPS: $gaps rollback(s) with no forward migration"
  echo "NOT SWEPT: $not_swept of $total file(s)"
  if [ -n "$stopped" ]; then
    echo "SWEEP: stopped - $stopped"
    echo "The descent is a sequence: past a failure the next file meets a database that is not the state its migration left, so the sweep stops rather than measuring the rest against it."
  else
    echo "SWEEP: complete"
  fi
  echo "ASCENT: $ascent_state"
  echo "This is a report: exit 0 whatever the rollbacks did. The failing list is the triage input."
  [ "$failed" -eq 0 ] || return 1
  [ "$gaps" -eq 0 ] || return 1
  [ "$not_swept" -eq 0 ] || return 1
  [ "$ascent_state" = "ok" ] || return 1
  return 0
}

self_test() {
  local t pass=0 failn=0 out rc
  t=$(mktemp -d)
  mkdir -p "$t/tool" "$t/scripts" "$t/supabase/rollback" "$t/supabase/migrations"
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
    'case "$1" in *200_*) printf "psql: ERROR: cannot roll back 200 (50%% of rows)\033[31m\r\n" >&2; exit 3 ;; *) exit 0 ;; esac' \
    > "$t/scripts/run_rollback.sh"
  chmod +x "$t/scripts/run_rollback.sh"
  cp "$0" "$t/tool/sweep_rollbacks.sh"
  local common="--db-url postgresql://x/y --runner $t/scripts/run_rollback.sh --ascend true --report $t/report.tsv"

  out=$(bash "$t/tool/sweep_rollbacks.sh" $common 2>&1); rc=$?
  if [ "$rc" = 0 ]; then pass=$((pass+1)); echo "PASS  sw1 a sweep with a failing rollback still exits 0"; else failn=$((failn+1)); echo "FAIL  sw1 sweep exited $rc"; fi
  if printf '%s' "$out" | grep -q 'ROLLBACKS: 3 file(s) swept, 2 applied, 1 failed'; then pass=$((pass+1)); echo "PASS  sw2 the descent stops at the first failure, and counts what it swept"; else failn=$((failn+1)); echo "FAIL  sw2 summary wrong: $out"; fi
  if printf '%s' "$out" | grep -q 'ROLLBACK 200 failed: psql: ERROR: cannot roll back 200'; then pass=$((pass+1)); echo "PASS  sw3 a failure names the file and its first error line"; else failn=$((failn+1)); echo "FAIL  sw3 the failure line is missing"; fi
  if printf '%s' "$out" | grep -q '^SWEEP: stopped - rollback 200 failed'; then pass=$((pass+1)); echo "PASS  sw4 a failed rollback stops the descent"; else failn=$((failn+1)); echo "FAIL  sw4 the sweep continued after a failure"; fi
  if printf '%s' "$out" | grep -q '^NOT SWEPT: 1 of 4 file(s)'; then pass=$((pass+1)); echo "PASS  sw5 it says how many files were not swept, on its own line"; else failn=$((failn+1)); echo "FAIL  sw5 the not-swept line is wrong: $(printf '%s' "$out" | grep '^NOT SWEPT')"; fi
  if printf '%s' "$out" | grep -q '^ASCENT: skipped - the descent stopped'; then pass=$((pass+1)); echo "PASS  sw6 a stopped descent skips the ascent"; else failn=$((failn+1)); echo "FAIL  sw6 ascent state: $(printf '%s' "$out" | grep '^ASCENT')"; fi
  if printf '%s' "$out" | grep -q '^GAPS: 1 rollback(s) with no forward migration'; then pass=$((pass+1)); echo "PASS  sw7 a rollback with no forward migration is counted as a gap"; else failn=$((failn+1)); echo "FAIL  sw7 gap count: $(printf '%s' "$out" | grep '^GAPS')"; fi
  if grep -q 'no forward migration in the tree' "$t/report.tsv"; then pass=$((pass+1)); echo "PASS  sw8 the gap is named in the report, not only counted"; else failn=$((failn+1)); echo "FAIL  sw8 the gap is missing from the report"; fi
  if grep -q 'cannot roll back 200 (50% of rows)' "$t/report.tsv"; then pass=$((pass+1)); echo "PASS  sw9 a percent sign in the error text survives the report"; else failn=$((failn+1)); echo "FAIL  sw9 the error text was mangled: $(grep 200 "$t/report.tsv")"; fi
  if ! grep -q $'\033' "$t/report.tsv" && ! grep -q $'\r' "$t/report.tsv"; then pass=$((pass+1)); echo "PASS  sw10 no escape sequence or carriage return reaches the report"; else failn=$((failn+1)); echo "FAIL  sw10 a control sequence survived into the report"; fi
  # sw11: a clean descent runs the ascent, and a failing ascent is not clean.
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$t/scripts/run_rollback_ok.sh"
  chmod +x "$t/scripts/run_rollback_ok.sh"
  out=$(bash "$t/tool/sweep_rollbacks.sh" --db-url postgresql://x/y --runner "$t/scripts/run_rollback_ok.sh" --ascend true 2>&1)
  if printf '%s' "$out" | grep -q '^ROLLBACKS: 4 file(s) swept, 4 applied, 0 failed' && printf '%s' "$out" | grep -q '^SWEEP: complete'; then pass=$((pass+1)); echo "PASS  sw11 a clean descent reports complete with no reapply step"; else failn=$((failn+1)); echo "FAIL  sw11 clean descent: $out"; fi
  # --fail-on-error is the only thing that makes a non-clean run exit non-zero; the sweep itself
  # exits 0 so it can never block the queue.
  out=$(bash "$t/tool/sweep_rollbacks.sh" --db-url postgresql://x/y --runner "$t/scripts/run_rollback_ok.sh" --ascend true --fail-on-error 2>&1); rc=$?
  if [ "$rc" = 1 ] && printf '%s' "$out" | grep -q '^GAPS: 1 rollback(s)'; then pass=$((pass+1)); echo "PASS  sw12 a gap alone keeps the run from being clean"; else failn=$((failn+1)); echo "FAIL  sw12 exit was $rc with one gap and no failures"; fi
  out=$(bash "$t/tool/sweep_rollbacks.sh" --db-url postgresql://x/y --runner "$t/scripts/run_rollback_ok.sh" --ascend false --fail-on-error 2>&1); rc=$?
  if printf '%s' "$out" | grep -q '^ASCENT: failed' && [ "$rc" = 1 ]; then pass=$((pass+1)); echo "PASS  sw13 --fail-on-error exits non-zero on a clean descent with a failed ascent"; else failn=$((failn+1)); echo "FAIL  sw13 failing ascent: $(printf '%s' "$out" | grep '^ASCENT')"; fi
  out=$(bash "$t/tool/sweep_rollbacks.sh" --db-url postgresql://x/y --runner "$t/scripts/run_rollback_ok.sh" --fail-on-error 2>&1); rc=$?
  if printf '%s' "$out" | grep -q '^ASCENT: not run - no ascent command was given' && [ "$rc" = 1 ]; then pass=$((pass+1)); echo "PASS  sw14 no ascent command is stated, not assumed to be a pass"; else failn=$((failn+1)); echo "FAIL  sw14 missing ascent: $(printf '%s' "$out" | grep '^ASCENT')"; fi
  # sw15: the forward file is the rollback's own name without _rollback, even when the name has a
  # number in the middle (910_704_repair_align_prod), and a second number larger than the first is a
  # range (505_512 restores eight migrations).
  local u
  u=$(mktemp -d)
  mkdir -p "$u/tool" "$u/scripts" "$u/supabase/rollback" "$u/supabase/migrations"
  : > "$u/supabase/rollback/500_123_fix_rollback.sql"
  : > "$u/supabase/migrations/500_123_fix.sql"
  : > "$u/supabase/rollback/600_603_x_rollback.sql"
  for n in 600 601 602 603; do : > "$u/supabase/migrations/${n}_x.sql"; done
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' > "$u/scripts/run_rollback.sh"
  chmod +x "$u/scripts/run_rollback.sh"
  cp "$0" "$u/tool/sweep_rollbacks.sh"
  out=$(bash "$u/tool/sweep_rollbacks.sh" --db-url postgresql://x/y --runner "$u/scripts/run_rollback.sh" --ascend true --report "$u/r.tsv" 2>&1)
  if printf '%s' "$out" | grep -q '^GAPS: 0 rollback(s)'; then pass=$((pass+1)); echo "PASS  sw15 a name with a number in the middle and a range name both resolve to their forward files"; else failn=$((failn+1)); echo "FAIL  sw15 forward resolution: $(printf '%s' "$out" | grep -E '^(GAPS|ROLLBACK)')"; fi
  if printf '%s' "$out" | grep -q 'forward: range 600..603, 4 migration(s)'; then pass=$((pass+1)); echo "PASS  sw16 a range says what it resolved, on the rollback's own line"; else failn=$((failn+1)); echo "FAIL  sw16 range note: $(printf '%s' "$out" | grep '^ROLLBACK 600')"; fi
  # sw17: a second number larger than the first is NOT a range unless every number in it is present.
  # 900_1500_notarange with 901-905 in the tree has no forward migration and must be a gap.
  : > "$u/supabase/rollback/900_1500_notarange_rollback.sql"
  for n in 901 902 903 904 905; do : > "$u/supabase/migrations/${n}_other.sql"; done
  out=$(bash "$u/tool/sweep_rollbacks.sh" --db-url postgresql://x/y --runner "$u/scripts/run_rollback.sh" --ascend true 2>&1)
  if printf '%s' "$out" | grep -q '^GAPS: 1 rollback(s)' && printf '%s' "$out" | grep -q 'ROLLBACK 900 applied (no forward migration in the tree for 900)'; then pass=$((pass+1)); echo "PASS  sw17 an incomplete window is a gap, not a pass"; else failn=$((failn+1)); echo "FAIL  sw17 notarange window: $(printf '%s' "$out" | grep -E '^(GAPS|ROLLBACK 900)')"; fi
  rm -rf "$u" "$t"
  echo "---"; echo "pass=$pass fail=$failn"
  [ "$failn" -eq 0 ]
}

if [ "$SELF_TEST" = 1 ]; then self_test; exit $?; fi
[ -n "$DB_URL" ] || { echo "::error::sweep_rollbacks.sh needs ROLLBACK_DB_URL or --db-url; it never defaults to the variable that points at production"; exit 2; }
sweep "$DB_URL" "$RUNNER" "$REPORT" "$ASCEND"
rc=$?
[ "$FAIL_ON_ERROR" = 1 ] && exit $rc
exit 0
