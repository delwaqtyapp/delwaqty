#!/usr/bin/env bash
# Migration transaction lint: migrations numbered 470 and up must not contain top-level
# transaction control (BEGIN; COMMIT; ROLLBACK; END; ABORT; SAVEPOINT; PREPARE TRANSACTION; and
# the prepared forms). The applier (tool/apply_migration.py) wraps each file in its own
# transaction with the registry insert, so a file that commits on its own commits whatever it
# ran even when it is probed inside a rolled-back wrapper (471 was applied that way once).
#
# THE CHECK IS THE APPLIER'S OWN PARSER, NOT A GREP. A grep's vocabulary is narrower than
# Postgres's: it misses `END;`, which is COMMIT, and `COMMIT WORK;` and `BEGIN TRANSACTION;`,
# so a file could pass this gate and be refused at apply time. Two vocabularies for one
# question is how the gate and the thing it gates drift apart. Four migrations at 1302-1305
# were written with `BEGIN;` this week and this gate is what caught them.
#
# Older files are grandfathered at 470: 60 files in the tree carry top-level control, the
# highest is 453, and they are history rather than a licence.
set -euo pipefail
files=()
for f in supabase/migrations/[0-9]*.sql; do
  n="$(basename "$f" | sed 's/_.*//')"
  [ "$n" -ge 470 ] 2>/dev/null || continue
  files+=("$f")
done
if [ "${#files[@]}" -eq 0 ]; then
  echo "migration txn lint: no migration at 470 or above; nothing to check"
  exit 0
fi
exec python3 tool/apply_migration.py --check-transactions "${files[@]}"
