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

reclaim() {
  local names
  names="$(docker ps -aq --filter 'name=^supabase_' 2>/dev/null || true)"
  if [ -n "$names" ]; then
    echo "reclaim: removing $(printf '%s\n' "$names" | wc -l) container(s) this project left behind"
    printf '%s\n' "$names" | xargs -r docker rm -f >/dev/null 2>&1 \
      || echo "reclaim: could not remove every container; carrying on so the start decides"
  else
    echo "reclaim: no supabase container to remove"
  fi
  supabase stop --no-backup >/dev/null 2>&1 || true
  # The reservation that outlives the container is the network endpoint. `docker network
  # prune` removes only networks it considers unused, and a network that still has an
  # endpoint attached is not unused - so prune skips exactly the network holding the port,
  # the probe sees no container and no host listener, and every attempt repeats the first.
  # Remove the project's networks by name, then prune what is left.
  local nets
  nets="$(docker network ls --filter 'name=supabase_network_' --format '{{.Name}}' 2>/dev/null || true)"
  if [ -n "$nets" ]; then
    echo "reclaim: removing project network(s): $(printf '%s' "$nets" | tr '\n' ' ')"
    printf '%s\n' "$nets" | xargs -r docker network rm >/dev/null 2>&1 \
      || echo "reclaim: docker would not remove a project network; the start will decide"
  else
    echo "reclaim: no project network to remove"
  fi
  docker network prune -f >/dev/null 2>&1 || true
  echo "reclaim: networks pruned"
}

# What a retry is worth is decided by whether anything changed. This is the state the
# probe cannot see: docker's own inventory of networks and containers. Two attempts with
# the same inventory are the same attempt.
docker_state() {
  {
    docker network ls --format '{{.Name}}' 2>/dev/null || echo "networks-unreadable"
    docker ps -a --format '{{.Names}} {{.Status}}' 2>/dev/null || echo "containers-unreadable"
  } | sort
}

MIGRATIONS_DIR="supabase/migrations"
DB_URL="${CHAIN_TARGET:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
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

apply_chain() {
  # Numeric order, one transaction per file, the same batch the production applier
  # writes. It refuses to run without pglast, because the transaction-control check
  # is a parse of each file rather than a scan of its text.
  #
  # plpgsql.check_asserts is forced on for the apply, not inherited. It defaults to on,
  # but a default is a property of the PostgreSQL build and of today's role settings,
  # not of this repository, and a migration whose postchecks are ASSERT statements
  # would then report success having verified nothing. The test step forces it the same
  # way (ci.yml, PGOPTIONS), and supabase/tests/000_check_asserts_control_test.sql
  # fails there if the forcing stops taking effect.
  export PGOPTIONS="${PGOPTIONS:+$PGOPTIONS }-c plpgsql.check_asserts=on"
  python3 tool/apply_migration_chain.py --target "$DB_URL"
}

main() {
  if ! probe; then
    echo "::error::the port probe cannot tell what holds 54320-54323, so a retry would be a guess about a state nobody measured. Failing instead of guessing."
    return 1
  fi

  local attempt started=0 prev_state="" state
  # The trap is what makes a failed start leave the tree whole: the files are the
  # repository's, not a scratch copy, and a job that ends with them in /tmp is a job
  # whose next step reads a tree that is missing a migration.
  stage_migrations
  trap restore_migrations EXIT
  for attempt in 1 2 3; do
    reclaim
    state="$(docker_state)"
    if [ "$attempt" -gt 1 ] && [ "$state" = "$prev_state" ]; then
      echo "::error::docker's inventory after reclaim is identical to the one attempt $((attempt - 1)) started from, so attempt $attempt would repeat attempt $((attempt - 1)) exactly. Stopping here instead of spending the same ninety seconds a third time."
      break
    fi
    prev_state="$state"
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
