#!/usr/bin/env bash
# One command before a push: the checks that already exist in this tree, run together, so a lane does
# not have to remember five things and CI does not spend a cycle on something ten seconds here would
# have caught.
#
# It is a runner and nothing else. Every check below is the same file CI runs; this script adds no
# logic of its own and holds no copy of anyone's rules.
#
# EVERY CHECK PRINTS WHAT IT EXAMINED, and the summary counts what was EXERCISED separately from what
# was not. A run where two changed tools were never executed must not read like a run where they
# were: "4 passed, 0 failed" and "4 passed, 0 failed, 2 changed tool(s) NOT EXERCISED" are different
# sentences, and only the second one is true in that case. A changed tool with no self-test fails
# here unless it is named in NO_SELF_TEST_OK with a reason.
#
# Exit: 0 every check answered and passed, and every changed tool was exercised or explicitly allowed
#       1 a check failed, could not answer, or a changed tool was not exercised
#       2 could not run at all (no repo root, no python3)

set -uo pipefail
cd "$(dirname "$0")/.." || { echo "preflight: cannot find the repo root"; exit 2; }
command -v python3 >/dev/null 2>&1 || { echo "preflight: python3 is not on PATH, so nothing can run"; exit 2; }

quiet=0
[ "${1:-}" = "--quiet" ] && quiet=1

# A changed tool with no --self-test, and why that is acceptable. It has to be argued here, in the
# file a reviewer reads, and it should be empty most of the time. The one entry is the same debt
# tool/check_self_test_coverage.py carries in its baseline, for the same reason.
NO_SELF_TEST_OK=(
  "tool/check_sql_parse.py|its self-test needs the pinned pglast fixture, which does not exist yet; it is in check_self_test_coverage.py's baseline for the same reason"
)

failed=()
unexercised=()
passed=0
say() { [ "$quiet" -eq 1 ] || printf '\n== %s\n' "$*"; }

run_check() {  # <name> <command...>
  local name="$1"; shift
  say "$name"
  local out rc
  out=$("$@" 2>&1); rc=$?
  if [ "$rc" -eq 0 ]; then
    passed=$((passed + 1))
    [ "$quiet" -eq 1 ] || printf '%s\n' "$out"
  else
    if [ "$rc" -eq 2 ] || printf '%s' "$out" | grep -qiE 'not installed|cannot answer'; then
      printf 'CANNOT ANSWER: %s (exit %d)\n%s\n' "$name" "$rc" "$out"
    else
      printf 'FAILED: %s (exit %d)\n%s\n' "$name" "$rc" "$out"
    fi
    failed+=("$name")
  fi
}

self_test() {  # the runner's own behaviour, because a runner nobody has seen fail is a note
  # The output goes to a file, not to $(...): a command substitution is a subshell, and the counters
  # this test is about would be incremented there and thrown away. The first version of this test did
  # exactly that and failed on its own case.
  local bad=0 tmp
  tmp=$(mktemp)
  failed=(); unexercised=(); passed=0
  run_check "a passing command" true >/dev/null 2>&1
  { [ "$passed" -eq 1 ] && [ "${#failed[@]}" -eq 0 ]; } || { echo "FAIL: a passing check did not count"; bad=1; }
  failed=(); passed=0
  run_check "a failing command" false > "$tmp" 2>&1
  grep -q 'FAILED: a failing command' "$tmp" || { echo "FAIL: a failing check was not named"; bad=1; }
  [ "${#failed[@]}" -eq 1 ] || { echo "FAIL: a failing check was not recorded"; bad=1; }
  failed=(); passed=0
  run_check "an absent parser" sh -c 'echo "the parser is not installed"; exit 2' > "$tmp" 2>&1
  grep -q 'CANNOT ANSWER: an absent parser' "$tmp" || { echo "FAIL: a check that could not answer was not reported as such"; bad=1; }
  grep -q 'FAILED: an absent parser' "$tmp" && { echo "FAIL: a check that could not answer was reported as a failure of the thing checked"; bad=1; }
  rm -f "$tmp"
  [ "$bad" -eq 0 ] && echo "self-test: 3 case(s), every one fired as expected"
  return "$bad"
}

[ "${1:-}" = "--self-test" ] && { self_test; exit $?; }

