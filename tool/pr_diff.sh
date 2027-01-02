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
  local mode=$1 commit=$2 parent="" nparents=0 shallow=0
  if [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = "true" ]; then shallow=1; fi
  # COUNT THE PARENTS FROM THE COMMIT OBJECT, not from `git rev-list --parents`. A depth-1 checkout
  # has the merge commit and not its parent's object, and rev-list then prints the commit alone - so
  # a merge commit reads as a single-parent one, which is how this script refused a good merge commit
  # at 6f2986a4 and blamed a merge-up. The object always records its parents, so cat-file is the
  # instrument that answers the question.
  nparents=$(git cat-file -p "$commit" 2>/dev/null | grep -c '^parent ' || true)
  parent=$(git cat-file -p "$commit" 2>/dev/null | awk '/^parent /{print $2; exit}')
  if [ "${nparents:-0}" -lt 2 ]; then
    echo "REFUSED: $commit is not a merge commit, so it has no base tip to measure this pull request against. This script measures a pull request's own changes from the first parent of its merge commit, and a commit with one parent has no such base." >&2
    echo "  Before loosening this: find out which commit you are standing on. On a pull_request run, actions/checkout gives you GitHub's merge commit for the pull request (refs/pull/<n>/merge), whose first parent is the base branch tip - that is the commit this script wants." >&2
    echo "  The commit that trips this is usually a branch's own merge-up ('Merge master into <branch>'): its first parent is the HEAD, not the base, so measuring from it would report the base branch's changes as if they were this pull request's - a range too NARROW, which hides the pull request's own work and would green a database proof over a database change it never looked at." >&2
    echo "  Do not fix that by diffing against origin/master or a recorded base.sha: a range that is too WIDE is visible because it names other people's files, and that is the defect this script was written to remove (2027-01-01, #2344)." >&2
    return 1
  fi
  # A MERGE COMMIT WHOSE FIRST PARENT IS NOT IN THE CHECKOUT. Two routes, and the order is
  # deliberate. Fetching the recorded sha at depth 1 needs no refspec; `git fetch --deepen=1 origin`
  # deepens only what the configured refspec covers, and a pull_request checkout is a detached HEAD
  # at refs/pull/<n>/merge, which no refspec covers - so the sha route is tried first and the deepen
  # is the fallback for a remote that will not serve a sha. The script deepens itself rather than
  # asking each call site to set fetch-depth: a call site that forgets is the same class of defect as
  # three call sites computing their own diff, and this script exists to end that class.
  if ! git cat-file -e "${parent}^{commit}" 2>/dev/null; then
    git fetch --no-tags --depth=1 origin "$parent" >/dev/null 2>&1 || true
  fi
  if ! git cat-file -e "${parent}^{commit}" 2>/dev/null; then
    git fetch --no-tags --deepen=1 origin >/dev/null 2>&1 || true
  fi
  if ! git cat-file -e "${parent}^{commit}" 2>/dev/null; then
    echo "REFUSED: $commit is a merge commit, but its first parent $parent is not in this checkout and this script could not fetch it. In a shallow checkout that is the normal shape: the merge commit is present and the parent is not." >&2
    echo "  This is a checkout problem, not a merge-up: the merge commit is the right commit. Give the step a checkout that has the parent - fetch-depth: 2 or 0 on actions/checkout - or let this script's fetch reach the remote. Do NOT loosen the refusal: the range it protects is the pull request's own changes, and a guessed base is how #2344 refused seven Dart files for another pull request's tool/check_ledger.py." >&2
    [ "$shallow" = 1 ] && echo "  (The repository is shallow: $(git rev-parse --is-shallow-repository).)" >&2
    return 1
  fi
  case "$mode" in
    --name-only) git diff --name-only --no-renames "$parent" "$commit" ;;
    --diff) git diff "$parent" "$commit" ;;
  esac
}

