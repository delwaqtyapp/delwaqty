#!/usr/bin/env bash
# Start the local Supabase stack for a CI job, without a retry that makes it worse.
#
# The failure this replaces, on 5c8c1310d's pgTAP job: docker refused to bind
# 0.0.0.0:54322 three times on a fresh hosted runner, and after each failure the
# job's own probe printed "no listener on 54320-54323". Nothing was listening and
# docker still said the port was taken, which means the reservation was inside the
# daemon - the endpoint left behind by the attempt before it. The loop retried the
# start without ever releasing that endpoint, so attempts two and three collided
# with attempt one, and the retry turned one infrastructure hiccup into three.
#
# So: probe, reclaim, then start.
#
# 1. probe reports what holds 54320-54323, from both the host's listening sockets
#    and the containers docker knows about, because those two disagreed in the log
#    above. It has three outcomes and prints a different line for each - nothing
#    holds them, these hold them, or the probe itself could not run. The probe it
#    replaces printed "none" for the third case too, which turns "unknown" into
#    "nothing" and makes every diagnosis built on it fiction.
# 2. reclaim removes this project's containers and prunes the network before every
#    attempt. `supabase stop` stops containers; it does not remove them or the
#    endpoint holding the port.
# 3. start, at most three times. The tests are never retried: a start is
#    infrastructure and a test result is evidence, and retrying evidence until it
#    agrees with you is how a red stops meaning anything.
#
# If the probe cannot tell what holds the ports, this exits instead of retrying. A
# retry at that point is a guess about a state nobody measured.
#
# The runner is a fresh VM per job (ubuntu-latest), so nothing here belongs to
# another job: the only containers that can match are this job's own leftovers.
#
# Migrations are not applied by the CLI. `supabase db start` walks the directory in
# filename order, and that walk is text: a four-digit migration sorts between
# 000_baseline.sql and 215_*.sql and is applied before every three-digit one. So the
# files are staged out of the way for the start, put back, and applied by
# tool/apply_migration_chain.py, which orders by number. The database is otherwise the
# one the CLI builds - same stack, same extensions, same roles.
#
# Usage: tool/start_local_db.sh [args passed to `supabase db start`]

set -uo pipefail

probe() {
  local listeners containers
  if ! listeners="$(ss -ltn 2>&1)"; then
    echo "PROBE UNREADABLE: ss could not list listening sockets: ${listeners:-no output}"
    return 1
  fi
  listeners="$(printf '%s\n' "$listeners" | awk 'NR > 1 && $4 ~ /:5432[0-3]$/ { print $4 }')"

  if ! containers="$(docker ps -a --format '{{.Names}}\t{{.Ports}}' 2>&1)"; then
    echo "PROBE UNREADABLE: docker ps could not list containers: ${containers:-no output}"
    return 1
  fi
  containers="$(printf '%s\n' "$containers" | awk -F'\t' '$2 ~ /:5432[0-3]->/ { print $1 " (" $2 ")" }')"

  if [ -z "$listeners" ] && [ -z "$containers" ]; then
    echo "probe: nothing holds 54320-54323 - no host listener, no container publishing one"
    return 0
  fi
  echo "probe: 54320-54323 are held by:"
  [ -n "$listeners" ] && printf '%s\n' "$listeners" | sed 's/^/  host listener: /'
  [ -n "$containers" ] && printf '%s\n' "$containers" | sed 's/^/  container: /' 
  return 0
}

# Containers publishing any of our four ports, asked of docker rather than of the
# host. This is the half the listener probe cannot see: on job 147356835548 docker
# refused to bind 0.0.0.0:54322 three times while `ss` showed nothing listening,
# because the reservation lived in the daemon, behind an endpoint left by the
# attempt before it. `docker ps --format {{.Ports}}` only reports published
# mappings, so the filter used here is docker's own publish filter, not a text match.
publishers() {
  docker ps -a --format '{{.Names}}' \
    --filter 'publish=54320' --filter 'publish=54321' \
    --filter 'publish=54322' --filter 'publish=54323' 2>/dev/null || true
}

reclaim() {
  local names
  # Removing containers is safe on a fresh runner and destructive on a laptop. The
  # script is for the runner, so it says so and stops rather than guessing which
  # machine it is on.
  if [ "${CI:-}" != "true" ]; then
    echo "reclaim: CI is not true, so this is not a runner; nothing is removed"
    return 0
  fi
  names="$(docker ps -aq --filter 'name=^supabase_' 2>/dev/null || true)"
  if [ -n "$names" ]; then
    echo "reclaim: removing $(printf '%s\n' "$names" | wc -l) container(s) this project left behind"
    printf '%s\n' "$names" | xargs -r docker rm -f >/dev/null 2>&1 \
      || echo "reclaim: could not remove every container; carrying on so the start decides"
  else
    echo "reclaim: no supabase container to remove"
  fi
  # A container that publishes one of these ports but is not named supabase_* is the
  # case the old reclaim walked past: it survived, and the retry collided with it.
  local foreign
  foreign="$(publishers)"
  if [ -n "$foreign" ]; then
    echo "reclaim: removing container(s) publishing 54320-54323 that are not this project's: $(printf '%s ' $foreign)"
    printf '%s\n' "$foreign" | xargs -r docker rm -f >/dev/null 2>&1 \
      || echo "reclaim: could not remove every foreign publisher; the start loop will refuse to retry into it"
  fi
  supabase stop --no-backup >/dev/null 2>&1 || true
  docker network prune -f >/dev/null 2>&1 || true
  echo "reclaim: networks pruned"
}

