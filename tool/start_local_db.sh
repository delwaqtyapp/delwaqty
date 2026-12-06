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
  docker network prune -f >/dev/null 2>&1 || true
  echo "reclaim: networks pruned"
}

main() {
  if ! probe; then
    echo "::error::the port probe cannot tell what holds 54320-54323, so a retry would be a guess about a state nobody measured. Failing instead of guessing."
    return 1
  fi

  local attempt started=0
  for attempt in 1 2 3; do
    reclaim
    if supabase db start "$@"; then
      started=1
      break
    fi
    echo "supabase db start failed (attempt $attempt of 3)"
    if ! probe; then
      # A probe that failed is not a start that flaked. Retrying from here would turn
      # "the probe says something is wrong" into "eventually the probe stopped
      # complaining", which is how a real fault becomes a green job. Stop, and let the
      # probe's own output be the reason.
      echo "::error::the start failed and then the port probe could not run, so this job stops here rather than retrying a state nobody measured"
      exit 1
    fi
    sleep 5
  done
  [ "$started" = 1 ]
}

main "$@"
