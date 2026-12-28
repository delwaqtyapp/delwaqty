#!/usr/bin/env bash
# tool/ci_step.sh — run a CI step's command so that its failure names the step.
#
# A step that exits non-zero without printing an ::error:: line reaches every reader as
# "Process completed with exit code 1": GitHub fills the check annotation from ::error:: lines and from
# nothing else. Measured 2026-12-25: Analyze & Format failed at step 37 on three separate heads, the
# check run carried an empty output.title, an empty output.summary and no annotations at all, and three
# lanes spent the evening reproducing a failure the job already knew the answer to.
#
# Usage: bash tool/ci_step.sh "<step name>" -- <command...>
#
# The step name is the whole point. The output is still printed in full, so nothing is hidden from the
# log; what is added is one line a reader can find without opening the log.
# --self-test: the wrapper's own three facts, run where it runs. A wrapper that names the wrong step, or
# swallows the exit code, is worse than none: it would put a confident wrong line in the annotation.
if [ "${1:-}" = "--self-test" ]; then
  fails=0
  tmpd=$(mktemp -d); trap 'rm -rf "$tmpd"' EXIT
  printf '#!/usr/bin/env bash\necho "check_ledger: FINDINGS: 3"\nexit 1\n' > "$tmpd/fail.sh"
  printf '#!/usr/bin/env bash\nexit 3\n' > "$tmpd/silent.sh"
  chmod +x "$tmpd/fail.sh" "$tmpd/silent.sh"
  o=$(bash "$0" "Step Named In The Annotation" -- "$tmpd/fail.sh" 2>&1); rc=$?
  case "$o" in *'::error::Step Named In The Annotation: check_ledger: FINDINGS: 3'*) ;; *) echo "FAIL  cs9a a failing command did not produce an ::error:: line naming the step: $o"; fails=1 ;; esac
  [ "$rc" = 1 ] || { echo "FAIL  cs9b the exit code was not preserved ($rc)"; fails=1; }
  o=$(bash "$0" "Silent Step" -- "$tmpd/silent.sh" 2>&1); rc=$?
  case "$o" in *'::error::Silent Step: exited 3 with no output'*) ;; *) echo "FAIL  cs9c a silent failure did not name the step and the code: $o"; fails=1 ;; esac
  [ "$rc" = 3 ] || { echo "FAIL  cs9d the silent failure's exit code was not preserved ($rc)"; fails=1; }
  o=$(bash "$0" "Green Step" -- true 2>&1); rc=$?
  [ -z "$o" ] && [ "$rc" = 0 ] || { echo "FAIL  cs9e a successful command produced output or a non-zero code: '$o' rc=$rc"; fails=1; }
  [ "$fails" = 0 ] && echo "ci_step --self-test: every case as expected"
  exit "$fails"
fi

set -uo pipefail

name=${1:?usage: ci_step.sh "<step name>" -- <command...>}
shift
[ "${1:-}" = "--" ] && shift
[ $# -gt 0 ] || { printf '::error::%s: no command was given\n' "$name"; exit 2; }

out=$(mktemp)
trap 'rm -f "$out"' EXIT
"$@" >"$out" 2>&1
rc=$?
cat "$out"
if [ "$rc" -ne 0 ]; then
  # The first line that reads like a failure, else the last line that is not blank. One line is enough:
  # a lane does not need the whole log, it needs to know which step and what it said.
  # A line that starts with a name and a colon is a message from the command; a line like
  # "* [new branch] captain-customer-refused-849 -> origin/..." is progress, and an unanchored grep for
  # "refused" picked exactly that once, putting a fetch branch name in the annotation instead of the
  # finding. The last named message is the failing one, because commands print their findings last.
  line=$(grep -E '^[A-Za-z0-9_.-]+: ' "$out" | tail -1 || true)
  [ -n "$line" ] || line=$(grep -v '^[[:space:]]*$' "$out" | tail -1 || true)
  [ -n "$line" ] || line="exited $rc with no output"
  printf '::error::%s: %s\n' "$name" "$line"
fi
exit "$rc"