# 1. SQL parses. A migration that does not parse fails halfway through an apply, which leaves a
#    half-migrated database. Needs pglast; exit 2 means it could not answer.
#
#    IT DOES NOT READ supabase/tests, and it says so in the same output rather than leaving the
#    impression of coverage: a test file may use psql's own backslash commands (\g /dev/null to stash
#    an id before a role switch is a real example), which is not SQL and is not meant to be. Those
#    files are run by psql in CI. A lane that gets a green here and then ships a broken test file was
#    told, on the same screen, that test files were out of scope.
say "SQL: migrations and rollbacks only"
[ "$quiet" -eq 1 ] || printf 'sql parse: %s + %s; test files NOT covered - they need psql, and CI runs them\n' \
  supabase/migrations supabase/rollback
run_check "every migration and rollback parses as SQL and PL/pgSQL (no database)" \
  python3 tool/check_sql_parse.py

# 2. Migration numbers. The self-test first, because a guard that cannot catch its own case is a
#    guard nobody should trust, then the tree.
run_check "the migration-number guard passes its own cases" \
  python3 tool/check_migration_numbers.py --self-test
run_check "no two migrations share a number" \
  python3 tool/check_migration_numbers.py

# 3. Workflows parse, with no duplicate keys. The same file the workflow-lint job runs.
run_check "every workflow file parses, with no duplicate keys" \
  python3 tool/check_workflows_parse.py

# 4. Every checker still carries a self-test, and no baselined one has quietly gained one.
run_check "every tool/check_*.py carries a --self-test" \
  python3 tool/check_self_test_coverage.py

# 5. The self-test of any tool this branch touches. Derived from git rather than kept by hand, and
#    by what the file OFFERS rather than by its extension: tool/merge_gate.sh is the highest-stakes
#    script in the tree and it has a --self-test, so "a shell script has no self-test" is false about
#    the one file a runner like this exists to run.
base=$(git merge-base HEAD origin/master 2>/dev/null || git merge-base HEAD origin/main 2>/dev/null || true)
if [ -z "$base" ]; then
  printf 'CANNOT ANSWER: no merge base against origin/master, so the changed tools cannot be listed\n'
  failed+=("changed-tool self-tests")
else
  # Only files under tool/ are tools. A workflow, a doc or a migration changed on this branch is not
  # an unexercised check, and counting it as one would make this line noise that people learn to skip.
  changed=$(git diff --name-only "$base"...HEAD -- 'tool/' 2>/dev/null | sort -u)
  exercised=0
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    [ -f "$f" ] || continue   # deleted on this branch: nothing to run
    if grep -q -- '--self-test' "$f" 2>/dev/null; then
      case "$f" in
        *.py) run_check "self-test: $f" python3 "$f" --self-test; exercised=$((exercised + 1)) ;;
        *.sh) run_check "self-test: $f" bash "$f" --self-test; exercised=$((exercised + 1)) ;;
        *)    printf 'NOT EXERCISED: %s mentions --self-test but this runner does not know how to run it\n' "$f"
              unexercised+=("$f") ;;
      esac
    else
      allowed=''
      for entry in "${NO_SELF_TEST_OK[@]}"; do
        case "$entry" in "$f|"*) allowed="${entry#*|}" ;; esac
      done
      if [ -n "$allowed" ]; then
        say "changed, no self-test, allowed: $f"
        [ "$quiet" -eq 1 ] || printf 'NOT EXERCISED, and allowed: %s\n  %s\n' "$f" "$allowed"
      else
        say "changed, no self-test: $f"
        printf 'NOT EXERCISED: %s changed on this branch and ships no --self-test, so nothing here has\n  shown it can fail. Add one, or name it in NO_SELF_TEST_OK in this file with a reason.\n' "$f"
        unexercised+=("$f")
      fi
    fi
  done <<< "$changed"
  [ "$exercised" -eq 0 ] && say "no changed file on this branch carries a self-test"
fi

printf '\npreflight: %d passed, %d failed' "$passed" "${#failed[@]}"
if [ "${#unexercised[@]}" -gt 0 ]; then
  printf ', %d changed tool(s) NOT EXERCISED' "${#unexercised[@]}"
fi
printf '\n'
if [ "${#failed[@]}" -gt 0 ]; then
  printf 'preflight failed:\n'; printf '  - %s\n' "${failed[@]}"
fi
if [ "${#unexercised[@]}" -gt 0 ]; then
  printf 'not exercised:\n'; printf '  - %s\n' "${unexercised[@]}"
fi
{ [ "${#failed[@]}" -eq 0 ] && [ "${#unexercised[@]}" -eq 0 ]; } || exit 1
exit 0
