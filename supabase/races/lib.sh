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
#   * the first session does its protected work and then holds its transaction
#     open across a pg_sleep, so the second is blocked on the locks the first
#     took rather than merely likely to arrive second. The order matters: a sleep
#     taken before the work leaves two serial transactions that satisfy every
#     assertion without ever contending;
#   * both exit statuses are checked, so a "pass" cannot come from both sessions
#     dying quietly;
#   * the verify section asserts the state the race must leave, and cleanup runs
#     on the way out even when the race failed, with no assertions in it - a
#     cleanup that can fail on a verdict is not cleanup.

race_init() {
  DB="${1:-}"
  if [ -z "$DB" ]; then
    echo "usage: $(basename "$0") <postgres url>" >&2
    exit 2
  fi
  # Local-only, checked on the host the connection will actually reach. The
  # earlier version matched the text of the URL, so a remote database passed by
  # naming localhost anywhere in it - in the database name, the password, or a
  # query value - and the race then committed its fixtures there. Checking a
  # string for a word is not checking where it goes.
  local host ok=1 seen=0
  while IFS= read -r host; do
    [ -n "$host" ] || continue
    seen=1
    case "$(printf '%s' "$host" | tr 'A-Z' 'a-z')" in
      localhost|127.0.0.1|::1) : ;;
      *)
        ok=0
        echo "refusing to run a race against $DB: it reaches '$host', and these commit rows and are local-only" >&2
        ;;
    esac
  done <<< "$(_race_url_hosts "$DB")"
  if [ "$seen" -eq 0 ]; then
    echo "refusing to run a race against $DB: no host could be read from it, and these commit rows and are local-only" >&2
    exit 2
  fi
  [ "$ok" -eq 1 ] || exit 2
  LOG="${RACE_LOG_DIR:-/tmp/races}/$(basename "$0" .sh)"
  mkdir -p "$LOG"
  FAILED=0
}

# _race_decode <text>: percent-decode. A host written as %6cocalhost reaches
# localhost, so the check has to read the decoded value or it is checking a
# different string than the one the connection uses.
_race_decode() { printf '%b' "${1//%/\\x}"; }

# _race_url_hosts <url>: every host this URL can connect to, one per line - the
# authority's, then each host= in the query string, which overrides it.
_race_url_hosts() {
  local rest auth host q pair
  rest="${1#*://}"
  q=""
  case "$rest" in *\?*) q="${rest#*\?}" ;; esac
  rest="${rest%%\?*}"
  rest="${rest%%#*}"
  auth="${rest%%/*}"
  host="${auth##*@}"
  case "$host" in
    \[*\]*) host="${host#\[}"; host="${host%%\]*}" ;;
    *)      host="${host%%:*}" ;;
  esac
  _race_decode "$host"; printf '\n'
  local IFS='&'
  for pair in $q; do
    case "$pair" in
      host=*) _race_decode "${pair#host=}"; printf '\n' ;;
    esac
  done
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

# race_prologue: names this run in the session, so a section can write and check a
# marker row that belongs to THIS run instead of to "the fixture". It is a
# set_config and not a psql variable because psql does not substitute a variable
# inside a $$-quoted block, and every marker write and check in these files is
# inside one. The value is ours (a timestamp and a pid), and a section run by hand
# without it reads 'manual'.
race_prologue() {
  printf "select set_config('race.run_id', '%s', false);\n" "${RUN_ID:-manual}"
}

# psql_section <file> <section> <label>: one session, output in $LOG/<label>.out.
psql_section() {
  { race_prologue; section "$1" "$2"; } \
    | psql "$DB" -X -q -v ON_ERROR_STOP=1 -v run_id="${RUN_ID:-manual}" -f - > "$LOG/$3.out" 2>&1
}

# run_section <file> <section> <label>: one session, must succeed.
run_section() {
  psql_section "$1" "$2" "$3" \
    && ok "$3 ($4)" || { fail "$3 ($4)"; tail -15 "$LOG/$3.out" | sed 's/^/    /'; }
}

# start_section <file> <section> <label>: one session in the background, holding
# whatever lock it takes until its own commit.
start_section() {
  psql_section "$1" "$2" "$3" &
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
