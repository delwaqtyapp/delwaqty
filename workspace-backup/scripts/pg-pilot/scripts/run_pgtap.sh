#!/bin/bash
# pg-pilot: run the pgTAP suite exactly like CI's pgtap-rls job.
# - ONE psql invocation, ON_ERROR_STOP=1, files in ci.yml order (+749 after 708).
# - Installs pgtap + vendor helpers, seeds commission rules (as CI does).
# - Tees output to logs/pgtap.log; exits 1 if any "not ok" line appears.
# Implementation: builds a runner script (no nested quoting) and runs it as postgres.
set -u
ROOT=/home/hatch/workspace/pg-pilot
LOG=$ROOT/logs/pgtap.log
RUNNER=$ROOT/scripts/_pgtap_inner.sh
SEED="insert into public.commission_rules(entity_type,entity_key,rate,currency,effective_from,is_active) select 'account_type','merchant',3,'EGP',date '2026-01-01',true where not exists (select 1 from public.commission_rules where entity_type='account_type' and entity_key='merchant' and is_active) union all select 'account_type','driver',7,'EGP',date '2026-01-01',true where not exists (select 1 from public.commission_rules where entity_type='account_type' and entity_key='driver' and is_active) union all select 'account_type','provider',7,'EGP',date '2026-01-01',true where not exists (select 1 from public.commission_rules where entity_type='account_type' and entity_key='provider' and is_active);"
{
  echo '#!/bin/bash'
  echo 'PSQL="/usr/lib/postgresql/17/bin/psql -h 127.0.0.1 -p 54322 -d postgres -v ON_ERROR_STOP=1 -X"'
  echo '$PSQL -c "create extension if not exists pgtap;" \'
  python3 -c "
import json
files = json.load(open('$ROOT/logs/test_order.json'))
seed = '''$SEED'''.replace(chr(34), chr(92)+chr(34))
print('  -f \"$ROOT/' + files[0] + '\" \\\\')
print('  -c \"' + seed + '\" \\\\')
for f in files[1:]:
    print('  -f \"$ROOT/' + f + '\" \\\\')
" | sed '$ s/ \\$//'
} > "$RUNNER"
chmod 755 "$RUNNER"
echo "running 155 test files incl. 749 — logging to $LOG"
t0=$(date +%s)
su postgres -c "$RUNNER" > "$LOG" 2>&1
rc=$?
t1=$(date +%s)
echo "psql exit=$rc in $((t1-t0))s"
echo "ok lines:     $(grep -cE '^[[:space:]]*ok ' "$LOG" || true)"
echo "not ok lines: $(grep -cE '^[[:space:]]*(not ok|# Looks like you \(failed|planned\))' "$LOG" || true)"
grep -nE '^[[:space:]]*(not ok|# Looks like you \(failed|planned\))' "$LOG" | head -20
if grep -qE '^[[:space:]]*(not ok|# Looks like you \(failed|planned\))' "$LOG"; then
  echo "RESULT: FAIL"
  exit 1
fi
echo "RESULT: PASS"
exit 0
