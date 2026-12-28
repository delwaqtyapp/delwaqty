#!/usr/bin/env bash
# net_call.sh - run one network operation so that a kill leaves evidence of where it was.
#
# THE PROBLEM THIS EXISTS FOR. On 2026-12-22 three network operations in one day produced zero
# bytes for their whole duration and were killed by a lane's timeout, then succeeded on retry:
# merge_pr.sh --pr 2070 silent for 100s and killed, then 55s and the gate passed; git push
# --no-thin silent for 70s and killed, then 48s; git push v245 silent for 100s, killed, and the
# lane deferred - the rational choice, because it could not tell whether the first attempt had
# written anything, and it cost a landing. The damage is not the stall. It is that a stall is
# indistinguishable from work.
#
# So: a line printed BEFORE the call blocks, naming what it is about to do, so a kill leaves
# evidence of where the process was; and a distinct exit code for "killed and wrote nothing",
# so the caller knows whether a retry is safe instead of guessing.
#
# THE RULE, in this file's own words, because it is the part a caller has to remember: when this
# returns 175, retry the same call ONCE, immediately, before deferring. 175 means the child was
# killed by this wrapper's timeout and wrote nothing at all, so the first attempt left no trace,
# and in every observed case the retry succeeded. A second 175 is a finding to report, not a
# reason for a third attempt. When it returns 174, something may have been written - either the
# child produced output before it died, or the caller did not declare the call retry-safe - and
# the caller must find out what landed before repeating it.
#
# WHY --retry-safe IS OPT-IN RATHER THAN INFERRED. "Wrote nothing" is a property of the
# operation, not of the output. A GET that prints nothing before it is killed has not written
# anything; a merge POST that prints nothing may already have been received. Inferring the
# claim from silence would be this wrapper asserting something it cannot see.
#
# WHERE THIS IS WIRED, and where it is only offered. merge_gate.sh's api() runs every one of the
# gate's API calls through it, which is where the observed silence was: 22 calls over minutes
# behind a single bash invocation. A lane's ad-hoc `git push` has no chokepoint - the only hook
# git offers fires before the network starts, so it can announce but not supervise - and this
# script is the documented route for that call, not something that enforces its own use. The
# tools are covered; a lane's shell is not.
#
# Usage: net_call.sh [--label TEXT] [--timeout SECONDS] [--retry-safe] [--live] -- command [args...]
#
# Exit codes:
#   175  killed by the timeout, no output, and the call was declared retry-safe: retry once
#   174  killed by the timeout with output, or without it on a call not declared retry-safe
#   2    usage
#   otherwise the child's own exit code, unchanged
#
# The child's stdout stays on stdout and its stderr stays on stderr, and both are kept in a log so
# "wrote nothing" can be answered after the fact. Whether they are also streamed live while the
# call runs is what --live asks for; by default they are handed back complete when it ends, because
# a caller that captures the answer cannot survive the streaming version. See the block above the
# exec below.

set -uo pipefail

