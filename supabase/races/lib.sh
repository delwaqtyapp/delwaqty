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
  # Read by the EXIT trap. SETUP_OK gates whether this invocation has fixtures of
  # its own to remove at all; CLEANUP_OK stops the trap repeating a cleanup that
  # already succeeded - a second run of it drops a table that is already gone and
  # turns a passing race into exit 1.
  SETUP_OK=0
  CLEANUP_OK=0
  CLAIM_TAKEN=""
  RACE_FAMILY=""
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
  # The password may contain an @ itself: postgresql://alice:se@cret@db.example/x
  # used to be masked as far as the first @, leaving "cret" in the message. The
  # password runs to the last @ before the path, the query or the fragment, and
  # nothing else in the authority can contain one.
  url="$(printf '%s' "$url" | sed -E 's#(://[^:/@]*):[^/?#]*@#\1:***@#')"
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

# race_claim <family>: take this fixture family for this run, or refuse.
#
# These fixtures are committed rows with fixed ids, so two invocations against the
# same database are not two tests, they are one test and one wrecking crew: the
# second fails its setup on the first's rows and then deletes them on the way out.
# The exclusion is the claim.
#
# The claim is a row with an owner and an expiry, not a lock held by a session.
# A session-held advisory lock needs a client process alive for the whole run, and
# that process is the problem. psql does not print a result until the statement
# after it has finished, so a claim that printed 'held' and then slept printed
# nothing until the sleep ended and every runner timed out waiting for it. And a
# SIGTERM to that client does not end its backend: with
# client_connection_check_interval at its default the server does not notice the
# closed client during pg_sleep, so the lock outlived the runner by up to the hour
# of sleep and the next run was refused by a process that no longer existed. A row
# has neither property. It is written by a statement that returns at once, and it
# is released by a delete, so there is no session to keep alive and nothing to
# signal.
#
# The expiry is what says whether the previous run is gone. A whole race here is
# seconds - the longest single hold is 428's 8s - so five minutes cannot pre-empt a
# live run, and a killed one does not refuse the next for longer than that. A claim
# that is absent is still not proof that prior work stopped; the row-ownership
# markers in the SQL are what protect the rows, and they are checked by cleanup.
race_claim() {
  RACE_FAMILY="$1"
  local out rc answer holder expires
  out="$(psql "$DB" -X -q -t -A -v ON_ERROR_STOP=1 -v family="$1" -v owner="$RUN_ID" -f - 2>&1 <<'SQL'
do $$
begin
  create table if not exists public.zz_race_claim(
    family     text primary key,
    owner      text not null,
    claimed_at timestamptz not null default clock_timestamp(),
    expires_at timestamptz not null);
  revoke all on public.zz_race_claim from public, anon, authenticated;
exception when duplicate_table or unique_violation then null;
end $$;
with taken as (
  insert into public.zz_race_claim(family, owner, expires_at)
  values (:'family', :'owner', clock_timestamp() + interval '5 minutes')
  on conflict (family) do update
     set owner = excluded.owner, claimed_at = clock_timestamp(), expires_at = excluded.expires_at
   where zz_race_claim.owner = excluded.owner
      or zz_race_claim.expires_at < clock_timestamp()
  returning 1
)
select case when exists(select 1 from taken) then 'held'
            else 'busy ' || coalesce((select owner from public.zz_race_claim where family = :'family'), '?')
                 || ' ' || coalesce((select greatest(0, round(extract(epoch from expires_at - clock_timestamp())))::text
                                       from public.zz_race_claim where family = :'family'), '?')
       end;
SQL
)"
  rc=$?
  answer="$(printf '%s\n' "$out" | tail -1)"
  if [ "$rc" -eq 0 ] && [ "$answer" = "held" ]; then
    CLAIM_TAKEN=1
    return 0
  fi
  case "$answer" in
    busy\ *)
      set -- $answer
      holder="${2:-?}"; expires="${3:-?}"
      echo "refusing to run: $holder holds the $RACE_FAMILY fixtures in this database (its claim expires in ${expires}s)" >&2
      ;;
    *)
      echo "refusing to run: could not claim the $RACE_FAMILY fixtures" >&2
      printf '%s\n' "$out" | tail -5 | sed 's/^/    /' >&2
      ;;
  esac
  exit 2
}

# race_release: give the claim back, before or after cleanup.
#
# A delete, not a signal. If it cannot reach the database the claim expires on its
# own within five minutes, which is the whole point of owning it in a row.
race_release() {
  [ -n "${CLAIM_TAKEN:-}" ] || return 0
  if ! psql "$DB" -X -q -v ON_ERROR_STOP=1 -v family="$RACE_FAMILY" -v owner="$RUN_ID" -f - >/dev/null 2>&1 <<'SQL'
delete from public.zz_race_claim where family = :'family' and owner = :'owner';
SQL
  then
    echo "  WARNING: could not release the $RACE_FAMILY claim; it expires within five minutes" >&2
  fi
  CLAIM_TAKEN=""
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
  CLEANUP_OK=1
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
