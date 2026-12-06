#!/usr/bin/env bash
# Shared by supabase/races/*_race.sh. Sourced, never run directly.
#
# A race is not a test file, it is a choreography of two sessions whose order is
# the whole content of the test. That is why these files cannot run in the
# single-session loop over supabase/tests - and why excluding them from that loop
# was never the same as running them somewhere else. Until this directory
# existed, nothing ran them at all.
#
# What makes a run here a real race:
#   * two psql processes, not two statements in one session;
#   * the first session holds its transaction open across a pg_sleep, so the
#     second is guaranteed to be blocked on the lock rather than merely likely to
#     arrive second;
#   * both exit statuses are checked, so a "pass" cannot come from both sessions
#     dying quietly;
#   * the verify section asserts the state the race must leave, and the cleanup
#     section runs even when the race failed.

race_init() {
  DB="${1:-}"
  if [ -z "$DB" ]; then
    echo "usage: $(basename "$0") <postgres url>" >&2
    exit 2
  fi
  case "$DB" in
    *localhost*|*127.0.0.1*) : ;;
    *) echo "refusing to run a race against $DB: these commit rows and are local-only" >&2; exit 2 ;;
  esac
  LOG="${RACE_LOG_DIR:-/tmp/races}/$(basename "$0" .sh)"
  mkdir -p "$LOG"
  FAILED=0
}

# section <file> <name>: the lines between "-- == <name> ==" and the next marker.
section() {
  awk -v want="$2" '
    /^-- == / { n=$3; gsub(/=/, "", n); if (n == want) { on=1; next } else if (on) { exit } }
    on { print }
  ' "$1"
}

fail() {
  echo "  FAIL: $1"
  FAILED=$((FAILED + 1))
}

ok() { echo "  ok: $1"; }

# run_section <file> <section> <label>: one session, must succeed.
run_section() {
  section "$1" "$2" | psql "$DB" -X -q -v ON_ERROR_STOP=1 -f - > "$LOG/$3.out" 2>&1 \
    && ok "$3 ($4)" || { fail "$3 ($4)"; tail -15 "$LOG/$3.out" | sed 's/^/    /'; }
}

# start_section <file> <section> <label>: one session in the background, holding
# whatever lock it takes until its own commit.
start_section() {
  section "$1" "$2" | psql "$DB" -X -q -v ON_ERROR_STOP=1 -f - > "$LOG/$3.out" 2>&1 &
  RACE_PID=$!
  RACE_LABEL=$3
  RACE_WHAT=$4
}

# finish_section: wait for the background session and require it to have passed.
finish_section() {
  if wait "$RACE_PID"; then ok "$RACE_LABEL ($RACE_WHAT)"; else
    fail "$RACE_LABEL ($RACE_WHAT)"; tail -15 "$LOG/$RACE_LABEL.out" | sed 's/^/    /'
  fi
}

# The head start is what makes the overlap deterministic rather than hopeful: the
# winner is inside its transaction and asleep by the time the second session
# starts, so the second one waits on the lock instead of racing the insert.
HEAD_START="${RACE_HEAD_START:-1.5}"

race_done() {
  if [ "$FAILED" -gt 0 ]; then
    echo "  $FAILED check(s) failed; logs in $LOG"
    exit 1
  fi
  echo "  race passed"
}