# THE SELF-TEST, and the reason it needs a call that hangs on purpose: a heartbeat that only
# fires when the call is fast proves nothing, and a "killed with no output" code that is never
# produced is a code nobody has seen. Every case below runs this script as a child, so what is
# tested is what a lane runs.
self_test() {
  local failures=0 out err rc dir
  dir=$(mktemp -d "${TMPDIR:-/tmp}/net_call_test.XXXXXX")

  run() { # label, then the wrapper's arguments
    local label="$1"; shift
    out="$dir/out"; err="$dir/err"
    "$0" "$@" >"$out" 2>"$err"
    rc=$?
  }

  # 1. A call that finishes: the heartbeat names it, the child's stdout is untouched, exit 0.
  run fast --label "self-test fast" --timeout 5 --retry-safe -- sh -c 'printf "the child data\n"'
  if [ "$rc" = 0 ] && grep -q "self-test fast - starting" "$err" && [ "$(cat "$out")" = "the child data" ]; then
    echo "self-test ok: a fast call prints its heartbeat, keeps stdout, and exits 0"
  else
    failures=$((failures+1)); echo "self-test FAIL: fast call rc=$rc out=$(cat "$out") err=$(cat "$err")"
  fi

  # 2. A call that hangs in silence: the heartbeat is on the record, the exit code is 175, and
  #    nothing was written. This is the case the whole file exists for.
  run silent --label "self-test silent hang" --timeout 1 --retry-safe -- sleep 5
  if [ "$rc" = 175 ] && grep -q "self-test silent hang - starting" "$err" && [ ! -s "$out" ] && grep -q "retry-safe: retry once" "$err"; then
    echo "self-test ok: a silent hang is killed, the heartbeat is still there, and the code is 175"
  else
    failures=$((failures+1)); echo "self-test FAIL: silent hang rc=$rc out=$(cat "$out") err=$(cat "$err")"
  fi

  # 3. A call that writes before it hangs is NOT retry-safe: 174, never 175.
  run noisy --label "self-test noisy hang" --timeout 1 --retry-safe -- sh -c 'echo working; sleep 5'
  if [ "$rc" = 174 ] && grep -q "working" "$out" && grep -q "not a retry-safe answer" "$err"; then
    echo "self-test ok: a hang that had written output returns 174, not 175"
  else
    failures=$((failures+1)); echo "self-test FAIL: noisy hang rc=$rc out=$(cat "$out") err=$(cat "$err")"
  fi

  # 4. The same silent hang, on a call that did not declare itself retry-safe: 174. The claim
  #    "nothing was written" is not made on the caller's behalf.
  run undeclared --label "self-test undeclared" --timeout 1 -- sleep 5
  if [ "$rc" = 174 ] && grep -q "not declared retry-safe" "$err"; then
    echo "self-test ok: a silent hang on a call not declared retry-safe returns 174"
  else
    failures=$((failures+1)); echo "self-test FAIL: undeclared silent hang rc=$rc err=$(cat "$err")"
  fi

  # 5. A call that fails on its own: the child's code comes through unchanged, so a wrapper in
  #    the path cannot turn a refusal into something else.
  run failing --label "self-test failing" --timeout 5 -- sh -c 'exit 3'
  if [ "$rc" = 3 ]; then
    echo "self-test ok: a child's exit code passes through unchanged"
  else
    failures=$((failures+1)); echo "self-test FAIL: failing call rc=$rc"
  fi

  # 6. The streams stay apart: a caller parsing stdout as JSON must not receive the child's
  #    warnings, and the heartbeat must not land in the data.
  run streams --label "self-test streams" --timeout 5 --retry-safe -- sh -c 'printf "{\"ok\":true}\n"; printf "a warning\n" >&2'
  if [ "$rc" = 0 ] && [ "$(cat "$out")" = '{"ok":true}' ] && grep -q "a warning" "$err" && ! grep -q "starting" "$out"; then
    echo "self-test ok: stdout carries the child's data only, and the heartbeat stays on stderr"
  else
    failures=$((failures+1)); echo "self-test FAIL: streams rc=$rc out=$(cat "$out") err=$(cat "$err")"
  fi

  # 7. THE CALL SITE THIS WAS BUILT FOR. A gate run whose first API call stalls: before
  #    merge_gate.sh's api() went through this wrapper it printed nothing at all for the whole
  #    stall, which is the 100 seconds that cost a merge slot. Now the heartbeat names the
  #    endpoint before it blocks and the kill is reported as retry-safe.
  local gate bin
  gate="$(cd "$(dirname "$0")" && pwd)/merge_gate.sh"
  bin="$dir/hangbin"; mkdir -p "$bin"
  printf '#!/bin/bash\nsleep 300\n' > "$bin/curl"; chmod +x "$bin/curl"
  if [ -f "$gate" ]; then
    PATH="$bin:/usr/local/bin:/usr/bin:/bin" GITHUB_TOKEN=t GATE_API_TIMEOUT=1 \
      bash "$gate" --pr 1600 --repo o/r >"$out" 2>"$err"
    rc=$?
    if grep -q "net: gate api" "$err" && grep -q "killed after 1s with no output" "$err" && [ "$rc" = 2 ]; then
      echo "self-test ok: a gate run with a stalled API call names the endpoint before it blocks and reports the kill"
    else
      failures=$((failures+1)); echo "self-test FAIL: stalled gate api rc=$rc err=$(head -3 "$err")"
    fi
  else
    echo "self-test FAIL: no merge_gate.sh beside this wrapper, so the call site case cannot run"
    failures=$((failures+1))
  fi

  # 8. THE LIMIT IS A BOUND. A child that traps TERM and ignores it must still die, and be
  #    reported the same way - otherwise "cannot sit silently past its limit" is a claim about
  #    curl rather than about this wrapper.
  run trapping --label "self-test trapping child" --timeout 1 --retry-safe -- bash -c 'trap "" TERM; sleep 60'
  if [ "$rc" = 175 ] && grep -q "killed after 1s with no output" "$err"; then
    echo "self-test ok: a child that traps TERM is killed after the grace period, not waited on"
  else
    failures=$((failures+1)); echo "self-test FAIL: TERM-trapping child rc=$rc err=$(cat "$err")"
  fi

  # 9. THE CAPTURE PATH. A caller that captures stdout with $(...) must receive the whole value.
  #    200000 bytes on one line with no trailing newline: a capture that loses the tail, or races
  #    the tee, shows up as a length. It pins the property, not one implementation - measured today,
  #    both the redirect default and the tee path pass it.
  local bigf captured
  bigf="$dir/big"; head -c 200000 /dev/zero | tr '\0' 'x' > "$bigf"
  captured=$("$0" --label "self-test capture" --timeout 20 -- sh -c 'cat "$1"' _ "$bigf")
  if [ "${#captured}" = 200000 ] && [ "$captured" = "$(cat "$bigf")" ]; then
    echo "self-test ok: a captured stdout is complete - 200000 bytes on one line, no trailing newline"
  else
    failures=$((failures+1)); echo "self-test FAIL: capture lost bytes: ${#captured} of 200000"
  fi

  # 10. THE SHAPE THAT BROKE THE CALL SITE, in the caller's own words. merge_pr.sh reads two fields
  #     with `read -r head base < <(get ...)`. A value that arrives after the read leaves both fields
  #     empty, and the caller refuses with "could not read the head and base" about an API call that
  #     answered correctly - which is exactly what a missing tool/net_call.sh in the test fixture
  #     produced. This is the regression case for that shape.
  local h b
  read -r h b < <("$0" --label "self-test read" --timeout 20 -- sh -c 'printf "aaaa bbbb\n"')
  if [ "$h" = "aaaa" ] && [ "$b" = "bbbb" ]; then
    echo "self-test ok: read -r a b < <(...) receives both fields before the caller reads them"
  else
    failures=$((failures+1)); echo "self-test FAIL: read -r a b < <(...) got h='$h' b='$b'"
  fi

  # 11. --live is the streaming mode and must not change what a caller sees: the same bytes and the
  #     same exit code. It is a mode a person asks for, never one a script gets by accident.
  run live --label "self-test live" --timeout 5 --live -- sh -c 'printf "live data\n"'
  if [ "$rc" = 0 ] && [ "$(cat "$out")" = "live data" ]; then
    echo "self-test ok: --live returns the same bytes and the same exit code"
  else
    failures=$((failures+1)); echo "self-test FAIL: --live rc=$rc out=$(cat "$out") err=$(cat "$err")"
  fi

  rm -rf "$dir"
  if [ "$failures" != 0 ]; then
    echo "net_call --self-test: $failures case(s) wrong"
    return 1
  fi
  echo "net_call --self-test: 11 cases, both halves of the contract - the heartbeat fires before a block, a silent kill is distinguishable from a working call, and a captured answer is complete before the caller reads it"
  return 0
}

