#!/bin/bash
# pg-pilot: apply all migrations in lexicographic order (like `supabase db start`).
# Usage: ./run_migrations.sh [start-after-file]
# Stops on first failure (ON_ERROR_STOP=1) and reports the failing file.
set -u
ROOT=/home/hatch/workspace/pg-pilot
MIG=$ROOT/supabase/migrations
LOG=$ROOT/logs/migrate.log
PSQL="su postgres -c \"/usr/lib/postgresql/17/bin/psql -h 127.0.0.1 -p 54322 -d postgres -v ON_ERROR_STOP=1 -X -q\""
: > "$LOG"
n=0
for f in $(ls "$MIG"/*.sql | sort); do
  name=$(basename "$f")
  n=$((n+1))
  t0=$(date +%s%N)
  if ! su postgres -c "/usr/lib/postgresql/17/bin/psql -h 127.0.0.1 -p 54322 -d postgres -v ON_ERROR_STOP=1 -X -q -1 -f '$f'" >> "$LOG" 2>&1; then
    t1=$(date +%s%N)
    echo "FAIL [$n] $name after $(( (t1-t0)/1000000 ))ms — see $LOG (tail):"
    tail -15 "$LOG"
    exit 1
  fi
  t1=$(date +%s%N)
  echo "ok [$n] $name $(( (t1-t0)/1000000 ))ms"
done
echo "ALL MIGRATIONS APPLIED: $n files"
