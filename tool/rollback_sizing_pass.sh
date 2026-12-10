#!/usr/bin/env bash
# Run rollbacks in supabase/rollback/ against a chain-built database and record
# what each one did. A sizing instrument, not a gate.
#
# Order: DESCENDING numeric, because that is the state a production rollback
# actually runs against - every later migration applied - and after each rollback
# the migration is re-applied so the next one starts where it expects.
#
# Every file gets one line, ok or refused, because the clean files are evidence
# too: a run that only lists failures cannot tell you whether it ran at all.
# Lines are appended as each file finishes, never collected in memory, so a job
# killed at file 180 still hands over the 179 results before it.
#
# STOP ON ANY FAILURE, BY DESIGN. A rollback that fails partway has already
# mutated the database, and so has a re-apply that refuses. Carrying on would
# measure the next sample against a database drifting away from the baseline the
# first sample was measured against, and the output would look like N
# independent measurements when it is one measurement and N-1 samples of a
# mutated tree. So the pass stops at the first sample it cannot undo, names the
# file and the reason, and exits non-zero. The results file is the evidence of
# how far it got.
#
# UNMAPPED ROLLBACKS STOP THE PASS TOO. The forward migration is found by exact
# basename, and that mapping is not total: 569's rollback pairs with
# 569_merchant_settlement_model_per_merchant.sql, and combined rollbacks such as
# 505_512_geo_boundaries_villages_rollback.sql have no single forward file at
# all. A rollback whose forward file cannot be named has not been undone, so the
# next sample would start from a tree missing whatever it deleted. It is reported
# as unmapped and the pass stops rather than treating it as restored.
#
# Range: --start N --end M (or START/END in the environment) limit the sweep to
# migration numbers in [N, M], which is how a long sweep is split. The flags and
# the environment variables are the same two numbers; the workflow sets the
# variables and a person at a shell can use either. The script prints an
# elapsed/projected line after every file so a caller can see at file ten
# whether the whole sweep fits.
set -uo pipefail

DB="${DB:-postgresql://postgres:postgres@localhost:54322/postgres}"
OUT="${OUT:-/tmp/rollback-sizing}"
START="${START:-0}"
END="${END:-999999}"

while [ $# -gt 0 ]; do
  case "$1" in
    --start) START="${2:?--start needs a number}"; shift 2 ;;
    --end)   END="${2:?--end needs a number}"; shift 2 ;;
    -h|--help)
      echo "usage: $0 [--start N] [--end M]   (also START= END= in the environment)"
      exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 64 ;;
  esac
done

case "$START" in ''|*[!0-9]*) echo "START must be a number, got '$START'" >&2; exit 64 ;; esac
case "$END"   in ''|*[!0-9]*) echo "END must be a number, got '$END'" >&2; exit 64 ;; esac

mkdir -p "$OUT"
RESULTS="$OUT/results.txt"
touch "$RESULTS"

begin=$(date +%s)
count=0

stop() {
  local kind="$1" base="$2" why="$3"
  printf '%s %s: %s\n' "$base" "$kind" "$why" >> "$RESULTS"
  echo
  echo "STOPPED at $base ($kind): $why"
  echo "The baseline can no longer be assumed to match the chain build, so the"
  echo "pass stops rather than measuring the rest against a drifted database."
  echo "--- results ($count files, range $START..$END) ---"
  cat "$RESULTS"
  echo "--- end ---"
  exit 2
}

for rb in $(ls supabase/rollback/*_rollback.sql | sort -t/ -k3 -Vr); do
  base=$(basename "$rb" _rollback.sql)
  num=${base%%_*}
  case "$num" in ''|*[!0-9]*) continue ;; esac
  if [ "$num" -lt "$START" ] || [ "$num" -gt "$END" ]; then continue; fi

  mig="supabase/migrations/${base}.sql"
  log="$OUT/${base}.log"
  count=$((count + 1))

  if ! psql "$DB" -v ON_ERROR_STOP=1 -q -f "$rb" > "$log" 2>&1; then
    line=$(grep -m1 -E 'ERROR|FATAL' "$log" || true)
    stop refused "$base" "$line"
  fi
  printf '%s ok\n' "$base" >> "$RESULTS"

  # Put the database back where the next rollback expects it. No forward file
  # means this rollback has not been undone, which is a stop rather than a note.
  if [ ! -f "$mig" ]; then
    stop unmapped "$base" "no forward migration at $mig (exact-basename mapping; a renamed or combined rollback needs an explicit pair)"
  fi
  if ! psql "$DB" -v ON_ERROR_STOP=1 -q -f "$mig" >> "$log" 2>&1; then
    line=$(grep -m1 -E 'ERROR|FATAL' "$log" || true)
    stop reapply-refused "$base" "$line"
  fi

  now=$(date +%s)
  elapsed=$((now - begin))
  # awk rather than bc: bc is not present on every runner, and a missing bc
  # printed two errors per file and a zero projection while the pass carried on.
  read -r mean proj < <(awk -v e="$elapsed" -v c="$count" 'BEGIN{printf "%.1f %.0f", e/c, e/c*210}')
  printf 'ELAPSED files=%d seconds=%d mean=%ss projected_total_for_210=%ss\n' \
    "$count" "$elapsed" "$mean" "$proj"
done

echo
echo "--- results ($count files, range $START..$END) ---"
cat "$RESULTS"
echo "--- end ---"