if [ "${1:-}" = "--self-test" ]; then
  self_test
  exit $?
fi

LABEL=""
LIMIT=90
SAFE=0
LIVE=0

while [ $# -gt 0 ]; do
  case "$1" in
    --label) LABEL="${2:-}"; shift 2 ;;
    --timeout) LIMIT="${2:-}"; shift 2 ;;
    --retry-safe) SAFE=1; shift ;;
    --live) LIVE=1; shift ;;
    --) shift; break ;;
    -h|--help) sed -n '2,40p' "$0"; exit 0 ;;
    *) break ;;
  esac
done

if [ $# -eq 0 ]; then
  echo "usage: net_call.sh [--label TEXT] [--timeout SECONDS] [--retry-safe] -- command [args...]" >&2
  exit 2
fi
case "$LIMIT" in
  ''|*[!0-9]*) echo "net_call: --timeout must be a whole number of seconds, got '$LIMIT'" >&2; exit 2 ;;
esac
[ -n "$LABEL" ] || LABEL="$1"

# THE LIMIT IS A BOUND, NOT A REQUEST. timeout sends TERM once and then waits for the child to
# exit, so on its own it can wait for ever on a child that traps the signal. --kill-after=5 makes
# the wrapper ask the child to stop and then kill it if it has not stopped in five seconds, which
# is what "this call cannot sit silently past its limit" has to mean.
#
# THE HEARTBEAT. Printed before the child is started, so it is on the record even when the child
# never says anything and the whole thing is killed a second later.
printf 'net: %s - starting, timeout %ss\n' "$LABEL" "$LIMIT" >&2

