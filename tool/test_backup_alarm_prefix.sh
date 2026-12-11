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
    printf "newest=%s stamp=%s ignored=%s\n" "$newest" "$stamp" "${ignored_row:-}"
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
  # The ignored row is asserted on its own below; here the answer under test is which prefix won.
  got=${out%% ignored=*}
  if [ "$rc" = "$want_rc" ] && { [ "$want_rc" != 0 ] || [ "$got" = "newest=$want_newest stamp=$want_stamp" ]; } \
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

# THE ONES THAT LOOK LIKE A STAMP AND ARE NOT ONE. Each of these sorts above the real dump by
# string, and each used to win: month 13, day 99, and a day that does not exist in its month.
# A shape filter cannot tell them apart from a dump; a round trip can.
check "month 13 does not win the sort" 0 "db-backups/20261211T041436Z/" \
  $'db-backups/20261211T041436Z/\ndb-backups/20261399T995959Z/'

check "day 99 does not win the sort" 0 "db-backups/20261211T041436Z/" \
  $'db-backups/20261211T041436Z/\ndb-backups/20261299T995959Z/'

check "the 31st of November does not win the sort" 0 "db-backups/20261211T041436Z/" \
  $'db-backups/20261211T041436Z/\ndb-backups/20261131T000000Z/'

check "a stamp-shaped name that is not a real date is not a dump" 0 "db-backups/20261211T041436Z/" \
  $'db-backups/20261211T041436Z/\ndb-backups/20269999T999999Z/'

check "only a month-13 stamp: red, because no real dump is present" 1 "" \
  'db-backups/20261399T995959Z/'

check "a leap day that does exist is still a dump" 0 "db-backups/20280229T000000Z/" \
  $'db-backups/20261211T041436Z/\ndb-backups/20280229T000000Z/'

check "tab-separated listing, as the aws CLI prints it" 0 "db-backups/20261211T041436Z/" \
  $'db-backups/20261210T174022Z/\tdb-backups/20261211T041436Z/'

check "nothing but a marker: red, and it says why" 1 "" \
  'db-backups/_alarm/'

check "empty listing: red with the no-prefix message" 1 "" \
  ''

# THE IGNORED WRITER IS NAMED IN THE SUMMARY, AND ONLY BY ITS FIRST NAME. A green run that
# silently drops a stray writer lets it live in the namespace unmentioned.
ignored=$(run $'db-backups/20261211T041436Z/\ndb-backups/20261399T995959Z/\ndb-backups/20261499T995959Z/' 2>&1)
case $ignored in
  *'ignored=| ignored, not a real stamp | 2 (first: `db-backups/20261399T995959Z/`) |'*)
    if printf '%s' "$ignored" | grep -q '20261499T995959Z'; then
      echo "FAIL the ignored row prints more than the first name"
      fail=$((fail + 1))
    else
      echo "ok   the summary names the ignored writer, count and first name only"
      pass=$((pass + 1))
    fi ;;
  *)
    echo "FAIL the ignored row is missing or wrong: $ignored"
    fail=$((fail + 1)) ;;
esac

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
