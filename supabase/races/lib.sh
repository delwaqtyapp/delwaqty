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
        echo "refusing to run a race against $(_race_redact "$DB"): it reaches '$host', and these commit rows and are local-only" >&2
        ;;
    esac
  done <<< "$(_race_url_hosts "$DB")"
  if [ "$seen" -eq 0 ]; then
    echo "refusing to run a race against $(_race_redact "$DB"): no host could be read from it, and these commit rows and are local-only" >&2
    exit 2
  fi
  [ "$ok" -eq 1 ] || exit 2
  # One directory per invocation, created by mktemp: a predictable path under a
  # shared /tmp can be pre-created by another local user, and two runs writing the
  # same files overwrite each other's evidence - including the sale id the POS race
  # compares. mktemp -d makes it 0700 and owned by this user, and the name is not
  # guessable, so redirection cannot land in a file someone else prepared.
  local base="${RACE_LOG_DIR:-${TMPDIR:-/tmp}}"
  mkdir -p "$base" 2>/dev/null || true
  LOG="$(mktemp -d "$base/races-$(basename "$0" .sh)-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")" \
    || { echo "cannot create a log directory under $base" >&2; exit 2; }
  # Every runner names its run, not just 428: a marker row that says which
  # invocation wrote it is the only thing that lets cleanup prove it owns the rows
  # it is about to delete.
  RUN_ID="${RUN_ID:-$(date -u +%Y%m%dT%H%M%SZ)-$$}"
  FAILED=0
}

# _race_decode <text>: percent-decode. A host written as %6cocalhost reaches
# localhost, so the check has to read the decoded value or it is checking a
# different string than the one the connection uses.
_race_decode() { printf '%b' "${1//%/\\x}"; }

# _race_redact <url>: the URL with the password masked.
#
# A refusal that prints the caller's connection string prints their password too,
# into a terminal, a CI log, or a file somebody else can read, and a credential in
# a log is a credential that has to be rotated. The message is about where the
# connection goes, so the host stays and the credential does not. Both places a
# password can appear are masked: the user-info of the authority, and a password=
# in the query string.
_race_redact() {
  local url="$1"
  url="$(printf '%s' "$url" | sed -E 's#(://[^:/@]*):[^@]*@#\1:***@#')"
  url="$(printf '%s' "$url" | sed -E 's#([?&]password=)[^&]*#\1***#Ig')"
  printf '%s' "$url"
}

# _race_url_hosts <url>: every host this URL can connect to, one per line - each
# host in the authority, then every host= and hostaddr= in the query string, which
# overrides it.
_race_url_hosts() {
  local rest auth host q pair
  rest="${1#*://}"
  q=""
  case "$rest" in *\?*) q="${rest#*\?}" ;; esac
  rest="${rest%%\?*}"
  rest="${rest%%#*}"
  auth="${rest%%/*}"
  host="${auth##*@}"
  # libpq takes a comma-separated host list and tries each in turn, so reading only
  # the text before the first colon left every host after the first unread: with
  # localhost:1,db.example:5432 the guard passed and the session went to db.example.
  local IFS=',' h
  for h in $host; do
    case "$h" in
      \[*\]*) h="${h#\[}"; h="${h%%\]*}" ;;
      *)      h="${h%%:*}" ;;
    esac
    _race_decode "$h"; printf '\n'
  done
  local IFS='&'
  for pair in $q; do
    case "$pair" in
      # hostaddr is a destination in its own right: libpq connects to the address
      # even when the authority names localhost.
      host=*|hostaddr=*)
        local IFS=','
        for h in ${pair#*=}; do _race_decode "$h"; printf '\n'; done
        local IFS='&'
        ;;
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

# race_claim <key>: hold the fixture set for this invocation, or refuse.
#
# These fixtures are committed rows with fixed ids, so two invocations against the
# same database are not two tests, they are one test and one wrecking crew: the
# second fails its setup on the first's rows and then deletes them on the way out,
# because its cleanup selects by fixture id and not by run. A marker row cannot fix
# that for the fixtures that are identified by id rather than by a marker, so the
# exclusion is the claim itself - a session-level advisory lock held by a psql
# process for the whole run, taken before anything is written.
#
# try, not wait: a second invocation should say why it stopped rather than hang
# behind the first for as long as the first takes.
race_claim() {
  local key="race-fixtures:$1" probe="$LOG/claim"
  : > "$probe"
  psql "$DB" -X -q -t -A -v ON_ERROR_STOP=1 -c \
    "select case when pg_try_advisory_lock(hashtext('$key')) then 'held' else 'busy' end; \
     select pg_sleep(3600);" > "$probe" 2>&1 &
  CLAIM_PID=$!
  local waited=0
  while [ "$waited" -lt 100 ]; do
    if grep -q 'held' "$probe" 2>/dev/null; then return 0; fi
    if grep -q 'busy' "$probe" 2>/dev/null; then
      echo "refusing to run: another invocation holds the $1 fixtures in this database" >&2
      kill "$CLAIM_PID" 2>/dev/null || true
      exit 2
    fi
    sleep 0.1
    waited=$((waited + 1))
  done
  echo "refusing to run: could not claim the $1 fixtures (no answer from $(_race_redact "$DB"))" >&2
  kill "$CLAIM_PID" 2>/dev/null || true
  exit 2
}

# race_release: drop the claim. Called from the exit trap, after cleanup.
race_release() {
  [ -n "${CLAIM_PID:-}" ] || return 0
  kill "$CLAIM_PID" 2>/dev/null || true
  wait "$CLAIM_PID" 2>/dev/null || true
  CLAIM_PID=""
}

# race_cleanup <file> <section> <label>: cleanup whose status is read.
#
# Three things the previous shape got wrong. It ran the deletes one statement at a
# time, so a failure halfway left the earlier ones committed and the later ones not
# - partial state that reads as a completed cleanup. It discarded the output and the
# exit status, so a run that could not restore the database reported success. And it
# ran the same file the verdict runs, so a failing assertion stopped it before it
# deleted anything. One transaction, ON_ERROR_STOP, and a failure that counts as a
# failure:
race_cleanup() {
  local out rc
  out="$( { race_prologue; section "$1" "$2"; } \
    | psql "$DB" -X -q -1 -v ON_ERROR_STOP=1 -v run_id="$RUN_ID" -f - 2>&1 )"
  rc=$?
  printf '%s\n' "$out" > "$LOG/$3.out"
  # An orphaned marker is a failed run's leftovers, cleaned up deliberately. It is
  # named and it fails the step once: a run that walked past a stale marker would be
  # reporting success over state it did not establish.
  if printf '%s\n' "$out" | grep -q 'MARKER ORPHANED'; then
    printf '%s\n' "$out" | grep 'MARKER ORPHANED' | sed 's/^/  /'
    echo "  MARKER ORPHANED: a previous run's fixtures were left behind and are being removed; that run did not finish"
    FAILED=$((FAILED + 1))
  fi
  if [ "$rc" -ne 0 ]; then
    echo "  CLEANUP FAILED: $3 did not remove the fixtures, so the database is not in the state this run started from"
    printf '%s\n' "$out" | tail -15 | sed 's/^/    /'
    FAILED=$((FAILED + 1))
    return 1
  fi
  ok "$3 (fixtures removed)"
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
