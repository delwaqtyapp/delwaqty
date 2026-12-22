#!/usr/bin/env bash
# gate_dispatch_guard.sh - the guard in front of the workflow_dispatch entry point of the merge gate.
#
# The entry point exists because `github.event.pull_request.base.sha` is stale on a pull request whose
# base has moved, and the pull_request path checks that sha out. A signed head can then sit on a base
# that carries an older gate, and no label or body edit can run the current one. A dispatch runs the
# gate from the default branch instead.
#
# That is also the danger: a dispatch is an operator asking for a judgement, and an operator can name
# a head the pull request has already moved past. Judging that sha would post a verdict about a commit
# nobody is on, so the dispatch refuses instead of judging a stale head. This file is the guard, kept
# in the tree rather than inline in the workflow so it can be tested without a runner.
#
# usage: gate_dispatch_guard.sh <live-head-sha> <requested-head-sha>
#        gate_dispatch_guard.sh --self-test
set -u

guard() {
 local live=${1:-} want=${2:-}
 if [ -z "$want" ]; then
 echo "REFUSED: the dispatch named no head, so there is nothing to judge"
 return 1
 fi
 if [ -z "$live" ]; then
 echo "REFUSED: the pull request's current head could not be read, so the named head cannot be checked against it"
 return 1
 fi
 case "$want" in
 *[!0-9a-f]*) echo "REFUSED: the requested head '$want' is not a lowercase hex sha"; return 1 ;;
 esac
 if [ "${#want}" -ne 40 ]; then
 echo "REFUSED: the requested head '$want' is ${#want} characters, not 40 - an abbreviated sha names a commit nobody can pin"
 return 1
 fi
 if [ "$live" != "$want" ]; then
 echo "REFUSED: the pull request has moved: it is at $live and the dispatch named $want. A dispatch judges only the head the pull request is on now, because a verdict about a sha the pull request has left is a verdict about nothing."
 return 1
 fi
 echo "OK: the named head $want is the pull request's current head"
 return 0
}

self_test() {
 local pass=0 fail=0 rc out
 local A=1111111111111111111111111111111111111111
 local B=2222222222222222222222222222222222222222
 chk() { local name=$1 want_rc=$2; shift 2
 out=$(guard "$@" 2>&1); rc=$?
 if [ "$rc" = "$want_rc" ]; then pass=$((pass+1)); echo "PASS $name (exit $rc)"
 else fail=$((fail+1)); echo "FAIL $name (exit $rc, wanted $want_rc): $out"; fi
 }
 chk "gd1 a dispatch naming the pull request's current head is allowed" 0 "$A" "$A"
 chk "gd2 a dispatch naming a head the pull request has moved past is refused" 1 "$B" "$A"
 chk "gd3 a dispatch naming an abbreviated sha is refused" 1 "$A" "${A:0:9}"
 chk "gd4 a dispatch naming no head is refused" 1 "$A" ""
 chk "gd5 a dispatch whose pull request head cannot be read is refused" 1 "" "$A"
 chk "gd6 a dispatch naming a sha with non-hex characters is refused" 1 "$A" "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"
 out=$(guard "$B" "$A" 2>&1)
 if printf '%s' "$out" | grep -qF "$A" && printf '%s' "$out" | grep -qF "$B"; then pass=$((pass+1)); echo "PASS gd7 the refusal names both the live head and the requested head"
 else fail=$((fail+1)); echo "FAIL gd7 the refusal did not name both shas: $out"; fi
 echo "gate_dispatch_guard self-test: $pass passed, $fail failed"
 [ "$fail" = 0 ]
}

case "${1:-}" in
 --self-test) self_test; exit $? ;;
 "") echo "usage: gate_dispatch_guard.sh <live-head-sha> <requested-head-sha> | --self-test" >&2; exit 2 ;;
 *) guard "$@"; exit $? ;;
esac
