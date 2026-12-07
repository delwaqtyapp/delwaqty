#!/usr/bin/env bash
# Blocked-migrations guard: a file under supabase/blocked/ must never also exist
# under supabase/migrations/, and the chain must never widen its glob to read
# supabase/blocked/. Both are ways the split can be undone by accident, and the
# day it happens is the day someone is in a hurry.
#
# supabase/superseded/ has the same shape of guard for the same reason.
set -euo pipefail
cd "$(dirname "$0")/.."
rc=0

# 1. No blocked file may share a name with a chain file.
if [ -d supabase/blocked ]; then
  while IFS= read -r f; do
    base="$(basename "$f")"
    if [ -f "supabase/migrations/$base" ]; then
      echo "blocked guard: $base is in supabase/blocked/ AND in supabase/migrations/ - one of them must go"
      rc=1
    fi
  done < <(find supabase/blocked -maxdepth 1 -name '*.sql' | sort)
else
  echo "blocked guard: supabase/blocked/ is absent - nothing to check"
fi

# 2. Nothing that walks the chain may point at supabase/blocked.
for f in tool/apply_migration_chain.py tool/check_sql_parse.py tool/apply_migration.py; do
  [ -f "$f" ] || continue
  if grep -n "supabase/blocked\|'blocked'\|\"blocked\"" "$f" >/dev/null 2>&1; then
    echo "blocked guard: $f names supabase/blocked - the chain must not read that directory"
    grep -n "supabase/blocked\|'blocked'\|\"blocked\"" "$f" | sed 's/^/    /'
    rc=1
  fi
done

if [ "$rc" -eq 0 ]; then echo "blocked guard: ok"; fi
exit "$rc"
