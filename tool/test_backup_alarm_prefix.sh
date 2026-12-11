#!/usr/bin/env bash
# Runs the prefix-selection block of .github/workflows/backup-absence-alarm.yml against fixture
# listings. The block is extracted from the workflow as shipped rather than copied here, so this
# test cannot drift away from the code it is testing.
#
# The case that matters: a child prefix of db-backups/ that is not a dump stamp sorts after every
# stamp, and the step takes the last sorted prefix. Before the filter, `db-backups/_alarm/` won
# that sort and the alarm reported on a directory that is not a dump.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
WF=.github/workflows/backup-absence-alarm.yml
block=$(mktemp) || exit 1
trap 'rm -f "$block"' EXIT
python3 - "$WF" >"$block" <<'PY' || { echo "cannot extract the block from $WF"; exit 1; }
import sys
s = open(sys.argv[1]).read()
i = s.index("          mapfile -t all_prefixes")
j = s.index("          # The object inside it, read rather than assumed")
sys.stdout.write(s[i:j])
PY
[ -s "$block" ] || { echo "the extracted block is empty"; exit 1; }

run() {
  LISTING="$1" GITHUB_STEP_SUMMARY=/dev/null bash -c '
    set -euo pipefail
    listing=$LISTING
    . '"$block"'
    printf "newest=%s stamp=%s\n" "$newest" "$stamp"
  '
}

pass=0
fail=0
check() { # check <name> <wanted rc> <wanted newest> <listing>
  local name=$1 want_rc=$2 want_newest=$3 listing=$4 out rc want_stamp
  want_stamp=${want_newest#db-backups/}
  want_stamp=${want_stamp%/}
  out=$(run "$listing" 2>&1)
  rc=$?
  if [ "$rc" = "$want_rc" ] && { [ "$want_rc" != 0 ] || [ "$out" = "newest=$want_newest stamp=$want_stamp" ]; } \
     && { [ "$want_rc" = 0 ] || printf '%s' "$out" | grep -q '::error'; }; then
    echo "ok   $name"
    pass=$((pass + 1))
  else
    echo "FAIL $name: rc=$rc (wanted $want_rc), newest='$out' (wanted '$want_newest')"
    fail=$((fail + 1))
  fi
}

check "two dumps: the later stamp wins" 0 "db-backups/20261211T041436Z/" \
  $'db-backups/20261210T174022Z/\ndb-backups/20261211T041436Z/'

check "a marker under db-backups/ does not win the sort" 0 "db-backups/20261211T041436Z/" \
  $'db-backups/20261210T174022Z/\ndb-backups/20261211T041436Z/\ndb-backups/_alarm/'

check "a non-stamp directory does not win the sort" 0 "db-backups/20261211T041436Z/" \
  $'db-backups/20261211T041436Z/\ndb-backups/notastamp/'

check "a stamp-shaped directory that is not a real date is still a stamp" 0 "db-backups/20269999T999999Z/" \
  $'db-backups/20261211T041436Z/\ndb-backups/20269999T999999Z/'

check "tab-separated listing, as the aws CLI prints it" 0 "db-backups/20261211T041436Z/" \
  $'db-backups/20261210T174022Z/\tdb-backups/20261211T041436Z/'

check "nothing but a marker: red, and it says why" 1 "" \
  'db-backups/_alarm/'

check "empty listing: red with the no-prefix message" 1 "" \
  ''

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
