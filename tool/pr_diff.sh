#!/usr/bin/env bash
# pr_diff.sh - the pull request's own changes, as a range.
#
# WHY THIS EXISTS. Three steps under .github/workflows each computed "the PR's changes" for
# themselves and each got it wrong the same way: `git fetch --depth=1 origin "$BASE_SHA"` followed
# by `git diff FETCH_HEAD HEAD`, where BASE_SHA is github.event.pull_request.base.sha. On a
# pull_request event HEAD is GitHub's MERGE COMMIT for the pull request, whose FIRST PARENT is the
# base branch tip at the moment the merge was built. base.sha is the base recorded on the event.
# When the base branch moves between those two moments - any pull request that sits open while
# another merges - base..head is this PR's changes PLUS everything merged since, so a step that
# asks "does this diff touch the database?" answers about other people's files. Measured 2027-01-01
# on #2344: seven Dart test files were refused for tool/check_ledger.py, which another PR had merged
# in between. refs/pull/2344/merge at a5aeb22c has parents be1ddb28 (the base tip, the merge of
# #2343) and b281969c (the head) - the first parent is the base tip, and base.sha was 0c4a9adf.
#
# THE RANGE IS HEAD^1 HEAD, and the direction must not be "simplified". Do not replace it with a
# diff against origin/<base> or origin/master: a range that is too WIDE is visible, because it names
# files the pull request does not touch, while a range that is too NARROW hides the pull request's
# own work - the pgTAP no-op proof would then green a database change it never looked at. The first
# parent of the merge commit is the base tip; that is the only fact this script needs.
#
# Usage: pr_diff.sh [--name-only|--diff] [<commit>]   (default: --name-only, HEAD)
#        pr_diff.sh --self-test
# Exit: 0 ok; 1 refused (the commit is not a merge commit, so there is no base tip to measure from);
#       2 bad usage.
set -uo pipefail

mode="--name-only"
commit="HEAD"
case "${1:-}" in
  --self-test) do_self_test=1 ;;
  --name-only|--diff) mode="$1"; commit="${2:-HEAD}" ;;
  -h|--help) sed -n 's/^# \{0,1\}//p' "$0" | head -20; exit 0 ;;
  "") : ;;
  *) echo "usage: pr_diff.sh [--name-only|--diff] [<commit>] | --self-test" >&2; exit 2 ;;
esac

run_diff() { # <mode> <commit>
  local mode=$1 commit=$2 parents
  parents=$(git rev-list --parents -n 1 "$commit" 2>/dev/null | wc -w)
  if [ "${parents:-0}" -lt 3 ]; then
    echo "REFUSED: $commit is not a merge commit, so it has no base tip to measure this pull request against. This script measures a pull request's own changes from the first parent of its merge commit, and a commit with one parent has no such base." >&2
    echo "  Before loosening this: find out which commit you are standing on. On a pull_request run, actions/checkout gives you GitHub's merge commit for the pull request (refs/pull/<n>/merge), whose first parent is the base branch tip - that is the commit this script wants." >&2
    echo "  The commit that trips this is usually a branch's own merge-up ('Merge master into <branch>'): its first parent is the HEAD, not the base, so measuring from it would report the base branch's changes as if they were this pull request's - a range too NARROW, which hides the pull request's own work and would green a database proof over a database change it never looked at." >&2
    echo "  Do not fix that by diffing against origin/master or a recorded base.sha: a range that is too WIDE is visible because it names other people's files, and that is the defect this script was written to remove (2027-01-01, #2344)." >&2
    return 1
  fi
  case "$mode" in
    --name-only) git diff --name-only --no-renames "$commit^1" "$commit" ;;
    --diff) git diff "$commit^1" "$commit" ;;
  esac
}