work=$(mktemp -d "${TMPDIR:-/tmp}/net_call.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT
out_log="$work/out"; err_log="$work/err"

# HOW THE CHILD'S OUTPUT REACHES THE CALLER, and why the default does not stream.
# The obvious version is `> >(tee "$log")`, and it was the first version. tee inside a process
# substitution is ASYNCHRONOUS: this wrapper can exit while the tee is still writing to the
# descriptor the caller is reading, so a caller that captures the answer - `out=$(...)`, or
# `read -r a b < <(...)` as merge_pr.sh reads a head and a base - can receive a partial value, or
# nothing. That is a worse defect than the silence this file exists for, because it turns a correct
# API answer into a wrong one silently, and the caller then reports the wrong thing ("could not read
# the API") about a call that worked.
#
# MEASURED, so the claim is not larger than the evidence: on this machine both shapes pass the two
# capture cases below, so tee's timing has not been shown to lose a value here. The mode split is a
# hardening, not a demonstrated fix - it makes the ordering true by construction instead of true by
# scheduling. What DID break merge_pr.sh's wiring was a fixture that did not copy this script into
# its test repository, and that is what the capture assertions in merge_pr_test.py catch.
#
# So the default writes both streams to the log files with plain redirection and hands them back
# with cat once the child has exited: complete before the caller reads, by construction. --live is
# the streaming mode for a person watching a terminal, and it is opt-in, because streaming is a
# convenience and correctness must not depend on whether stdout happens to be a terminal. (The
# branch is on the flag and not on isatty for that reason: the same command is run by a lane and by
# a script, and its output must not change shape because of which one it is.)
#
# Both streams are kept separate in both modes: a caller parsing stdout as JSON must not receive the
# child's warnings, and a caller reading stderr must not receive its data.
exec 3>&1 4>&2
if [ "$LIVE" = 1 ]; then
  timeout --signal=TERM --kill-after=5 "$LIMIT" "$@" > >(tee "$out_log" >&3) 2> >(tee "$err_log" >&4)
  rc=$?
  wait
else
  timeout --signal=TERM --kill-after=5 "$LIMIT" "$@" >"$out_log" 2>"$err_log"
  rc=$?
  # Whatever the child wrote before it finished or was killed, handed over before the codes below
  # are decided: a killed call's partial output is evidence and must not be swallowed.
  cat "$out_log" >&3 2>/dev/null || true
  cat "$err_log" >&4 2>/dev/null || true
fi
exec 3>&- 4>&-

if [ "$rc" = 124 ] || [ "$rc" = 137 ]; then
  if [ -s "$out_log" ] || [ -s "$err_log" ]; then
    printf 'net: %s - killed after %ss, and it had already written output: not a retry-safe answer\n' "$LABEL" "$LIMIT" >&2
    exit 174
  fi
  if [ "$SAFE" = 1 ]; then
    printf 'net: %s - killed after %ss with no output at all, and this call is retry-safe: retry once now, and treat a second one as a finding\n' "$LABEL" "$LIMIT" >&2
    exit 175
  fi
  printf 'net: %s - killed after %ss with no output, but this call was not declared retry-safe: find out what landed before repeating it\n' "$LABEL" "$LIMIT" >&2
  exit 174
fi

if [ "$rc" != 0 ]; then
  printf 'net: %s - finished with exit %s\n' "$LABEL" "$rc" >&2
fi
exit "$rc"