do_self_test() {
  local tmp rc=0 out self
  # the script's own path, not $OLDPWD: the self-test cd's into a scratch tree, and a caller who
  # was not standing in the repo root would otherwise point every case at a file that is not there
  self=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
  # THE WORKFLOW CASES READ THE REPOSITORY, NOT THE SCRATCH TREE. The first version resolved them
  # from $0 INSIDE the subshell that has cd'd into the scratch tree, so the glob matched nothing,
  # the loop body never ran and the case passed on an empty set - which is how it stayed green while
  # all three call sites were broken. An absolute root, resolved before the cd, is the fix.
  repo=$(cd "$(dirname "$self")/.." && pwd)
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
    # The sha route is the one a pull_request checkout needs, so the scratch remote has to serve a
    # sha the way GitHub does; without this the shallow case would only ever exercise the fallback.
    git config uploadpack.allowReachableSHA1InWant true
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
    # THE CHECKOUT CI ACTUALLY HANDS THIS SCRIPT. Every case above runs in a full repository this
    # test built itself, and that is not the shape actions/checkout@v4 gives a step: depth 1, so the
    # merge commit is present and its first parent object is not, and a merge commit then reads as a
    # single-parent commit. At 6f2986a4 all four cases passed while all three call sites failed for
    # exactly that reason - the test measured a repository it made, not the one CI makes.
    git clone -q --depth=1 --branch masterline "file://$tmp" "$tmp/shallow" 2>/dev/null
    if [ ! -d "$tmp/shallow/.git" ]; then
      echo "FAIL  could not build the shallow clone this case needs"; exit 1
    fi
    if [ "$(cd "$tmp/shallow" && git rev-parse --is-shallow-repository)" != "true" ]; then
      echo "FAIL  the clone is not shallow, so this case proves nothing about a depth-1 checkout"; exit 1
    fi
    if [ "$(cd "$tmp/shallow" && git rev-list --parents -n 1 HEAD | wc -w)" -ge 3 ]; then
      echo "FAIL  the shallow clone already shows HEAD's parents, so it is not the CI shape"; exit 1
    fi
    shallow_out=$(cd "$tmp/shallow" && bash "$self" --name-only 2>&1) || {
      echo "FAIL  the helper refused a good merge commit in a depth-1 checkout:"; printf '%s\n' "$shallow_out" | sed 's/^/        /'; exit 1; }
    if printf '%s\n' "$shallow_out" | grep -qx 'tool/check_ledger.py'; then
      echo "FAIL  the shallow checkout's range contains another pull request's file"; exit 1
    fi
    if [ "$(printf '%s\n' "$shallow_out" | grep -c '_test\.dart$')" != 7 ]; then
      echo "FAIL  the shallow checkout's range does not hold the seven Dart files: $shallow_out"; exit 1
    fi

    # THE CALL SITES, kept as a case: a workflow that computes the pull request's own diff for
    # itself puts the defect back in a new place, and the helper being right would not save it.
    # AN INVOCATION, NOT A MENTION. The first version grepped for the string 'tool/pr_diff.sh', and
    # all three workflows carry a comment naming the helper directly above the call - so commenting
    # the call out left the check green while the call site was dead: `changed` empty, `grep -qxF` on
    # nothing, and the base-branch guard silently passing. Comments are stripped before the grep for
    # that reason, and the cases below prove the difference by commenting a real call out and by
    # adding a two-dot diff to a copy.
    # NO PIPE INTO grep -q: under pipefail, grep exits at its first match, the writer takes SIGPIPE,
    # and the pipeline reports failure - which reads as "does not invoke the helper" on exactly the
    # files whose call comes early. That is the trap tool/merge_gate.sh documents at its own grep
    # sites, and it bit here on the first run: ci.yml and merge-gate-tests.yml failed, workflow-lint
    # passed only because its match is near the end of the file. awk in one pass has no writer to
    # kill.
    calls_helper() { # <workflow file> -> 0 when a line of code, not a comment, invokes the helper
      awk '/^[[:space:]]*#/ { next } /tool\/pr_diff\.sh/ { found=1 } END { exit(found ? 0 : 1) }' "$1"
    }
    computes_own_diff() { # <workflow file> -> 0 when it still does its own two-dot diff
      grep -qE 'git diff[^|]*(FETCH_HEAD|BASE_SHA)' "$1"
    }
    local wf hits bad=0 f
    for f in ci.yml merge-gate-tests.yml workflow-lint.yml; do
      wf="$repo/.github/workflows/$f"
      if [ ! -f "$wf" ]; then
        echo "FAIL  $f is missing, so this case cannot say whether it asks for the range"; bad=1; continue
      fi
      if ! calls_helper "$wf"; then
        echo "FAIL  $f does not invoke tool/pr_diff.sh - that call site computes its own range again"; bad=1
      fi
    done
    for wf in "$repo"/.github/workflows/*.yml; do
      [ -f "$wf" ] || continue
      hits=$(grep -nE 'git diff[^|]*(FETCH_HEAD|BASE_SHA)' "$wf")
      if [ -n "$hits" ]; then
        echo "FAIL  $(basename "$wf") computes its own two-dot diff instead of asking tool/pr_diff.sh:"
        printf '%s\n' "$hits" | sed 's/^/        /'
        bad=1
      fi
    done
    # PROOF THAT THESE CASES BITE, run here rather than asserted in a report: comment a real call out
    # and add a two-dot diff to copies, then require both checks to fail on those copies.
    awk '{ if (!done && $0 ~ /tool\/pr_diff\.sh/ && $0 !~ /^[[:space:]]*#/) { $0 = "# " $0; done=1 } print }' \
      "$repo/.github/workflows/workflow-lint.yml" > "$tmp/wf_call_commented.yml"
    if calls_helper "$tmp/wf_call_commented.yml"; then
      echo "FAIL  a commented-out call still passes the call-site check, so it proves a mention"; bad=1
    fi
    { cat "$repo/.github/workflows/workflow-lint.yml"; printf '      - run: git diff FETCH_HEAD HEAD\n'; } > "$tmp/wf_two_dot.yml"
    if ! computes_own_diff "$tmp/wf_two_dot.yml"; then
      echo "FAIL  a workflow carrying its own two-dot diff passes, so the two-dot case proves nothing"; bad=1
    fi
    n_wf=$(ls "$repo"/.github/workflows/*.yml 2>/dev/null | wc -l)
    if [ "${n_wf:-0}" -lt 1 ]; then
      echo "FAIL  no workflow files were found under $repo, so the call-site case examined nothing"; bad=1
    fi
    [ "$bad" = 0 ] || exit 1
    echo "PASS  every call site asks tool/pr_diff.sh for the range, and none computes its own two-dot diff"
    echo "PASS  the range is the merge commit against its first parent: seven files, no other PR's file"
    echo "PASS  the same range in a depth-1 clone, where the first parent is not in the checkout"
    echo "PASS  the old two-dot range from the recorded base still contains the other PR's file"
    echo "PASS  a commit that is not a merge commit is refused"
  ) || rc=1
  [ "$rc" = 0 ] && echo "self-test: every case as expected" || echo "self-test: FAILED"
  return "$rc"
}

if [ "${do_self_test:-0}" = 1 ]; then do_self_test; exit $?; fi
run_diff "$mode" "$commit"
