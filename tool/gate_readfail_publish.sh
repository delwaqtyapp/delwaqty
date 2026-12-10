#!/usr/bin/env bash
# gate_readfail_publish.sh <head> - what the dispatch does when it could not read the verdicts.
#
# A read that decides a write has to fail closed in the check as well as in the job. The job going
# red is not enough: the verdict-lanes check at the head is what GitHub counts, and leaving it at an
# earlier success keeps reporting a head as judged by a run that could not tell. So this writes a
# state that is not success.
#
# Not failure. The read failure says nothing about the head, and a GO may name it - a red would
# claim a refusal nobody made, on a head a lane has signed. `action_required` is a conclusion GitHub
# does not count as passing, so the merge waits for a run that can read the verdicts and writes the
# real answer, and it does not read as a refusal.
#
# It creates nothing: if no verdict-lanes run exists at the head there is nothing to correct, and
# the job's own failure is the signal. A run inside a cancelled check suite is left exactly as it
# is, because nothing written into a cancelled suite is counted.
#
# The second argument is when this run began reading the verdicts, and the run's own state is read
# again immediately before the write because of it. A conclusion published after that moment is
# newer than this run's failure to read, and overwriting it would turn a fresh success into
# action_required on a head a lane has just signed: a false block produced by the recovery path
# itself. So the write happens only when the run has not moved since the read that failed.
set -uo pipefail
head=${1:-}
read_started=${2:-}
if [ -z "$head" ]; then echo "no head given, so there is no check run to correct"; exit 1; fi
if [ -z "$read_started" ]; then
  echo "::error::no time was given for when this run began reading the verdicts, so a conclusion at this head cannot be told apart from one published after the read failed. Refusing to write blind."
  exit 1
fi
: "${GITHUB_TOKEN:?}" "${GITHUB_REPOSITORY:?}"
api="https://api.github.com/repos/$GITHUB_REPOSITORY"
if ! runs_json=$(curl -sS --fail-with-body -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
  "$api/commits/$head/check-runs?check_name=verdict-lanes&filter=all&per_page=100"); then
  echo "::error::could not read the check runs at $head either, so the verdict-lanes state there cannot be corrected: $runs_json"
  exit 1
fi
existing=$(printf '%s' "$runs_json" | jq -r '[.check_runs[]? | select(.name=="verdict-lanes" and (.app.slug=="github-actions"))] | sort_by(.started_at) | last | .id // empty')
if [ -z "$existing" ]; then
  if [ "${3:-}" = "--create" ]; then
    # The pull_request event is the only one allowed to create a run at a head; both publishers
    # refuse to create outside it. So a read failure there has to leave a run behind, or the head
    # is blocked by an absent context that no later comment and no dispatch can supply: a recovery
    # path that cannot create the thing it recovers from.
    body=$(mktemp)
    jq -n --arg h "$head" '{name:"verdict-lanes", head_sha:$h, status:"in_progress",
      output:{title:("merge gate: the verdicts at " + ($h[0:12]) + " could not be read"),
              summary:"This run could not read the verdict comments on this pull request, so it cannot say what this head carries: a GO may or may not name it. The run is left unfinished rather than failed, because a red here would claim a refusal nobody made, and unfinished blocks the merge until a run that can read the verdicts completes it. Re-run the gate, or post the verdict again, to complete it."}}' > "$body"
    if ! resp=$(curl -sS --fail-with-body -X POST -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
      "$api/check-runs" -d @"$body"); then
      echo "::error::could not create a verdict-lanes run at $head after the failed read: $resp"
      rm -f "$body"; exit 1
    fi
    rm -f "$body"
    echo "no verdict-lanes run existed at $head, so one is created unfinished: the verdicts could not be read, and a run that can read them completes it"
    exit 0
  fi
  echo "no verdict-lanes run exists at $head, so there is nothing to correct and nothing is created"
  exit 1
fi
suite=$(printf '%s' "$runs_json" | jq -r --arg id "$existing" '.check_runs[]? | select((.id|tostring)==$id) | .check_suite.id // empty')
if [ -n "$suite" ]; then
  if ! suite_json=$(curl -sS --fail-with-body -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
    "$api/check-suites/$suite"); then
    echo "::error::could not read check suite $suite for verdict-lanes $existing at $head, so its state cannot be corrected: $suite_json"
    exit 1
  fi
  if [ "$(printf '%s' "$suite_json" | jq -r '.conclusion // empty')" = "cancelled" ]; then
    echo "verdict-lanes $existing at $head is in cancelled suite $suite; nothing written to it can be counted, leaving it exactly as it is"
    exit 0
  fi
fi
# The run's own state, read here rather than taken from the list above: the list was read before the
# suite check, and the question this answers is whether the run has moved since the read that failed.
if ! run_json=$(curl -sS --fail-with-body -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
  "$api/check-runs/$existing"); then
  echo "::error::could not read check run $existing at $head immediately before correcting it: $run_json"
  exit 1
fi
run_concl=$(printf '%s' "$run_json" | jq -r '.conclusion // empty')
run_done=$(printf '%s' "$run_json" | jq -r '.completed_at // empty')
if [ -n "$run_done" ] && [[ "$run_done" > "$read_started" ]]; then
  echo "verdict-lanes $existing at $head concluded ${run_concl:-nothing} at $run_done, after this run began reading the verdicts at $read_started; that conclusion is newer than this run's failed read, so it is left exactly as it is"
  exit 0
fi
conclusion=action_required
# The mutant removes the whole point of this file, so the self-test can be shown to go red without
# it. Set only by --mutants; nothing in a real run sets MUTANT.
if [ "${MUTANT:-none}" = "readfail_success" ]; then conclusion=success; fi
body=$(mktemp)
jq -n --arg c "$conclusion" '{status:"completed", conclusion:$c, output:{title:"merge gate: the verdicts at this head could not be read", summary:"This run could not read the verdict comments on this pull request, so it cannot say what this head carries: a GO may or may not name it. The check is left in a state GitHub does not count as passing rather than failed, because a red here would claim a refusal nobody made. Re-run the gate to write the real verdict for this head."}}' > "$body"
if ! resp=$(curl -sS --fail-with-body -X PATCH -H "Authorization: Bearer $GITHUB_TOKEN" -H "Accept: application/vnd.github+json" \
  "$api/check-runs/$existing" -d @"$body"); then
  echo "::error::could not correct verdict-lanes $existing at $head: $resp"
  rm -f "$body"
  exit 1
fi
rm -f "$body"
echo "verdict-lanes $existing at $head is no longer at success: this run could not read the verdicts, so the check now reads $conclusion"
