#!/usr/bin/env bash
# Should a comment event re-run the gate?
#
# The rule, in one place, so it can be tested as behaviour rather than grepped for as a phrase.
# A case that asserts a log line passes when the behaviour changes and the line does not.
#
#   gate_comment_decision.sh <event_name> <head> <body> <body_before>
#
# prints "rerun" when the check has to be re-decided, "exit" when this event cannot change the
# answer. Only a comment can carry a verdict, so every other event reruns.
#
# The three ways a comment changes what the gate read:
#   1. it names this head - an ordinary verdict or refusal at the head being judged;
#   2. it carries a verdict for another head - under the carry rule an older GO can carry here and
#      an older HOLD can withdraw one that carried;
#   3. it USED to carry a verdict and no longer does - a withdrawal by editing the text away, which
#      leaves the new body with nothing to match. A deletion is the same act and arrives with the
#      deleted body in <body>, so it takes path 2 or 3 and needs no rule of its own.
set -uo pipefail
event=${1:-}
head=${2:-}
body=${3:-}
before=${4:-}
if [ "$event" != "issue_comment" ]; then echo rerun; exit 0; fi
case "$body" in *"$head"*) echo rerun; exit 0 ;; esac
case "$body" in *"VERDICT:"*) echo rerun; exit 0 ;; esac
case "$before" in *"VERDICT:"*) echo rerun; exit 0 ;; esac
echo exit