MIGRATIONS_DIR="supabase/migrations"
# The target is fixed and the credentials travel beside it, not inside it. libpq
# reads PGUSER and PGPASSWORD from the environment, so nothing is interpolated
# into the URL and no password value can change what the host is - the previous
# attempt composed the password into the userinfo, where a value containing @
# ends the userinfo and makes the next field the host. A URL that cannot vary is
# a URL that cannot be walked past.
DB_URL="postgresql://127.0.0.1:54322/postgres"
DB_USER="${CHAIN_DB_USER:-postgres}"
DB_PASSWORD="${CHAIN_DB_PASSWORD:-postgres}"
# Second line of defence: if interpolation is ever reintroduced, a value outside
# this set is refused before it can matter. The variable is named, the value is not.
case "$DB_USER" in
  *[!A-Za-z0-9_.-]*) echo "::error::refusing CHAIN_DB_USER: it contains a character outside [A-Za-z0-9_.-]. Nothing was applied."; exit 1 ;;
esac
case "$DB_PASSWORD" in
  *[!A-Za-z0-9_.-]*) echo "::error::refusing CHAIN_DB_PASSWORD: it contains a character outside [A-Za-z0-9_.-]. Nothing was applied."; exit 1 ;;
esac
export PGUSER="$DB_USER"
export PGPASSWORD="$DB_PASSWORD"
if [ -n "${CHAIN_TARGET:-}" ] && [ "$CHAIN_TARGET" != "$DB_URL" ]; then
  echo "::error::refusing CHAIN_TARGET='$CHAIN_TARGET': the chain target is fixed at $DB_URL and cannot be supplied as a URL. Nothing was applied."
  exit 1
fi
stage_dir=""

stage_migrations() {
  local f count=0
  stage_dir="$(mktemp -d)"
  for f in "$MIGRATIONS_DIR"/*.sql; do
    [ -e "$f" ] || continue
    mv "$f" "$stage_dir"/
    count=$((count + 1))
  done
  echo "stage: held $count migration file(s) out of the CLI's filename walk"
}

restore_migrations() {
  local f
  [ -n "$stage_dir" ] || return 0
  for f in "$stage_dir"/*.sql; do
    [ -e "$f" ] || continue
    mv "$f" "$MIGRATIONS_DIR"/
  done
  rmdir "$stage_dir" 2>/dev/null || true
  stage_dir=""
  echo "stage: put the migration files back"
}

require_local_target() {
  # The composition above is the guard; this is the assertion that it stayed true.
  # It is an equality test against a literal, not a pattern, so there is nothing in
  # it for a caller to match accidentally.
  if [ "$DB_URL" = "postgresql://127.0.0.1:54322/postgres" ]; then return 0; fi
  echo "::error::refusing target '$DB_URL': it is not the composed local target. Nothing was applied."
  return 1
}

apply_chain() {
  # Numeric order, one transaction per file, the same batch the production applier
  # writes. It refuses to run without pglast, because the transaction-control check
  # is a parse of each file rather than a scan of its text.
  require_local_target || return 1
  python3 tool/apply_migration_chain.py --target "$DB_URL"
}

main() {
  if ! probe; then
    echo "::error::the port probe cannot tell what holds 54320-54323, so a retry would be a guess about a state nobody measured. Failing instead of guessing."
    return 1
  fi

  local attempt started=0
  # The trap is what makes a failed start leave the tree whole: the files are the
  # repository's, not a scratch copy, and a job that ends with them in /tmp is a job
  # whose next step reads a tree that is missing a migration.
  stage_migrations
  trap restore_migrations EXIT
  for attempt in 1 2 3; do
    reclaim
    # The retry is only worth making if the state changed. If docker still has a
    # container publishing one of these ports, the next start collides with the same
    # holder and attempts two and three are attempt one again - which is what three
    # identical "failed to bind 0.0.0.0:54322" lines were. Stop and name the holder
    # instead of spending two more attempts to learn the same thing.
    local still
    still="$(publishers)"
    if [ -n "$still" ]; then
      echo "::error::54320-54323 are still published by $(printf '%s ' $still) after reclaim, so another start would collide with the same holder. Stopping instead of retrying."
      return 1
    fi
    if supabase db start "$@"; then
      started=1
      break
    fi
    echo "supabase db start failed (attempt $attempt of 3)"
    probe || echo "::warning::the probe could not run after attempt $attempt, so this failure has no diagnosis"
    sleep 5
  done
  restore_migrations
  trap - EXIT
  [ "$started" = 1 ] || return 1
  apply_chain
}

main "$@"
