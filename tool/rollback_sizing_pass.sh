#!/usr/bin/env bash
# Run every rollback in supabase/rollback/ against a chain-built database and
# record which ones refuse.
#
# This is a sizing instrument, not a gate: it answers "is #1174's rollback one
# broken file or the first of a family" with a live run rather than a lint. It
# runs the rollbacks in DESCENDING numeric order, because that is the state a
# production rollback actually runs against - every later migration applied -
# and after each rollback it re-applies that migration to put the database back
# where the next one expects it.
#
# A re-apply that refuses is recorded separately: docs/migration-deployment.md
# says every rollback verifies the restored state before ending, so a rollback
# that leaves the database unable to accept its own migration again is a finding
# about the rollback, not noise from this pass.
set -uo pipefail

DB="${DB:-postgresql://postgres:postgres@localhost:54322/postgres}"
OUT="${OUT:-/tmp/rollback-sizing}"
mkdir -p "$OUT"
: > "$OUT/refused.txt"
: > "$OUT/restore_refused.txt"
: > "$OUT/summary.txt"

ok=0; refused=0; restore_refused=0; total=0

for rb in $(ls supabase/rollback/*_rollback.sql | sort -t/ -k3 -Vr); do
  base=$(basename "$rb" _rollback.sql)
  mig="supabase/migrations/${base}.sql"
  log="$OUT/${base}.log"
  total=$((total + 1))

  if psql "$DB" -v ON_ERROR_STOP=1 -q -f "$rb" > "$log" 2>&1; then
    ok=$((ok + 1))
    printf 'OK      %s\n' "$base" | tee -a "$OUT/summary.txt"
  else
    refused=$((refused + 1))
    line=$(grep -m1 -E 'ERROR|FATAL' "$log" || true)
    printf 'REFUSED %s :: %s\n' "$base" "$line" | tee -a "$OUT/summary.txt"
    printf '%s|%s\n' "$base" "$line" >> "$OUT/refused.txt"
    continue
  fi

  if [ -f "$mig" ]; then
    if ! psql "$DB" -v ON_ERROR_STOP=1 -q -f "$mig" >> "$log" 2>&1; then
      restore_refused=$((restore_refused + 1))
      line=$(grep -m1 -E 'ERROR|FATAL' "$log" | tail -1 || true)
      printf 'RESTORE-REFUSED %s :: %s\n' "$base" "$line" | tee -a "$OUT/summary.txt"
      printf '%s|%s\n' "$base" "$line" >> "$OUT/restore_refused.txt"
    fi
  fi
done

echo
echo "SUMMARY total=$total ok=$ok refused=$refused restore_refused=$restore_refused"
echo "refused list:"; cat "$OUT/refused.txt"
echo "restore-refused list:"; cat "$OUT/restore_refused.txt"
