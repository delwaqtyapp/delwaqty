#!/usr/bin/env bash
# gate_publish_guard.sh <pr> <gate output file> -> 0 publish, 1 publish nothing.
# gate_publish_guard.sh --self-test -> the four behaviours below, with the fetch stubbed.
#
# A carry read from the pull request body is a claim about a body. The gate reads that body once, at
# the start of a run, and nothing re-reads it before the verdict-lanes check is published. So a body
# edited while the run is in flight - the CARRY-FROM line removed, or pointed at another commit -
# leaves the run publishing a conclusion about a body that no longer exists, and because the
# edited-triggered run sits in a different concurrency group (merge-gate.yml puts the event name in
# the group on purpose) the stale run can publish last and overwrite the correct answer.
#
# This is the one place that check lives. Both publish steps call it: `gate` (pull_request,
# issue_comment) and `gate-dispatch` (workflow_dispatch). Two copies of a safety check is the same
# defect as two readers of one thing, and the next person to edit it will edit one of them.
#
# It fires only when the carry came from the body. A carry passed with --carry-from is not a claim
# about any body, so there is nothing to re-read. It refuses to publish rather than publishing a
# failure: a failure here would itself be a claim about a body the run never saw, and the
# edited-triggered run will publish the answer for the body as it stands.
#
# The fetch is a parameter (GATE_GUARD_FETCH, a command that takes the pull request number and
# prints the body) so the refusal can be tested without a live pull request. A guard whose only
# evidence is the case where nothing needed doing is a guard nobody has seen refuse.
set -uo pipefail

# The same reader the gate uses for the body line (tool/merge_gate.sh carry_line), so the two cannot
# disagree about what the body says.
carry_line() {
  sed -n 's/^[*_`[:space:]-]*CARRY-FROM[*_]*:[*_`[:space:]]*\([0-9a-fA-F]\{40\}\)[*_`[:space:]]*$/\1/p' | head -1 | tr 'A-F' 'a-f'
}

# carry_this_run_read <gate output file> -> the body-backed carry the gate started with, or nothing.
carry_this_run_read() {
  sed -n 's/^carry: CARRY-FROM \([0-9a-f]\{40\}\), read from the pull request body$/\1/p' "$1" | head -1
}

fetch_body() {
  if [ -n "${GATE_GUARD_FETCH:-}" ]; then
    "$GATE_GUARD_FETCH" "$1"
    return
  fi
  local api="https://api.github.com/repos/${GITHUB_REPOSITORY:?gate_publish_guard: GITHUB_REPOSITORY is not set}"
  curl -sS -H "Authorization: Bearer ${GITHUB_TOKEN:?gate_publish_guard: GITHUB_TOKEN is not set}" \
    -H "Accept: application/vnd.github+json" "$api/pulls/$1" | jq -r '.body // ""'
}

guard() {
  local pr=$1 out=$2 start body now
  start=$(carry_this_run_read "$out")
  if [ -z "$start" ]; then
    echo "guard: this run carries nothing from the pull request body, so there is no body to re-read"
    return 0
  fi
  body=$(fetch_body "$pr")
  if [ -z "$body" ]; then
    # An unreadable body is not "unchanged". The run cannot show the body it judged is still the
    # body, so it does not get to publish.
    echo "guard: could not read the body of #$pr, so this run cannot show that the carry it judged is still the carry. Publishing nothing."
    return 1
  fi
  now=$(printf '%s\n' "$body" | carry_line)
  if [ "$now" != "$start" ]; then
    echo "guard: the body said CARRY-FROM $start when this run read it, and says '${now:-nothing}' now. This run judged a body that no longer exists, so it publishes nothing; the edited-triggered run publishes the answer for the body as it stands."
    return 1
  fi
  echo "guard: the body still says CARRY-FROM $start, so this run may publish"
  return 0
}

self_test() {
  local tmp rc pass=0 fail=0
  tmp=$(mktemp -d)
  printf 'carry: CARRY-FROM 2222222222222222222222222222222222222222, read from the pull request body\n' > "$tmp/out_body.txt"
  printf 'carry: 2222222222222222222222222222222222222222 -> abc, comparison says ahead\n' > "$tmp/out_flag.txt"
  printf '#!/usr/bin/env bash\nprintf "CARRY-FROM: 2222222222222222222222222222222222222222\\n"\n' > "$tmp/same.sh"
  printf '#!/usr/bin/env bash\nprintf "no carry here any more\\n"\n' > "$tmp/gone.sh"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$tmp/empty.sh"
  chmod +x "$tmp"/*.sh

  GATE_GUARD_FETCH="$tmp/same.sh" guard 1 "$tmp/out_body.txt" > "$tmp/o1" 2>&1; rc=$?
  if [ "$rc" = 0 ] && grep -q 'still says CARRY-FROM' "$tmp/o1"; then pass=$((pass+1)); echo "PASS  the same carry publishes"
  else fail=$((fail+1)); echo "FAIL  the same carry did not publish (exit $rc): $(cat "$tmp/o1")"; fi

  GATE_GUARD_FETCH="$tmp/gone.sh" guard 1 "$tmp/out_body.txt" > "$tmp/o2" 2>&1; rc=$?
  if [ "$rc" = 1 ] && grep -q 'judged a body that no longer exists' "$tmp/o2"; then pass=$((pass+1)); echo "PASS  a body whose carry changed publishes nothing"
  else fail=$((fail+1)); echo "FAIL  a changed carry published (exit $rc): $(cat "$tmp/o2")"; fi

  GATE_GUARD_FETCH="$tmp/empty.sh" guard 1 "$tmp/out_body.txt" > "$tmp/o3" 2>&1; rc=$?
  if [ "$rc" = 1 ] && grep -q 'could not read the body' "$tmp/o3"; then pass=$((pass+1)); echo "PASS  an unreadable body publishes nothing"
  else fail=$((fail+1)); echo "FAIL  an unreadable body published (exit $rc): $(cat "$tmp/o3")"; fi

  GATE_GUARD_FETCH="$tmp/gone.sh" guard 1 "$tmp/out_flag.txt" > "$tmp/o4" 2>&1; rc=$?
  if [ "$rc" = 0 ] && grep -q 'carries nothing from the pull request body' "$tmp/o4"; then pass=$((pass+1)); echo "PASS  a flag carry is not re-read at all"
  else fail=$((fail+1)); echo "FAIL  a flag carry was re-read (exit $rc): $(cat "$tmp/o4")"; fi

  rm -rf "$tmp"
  echo "self-test: $pass passed, $fail failed"
  [ "$fail" = 0 ]
}

if [ "${1:-}" = "--self-test" ]; then self_test; exit $?; fi
guard "${1:?gate_publish_guard: the pull request number is required}" \
      "${2:?gate_publish_guard: the gate output file is required}"