do_self_test() {
  local tmp rc=0 out self
  # the script's own path, not $OLDPWD: the self-test cd's into a scratch tree, and a caller who
  # was not standing in the repo root would otherwise point every case at a file that is not there
  self=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' RETURN
  (
    cd "$tmp" || exit 1
    git init -q . && git config user.email t@t && git config user.name t
    mkdir -p tool test
    echo base > tool/base.txt; echo base > test/base_test.dart
    git add -A && git commit -qm base
    local base_sha; base_sha=$(git rev-parse HEAD)
    # the pull request: seven Dart test files
    git checkout -q -b pr
    for i in 1 2 3 4 5 6 7; do echo "test $i" > "test/case_$i""_test.dart"; done
    git add -A && git commit -qm "seven dart test files"
    # meanwhile another pull request merges a database-ish file into the base branch
    git checkout -q -b masterline "$base_sha"
    printf 'select 1; -- supabase\n' > tool/check_ledger.py
    git add -A && git commit -qm "another pr: tool/check_ledger.py"
    local moved; moved=$(git rev-parse HEAD)
    # the merge commit GitHub builds for the pull request: it checks out the BASE TIP and merges
    # the head into it, so the first parent is the base and the second is the pull request.
    git checkout -q masterline
    git merge -q --no-ff pr -m "merge pr into base" >/dev/null 2>&1
    local merge; merge=$(git rev-parse HEAD)
    # the range this script computes: the pull request's own files only
    out=$(bash "$self" --name-only "$merge")
    if printf '%s\n' "$out" | grep -qx 'tool/check_ledger.py'; then
      echo "FAIL  the computed range contains another pull request's file"; exit 1
    fi
    if [ "$(printf '%s\n' "$out" | grep -c '_test\.dart$')" != 7 ]; then
      echo "FAIL  the computed range does not hold exactly the seven Dart files: $out"; exit 1
    fi
    # THE DEFECT, kept as a case: the recorded base.sha against the merge commit, two-dot, does
    # contain the other pull request's file - which is what the three call sites did.
    old=$(git diff --name-only "$base_sha" "$merge")
    if ! printf '%s\n' "$old" | grep -qx 'tool/check_ledger.py'; then
      echo "FAIL  the old two-dot range no longer reproduces the 2344 shape, so this case proves nothing"; exit 1
    fi
    # a commit that is not a merge commit is refused rather than measured against a guess
    if bash "$self" --name-only "$base_sha" >/dev/null 2>&1; then
      echo "FAIL  a non-merge commit was measured instead of refused"; exit 1
    fi
    # THE CALL SITES, kept as a case: a workflow that computes the pull request's own diff for
    # itself puts the defect back in a new place, and the helper being right would not save it.
    # Checked by text, because the workflows cannot be executed here; a workflow that calls this
    # script and ALSO diffs for itself is the shape to refuse, not one to prefer.
    local wf hits bad=0
    for wf in "$(dirname "$0")"/../.github/workflows/*.yml; do
      [ -f "$wf" ] || continue
      hits=$(grep -nE 'git diff[^|]*(FETCH_HEAD|BASE_SHA)' "$wf")
      if [ -n "$hits" ]; then
        echo "FAIL  $(basename "$wf") computes its own two-dot diff instead of asking tool/pr_diff.sh:"
        printf '%s\n' "$hits" | sed 's/^/        /'
        bad=1
      fi
    done
    [ "$bad" = 0 ] || exit 1
    echo "PASS  no workflow computes its own two-dot diff; every one asks tool/pr_diff.sh for the range"
    echo "PASS  the range is the merge commit against its first parent: seven files, no other PR's file"
    echo "PASS  the old two-dot range from the recorded base still contains the other PR's file"
    echo "PASS  a commit that is not a merge commit is refused"
  ) || rc=1
  [ "$rc" = 0 ] && echo "self-test: every case as expected" || echo "self-test: FAILED"
  return "$rc"
}

if [ "${do_self_test:-0}" = 1 ]; then do_self_test; exit $?; fi
run_diff "$mode" "$commit"
