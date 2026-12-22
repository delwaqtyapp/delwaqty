#!/usr/bin/env bash
# Migration transaction lint: migrations numbered 470 and up must not contain
# top-level transaction control (BEGIN; COMMIT; ROLLBACK; START TRANSACTION; ABORT;).
# The applier (tool/apply_migration.py) wraps each file in its own transaction with
# the registry insert; a file that COMMITs on its own commits whatever it ran even
# when it is probed inside a rolled-back wrapper (471 was applied that way once).
# Older files are grandfathered. PL/pgSQL "BEGIN" blocks have no semicolon after
# BEGIN, so they never match.
set -euo pipefail
rc=0
for f in supabase/migrations/[0-9]*.sql; do
  n="$(basename "$f" | sed 's/_.*//')"
  [ "$n" -ge 470 ] 2>/dev/null || continue
  if grep -nEi '^[[:space:]]*(begin|commit|rollback|abort|start[[:space:]]+transaction)[[:space:]]*;' "$f" >/tmp/txn_lint_hit.txt; then
    echo "migration txn lint: $f has top-level transaction control:"
    cat /tmp/txn_lint_hit.txt
    rc=1
  fi
done
[ "$rc" = 0 ] && echo "migration txn lint: ok"
exit $rc
