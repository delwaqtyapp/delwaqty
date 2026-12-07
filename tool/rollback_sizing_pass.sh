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
# Range: --start N --end M limit the sweep to migration numbers in [N, M], which
# is how a long sweep is split. The script prints an elapsed/projected line after
# every file so a caller can see at file ten whether the whole sweep fits.
set -uo pipefail

DB="${DB:-postgresql://postgres:postgres@localhost:54322/postgres}"
OUT="${OUT:-/tmp/rollback-sizing}"
START="${START:-0}"
END="${END:-999999}"
mkdir -p "$OUT"
RESULTS="$OUT/results.txt"
touch "$RESULTS"

begin=$(date +%s)
count=0

for rb in $(ls supabase/rollback/*_rollback.sql | sort -t/ -k3 -Vr); do
  base=$(basename "$rb" _rollback.sql)
  num=${base%%_*}
  case "$num" in ''|*[!0-9]*) continue ;; esac
  if [ "$num" -lt "$START" ] || [ "$num" -gt "$END" ]; then continue; fi

  mig="supabase/migrations/${base}.sql"
  log="$OUT/${base}.log"
  count=$((count + 1))

  if psql "$DB" -v ON_ERROR_STOP=1 -q -f "$rb" > "$log" 2>&1; then
    printf '%s ok\n' "$base" >> "$RESULTS"
    # Put the database back where the next rollback expects it. A re-apply that
    # refuses is a finding about the rollback, kept on its own line.
    if [ -f "$mig" ]; then
      if ! psql "$DB" -v ON_ERROR_STOP=1 -q -f "$mig" >> "$log" 2>&1; then
        line=$(grep -E 'ERROR|FATAL' "$log" | tail -1)
        printf '%s ok but RE-APPLY REFUSED: %s\n' "$base" "$line" >> "$RESULTS"
      fi
    fi
  else
    line=$(grep -m1 -E 'ERROR|FATAL' "$log" || true)
    printf '%s refused: %s\n' "$base" "$line" >> "$RESULTS"
  fi

  now=$(date +%s)
  elapsed=$((now - begin))
  if [ "$count" -gt 0 ]; then
    printf 'ELAPSED files=%d seconds=%d mean=%.1fs projected_total_for_210=%.0fs\n' \
      "$count" "$elapsed" "$(echo "$elapsed / $count" | bc -l)" \
      "$(echo "$elapsed / $count * 210" | bc -l)"
  fi
done

echo
echo "--- results ($count files, range $START..$END) ---"
cat "$RESULTS"
echo "--- end ---"
