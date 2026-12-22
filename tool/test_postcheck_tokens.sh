#!/usr/bin/env bash
# The cases this guard exists for, run against a copy of the tool.
#
# It takes --tool so the same cases can be run against the version before a fix
# and the version after it: a case that passes both ways is not testing the fix.
#
# Usage: tool/test_postcheck_tokens.sh [--tool PATH] [--tree PATH]
set -u
tool="tool/check_postcheck_tokens.py"
tree="tool/fixtures/postcheck_tokens"
while [ $# -gt 0 ]; do
  case "$1" in
    --tool) tool="$2"; shift 2 ;;
    --tree) tree="$2"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 64 ;;
  esac
done
fails=0
# check LABEL EXPECTED_EXIT PATTERN FILE FORBIDDEN
#   FILE empty runs the whole tree. PATTERN and FORBIDDEN are grep patterns.
check() {
  local label="$1" want="$2" pattern="$3" file="$4" forbid="${5:-}" out code
  if [ -n "$file" ]; then
    out=$(python3 "$tool" --tree "$tree" --file "$file" --verbose 2>&1); code=$?
  else
    out=$(python3 "$tool" --tree "$tree" --verbose 2>&1); code=$?
  fi
  if [ "$code" -ne "$want" ]; then
    printf 'FAIL %s: exit %d, wanted %d\n' "$label" "$code" "$want"
    printf '%s\n' "$out" | sed 's/^/     | /'
    fails=$((fails + 1)); return
  fi
  if [ -n "$pattern" ] && ! printf '%s\n' "$out" | grep -q "$pattern"; then
    printf 'FAIL %s: no line matching /%s/\n' "$label" "$pattern"
    printf '%s\n' "$out" | sed 's/^/     | /'
    fails=$((fails + 1)); return
  fi
  if [ -n "$forbid" ] && printf '%s\n' "$out" | grep -q "$forbid"; then
    printf 'FAIL %s: printed /%s/ and it must not\n' "$label" "$forbid"
    printf '%s\n' "$out" | sed 's/^/     | /'
    fails=$((fails + 1)); return
  fi
  printf 'PASS %s\n' "$label"
}
check "ASSERT already true of the pre-image is refused" 1 \
  "SATISFIED BEFORE.*1008_assert_satisfied_before.sql" 1008_assert_satisfied_before.sql
check "ASSERT on a token this file introduces is not refused" 0 \
  "" 1009_assert_detects.sql "CANNOT FAIL"
check "own output plus an unanswerable assertion is unresolved, not cannot-fail" 2 \
  "UNRESOLVED.*1010_own_output_and_unresolved.sql" 1010_own_output_and_unresolved.sql "CANNOT FAIL"
check "an unanswerable assertion alone still exits 2" 2 \
  "OUT OF REACH.*1006_out_of_reach.sql" 1006_out_of_reach.sql
check "the fixture tree as a whole is still refused" 1 \
  "CANNOT FAIL.*1004_nothing_can_fail.sql" ""
check "a file whose postcheck can fail is left alone" 0 \
  "" 1003_only_own_output.sql "CANNOT FAIL"
if [ "$fails" -ne 0 ]; then
  printf '\n%d case(s) failed\n' "$fails"
  exit 1
fi
printf '\nall cases pass\n'
