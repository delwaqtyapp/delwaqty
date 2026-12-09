#!/usr/bin/env bash
# One command before a push: the checks that already exist in this tree, run together, so a lane
# does not have to remember six things and CI does not spend a cycle on something six seconds here
# would have caught.
#
# It is a runner and nothing else. Every check below is the same file CI runs; this script adds no
# logic of its own and holds no copy of anyone's rules. If a check is worth having, it is worth being
# one file that both callers use.
#
# Every check prints what it examined - a file count, a case count, a floor - because a green that
# does not say its count cannot be told apart from a check that examined nothing. Where a check
# cannot answer (a parser not installed), that is a failure here, not a skip: "I could not check"
# and "it is fine" are different sentences.
#
# Usage:  tool/preflight.sh            run everything
#         tool/preflight.sh --quiet    only print failures and the summary
#
# Exit: 0 every check answered and passed, 1 at least one failed, 2 could not run at all.

set -uo pipefail
cd "$(dirname "$0")/.." || { echo "preflight: cannot find the repo root"; exit 2; }

quiet=0
[ "${1:-}" = "--quiet" ] && quiet=1

failed=()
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

# 1. SQL parses. A migration that does not parse fails halfway through an apply, which leaves a
#    half-migrated database. Needs pglast; exit 2 means it could not answer.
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

# 4. The self-test of any tool this branch touches. A tool with a self-test that was edited and not
#    run is the case the self-test exists for. The list is derived from git, not maintained by hand.
base=$(git merge-base HEAD origin/master 2>/dev/null || git merge-base HEAD origin/main 2>/dev/null || true)
if [ -z "$base" ]; then
  say "the self-test of every tool this branch touches"
  printf 'CANNOT ANSWER: no merge base against origin/master, so the changed tools cannot be listed\n'
  failed+=("changed-tool self-tests")
else
  changed=$(git diff --name-only "$base"...HEAD -- 'tool/*.py' 'tool/*.sh' 2>/dev/null | sort -u)
  if [ -z "$changed" ]; then
    say "the self-test of every tool this branch touches"
    [ "$quiet" -eq 1 ] || printf 'no tool file changed since %s, so there is no self-test to run\n' "${base:0:12}"
  else
    while IFS= read -r f; do
      [ -f "$f" ] || continue
      case "$f" in
        *.py) grep -q -- '--self-test' "$f" || { say "$f changed, no --self-test to run"; continue; }
              run_check "self-test: $f" python3 "$f" --self-test ;;
        *.sh) say "$f changed, a shell script has no self-test to run" ;;
      esac
    done <<< "$changed"
  fi
fi

printf '\npreflight: %d check(s) passed, %d failed\n' "$passed" "${#failed[@]}"
if [ "${#failed[@]}" -gt 0 ]; then
  printf 'preflight failed:\n'
  printf '  - %s\n' "${failed[@]}"
  exit 1
fi
exit 0
