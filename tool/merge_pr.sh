#!/usr/bin/env bash
# Merge one pull request, after proving the two things a merge is not allowed to assume.
#
# 1. The protection on the base branch is the one we decided on. Read immediately before the
#    merge, not earlier in the day: on 2026-12-09 #1411 merged with `verdict-lanes` removed
#    from the required list and put back seconds later, and the protection read before and
#    after that window is identical. Only a read at the moment of merging can see it.
# 2. The gate passes at this exact head. tool/merge_gate.sh decides that - verdicts naming the
#    head, the producing lane, the security lane by name on money paths - and its exit code is
#    the answer. This script does not re-implement any of it.
#
# Then the merge itself pins the head sha, so a push that lands between the check and the merge
# makes the API refuse instead of merging something nobody gated. After the merge the script
# reads back the PR's `merged` field and the base ref, because a 200 from the merge endpoint is
# not the same claim as "it is merged and the branch is at the merge commit".
#
# 3. No hold is in force. A hold is a file, tool/MERGE_HOLD, committed with an owner and a
#    reason. It is a file rather than a message because on 2026-12-09 a hold was relayed into one
#    lane's conversation and #1428 merged through it from another lane that had never been told.
#    A hold that a merge cannot read is not a hold. Removing the file is a commit, so lifting a
#    hold is as visible as imposing one.
#
# 4. R3's carry, when one is asked for. `--carry-from <sha>` is handed to the gate unchanged: a
#    verdict at an earlier head still covers this one when a merge from the base branch touched none
#    of the files it covers, and the gate - not this script - decides whether that is true. The
#    required check `verdict-lanes` has to carry the same verdict, which is what a dispatch of the
#    merge gate with `carry_from` publishes; without that, GitHub blocks the merge however this
#    script answers.
#
# Usage: tool/merge_pr.sh --pr N [--carry-from SHA] [--method merge|squash|rebase] [--dry-run]
#
# Requires GITHUB_TOKEN or TOKEN in the environment, with admin read on the repository: the
# protection endpoint returns 403 to a token that cannot see it, and that is a refusal here.
#
# Exit codes: 0 merged (or would merge, with --dry-run), 1 refused before merging,
# 2 could not run (no token, API unreadable), 3 the merge was sent but not confirmed.

set -uo pipefail

REPO="${GITHUB_REPOSITORY:-delwaqtyapp/delwaqty}"
BRANCH="${BASE_BRANCH:-master}"
METHOD="merge"
DRY=0
PR=""
CARRY=""

while [ $# -gt 0 ]; do
  case "$1" in
    --pr) PR="${2:-}"; shift 2 ;;
    --carry-from) CARRY=$(printf '%s' "${2:-}" | tr 'A-F' 'a-f'); shift 2 ;;
    --method) METHOD="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

[ -n "$PR" ] || { echo "usage: tool/merge_pr.sh --pr N [--carry-from SHA] [--method merge|squash|rebase] [--dry-run]" >&2; exit 2; }
# A carry names one commit. A prefix would start matching a different one as the tree grows, and the
# gate refuses it too; refusing it here says so before the protection call is spent.
if [ -n "$CARRY" ]; then
  case "$CARRY" in
    *[!0-9a-f]*) echo "REFUSED: --carry-from '$CARRY' is not a hex commit sha." >&2; exit 2 ;;
  esac
  [ "${#CARRY}" = 40 ] || { echo "REFUSED: --carry-from '$CARRY' is not a full 40-character commit sha. A carry names one commit." >&2; exit 2; }
fi
# A squashed or rebased merge rewrites the commits, and the commits are where a lane's identity
# lives: PRODUCED BY is checked against what the tree says, so squash turns a reviewed change into
# one whose producer nobody can read. Merge commits only.
case "$METHOD" in
  merge) ;;
  squash|rebase)
    echo "REFUSED: --method $METHOD rewrites the commits, which erases the lane identity the verdicts are built on. Only a merge commit is allowed here." >&2
    exit 1 ;;
  *) echo "unknown method: $METHOD" >&2; exit 2 ;;
esac
token="${GITHUB_TOKEN:-${TOKEN:-}}"
[ -n "$token" ] || { echo "REFUSED: no GITHUB_TOKEN or TOKEN in the environment." >&2; exit 2; }
export GITHUB_TOKEN="$token"

api="https://api.github.com/repos/$REPO"
get() { curl -sS -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" "$1"; }

# Everything below is read from origin/$BRANCH, not from this working tree. A hold committed on
# the branch an hour ago is invisible to a clone that is behind, and a gate run from a stale
# checkout decides the merge with rules that are not the branch's rules. That is the same failure
# the hold file exists to prevent, one level down, so the fetch comes first and the copies have to
# match the branch before anything is believed.
git rev-parse --git-dir >/dev/null 2>&1 || { echo "REFUSED: not inside a git repository, so origin/$BRANCH cannot be read. Nothing merged." >&2; exit 2; }
# Fetch into the tracking ref explicitly. `git fetch origin <branch>` updates FETCH_HEAD and only
# updates refs/remotes/origin/<branch> when the remote's configured refspec covers it - in a clone
# with a narrow refspec it does not, and origin/<branch> keeps whatever it had, or nothing. The
# first version of this had that hole: the hold probe passed because the tracking ref did not
# exist, so the hold was read as absent. Fail closed on the fetch instead.
if ! git fetch -q origin "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH" 2>/dev/null; then
  echo "REFUSED: could not fetch origin/$BRANCH, so the hold and the rules cannot be read. Nothing merged." >&2
  exit 2
fi
git rev-parse --verify -q "origin/$BRANCH" >/dev/null || {
  echo "REFUSED: origin/$BRANCH does not resolve after the fetch, so the hold cannot be read and its absence proves nothing. Nothing merged." >&2
  exit 2
}

if git cat-file -e "origin/$BRANCH:tool/MERGE_HOLD" 2>/dev/null; then
  echo "REFUSED: a hold on merges is in force (tool/MERGE_HOLD on origin/$BRANCH)." >&2
  git show "origin/$BRANCH:tool/MERGE_HOLD" | sed -n 's/^\(owner\|reason\|since\):[[:space:]]*/  \1: /p' >&2
  echo "Nothing merged. Lifting the hold is a commit that removes the file." >&2
  exit 1
fi

# Fail closed on a missing or stale part. A merge path that skips a check because the check is
# not where it expected is worse than no merge path, because it will be trusted; so is one that
# runs a copy that differs from the branch it is merging into.
for part in tool/check_required_contexts.py tool/required_contexts_baseline.txt tool/merge_gate.sh; do
  [ -f "$part" ] || {
    echo "REFUSED: $part is missing from this working tree, so the merge cannot be checked. Nothing merged." >&2
    exit 1
  }
  if ! git show "origin/$BRANCH:$part" 2>/dev/null | cmp -s - "$part"; then
    echo "REFUSED: this working tree's $part differs from origin/$BRANCH's. The decision has to be made by the branch's rules, not by a copy. Nothing merged." >&2
    exit 1
  fi
done

# The cheapest refusal first: a PR aimed at another branch makes the protection read below
# describe a branch the merge will not touch, and the readback at the end would then report
# $BRANCH moving when nothing moved it. Read head and base, refuse a wrong base, and only then
# spend the protection call.
read -r head base < <(get "$api/pulls/$PR" | python3 -c 'import json,sys; d=json.load(sys.stdin); print((d.get("head") or {}).get("sha") or "-", (d.get("base") or {}).get("ref") or "-")')
# Empty or "-" means the API answer was not readable, which is a could-not-run (2), not a policy
# refusal (1). Anything that branches on the two would otherwise read a network failure as a
# decision the gate made.
if [ -z "$head" ] || [ "$head" = "-" ] || [ -z "$base" ] || [ "$base" = "-" ]; then
  echo "REFUSED: could not read the head and base of #$PR from the API. This is a could-not-run, not a refusal by the rules." >&2
  exit 2
fi
echo "== #$PR head $head, base $base"
# The protection read above is about $BRANCH. If the PR targets anything else, that read says
# nothing about the branch the merge would land on, and the readback at the end would then report
# $BRANCH moving when the merge touched some other ref - a green light about nothing.
if [ "$base" != "$BRANCH" ]; then
  echo "REFUSED: #$PR targets '$base', not '$BRANCH'. The protection read would be about $BRANCH, which is not where this merge would land. Nothing merged." >&2
  exit 1
fi

echo "== 1. protection on $BRANCH, read now"
python3 tool/check_required_contexts.py
prc=$?
if [ "$prc" != 0 ]; then
  case "$prc" in
    1) echo "REFUSED: the required contexts on $BRANCH differ from tool/required_contexts_baseline.txt (exit 1)." >&2
       echo "A merge now would merge under protection nobody decided on. Fix the protection, or change the baseline in a commit with the reason." >&2 ;;
    2) echo "REFUSED: the protection check could not read the protection (exit 2)." >&2
       echo "A check that cannot tell 'nothing to check' from 'the check did not run' must never pass, so this is a refusal and not an advisory." >&2
       exit 2 ;;
    *) echo "REFUSED: the protection check failed with exit $prc." >&2
       exit 2 ;;
  esac
  exit 1
fi


echo "== 2. the gate at that head${CARRY:+ (carrying the verdict at $CARRY)}"
gate_args=(--pr "$PR" --repo "$REPO")
[ -n "$CARRY" ] && gate_args+=(--carry-from "$CARRY")
if ! bash tool/merge_gate.sh "${gate_args[@]}"; then
  echo "REFUSED: the gate did not pass at $head. Nothing merged." >&2
  exit 1
fi

if [ "$DRY" = 1 ]; then
  echo "== dry run: both checks passed at $head; a real run would $METHOD #$PR now."
  exit 0
fi

# The hold was read at the fetch, which is however long the protection call and the gate took ago.
# A hold committed in that gap would be invisible, and the guarantee would be "no hold as of the
# fetch" rather than "no hold at the merge". Re-read it here, immediately before the POST.
if ! git fetch -q origin "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH" 2>/dev/null; then
  echo "REFUSED: could not re-read origin/$BRANCH immediately before the merge, so the hold state is unknown. Nothing merged." >&2
  exit 2
fi
if git cat-file -e "origin/$BRANCH:tool/MERGE_HOLD" 2>/dev/null; then
  echo "REFUSED: a hold on merges appeared on origin/$BRANCH after this run started (tool/MERGE_HOLD)." >&2
  git show "origin/$BRANCH:tool/MERGE_HOLD" | sed -n 's/^\(owner\|reason\|since\):[[:space:]]*/  \1: /p' >&2
  echo "Nothing merged." >&2
  exit 1
fi
echo "== 3. merge #$PR ($METHOD), pinned to $head"
out=$(curl -sS -w '\n%{http_code}' -X PUT -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" \
  "$api/pulls/$PR/merge" \
  -d "$(python3 -c 'import json,sys; print(json.dumps({"sha": sys.argv[1], "merge_method": sys.argv[2]}))' "$head" "$METHOD")")
body="${out%$'\n'*}"; code="${out##*$'\n'}"
echo "   HTTP $code $body"
[ "$code" = 200 ] || { echo "REFUSED: the merge endpoint did not accept the merge. Nothing to verify." >&2; exit 3; }

echo "== 4. read it back"
merged=$(get "$api/pulls/$PR" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("merged"))')
ref=$(get "$api/git/ref/heads/$BRANCH" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("object",{}).get("sha") or "")')
echo "   PR merged: $merged   $BRANCH at: $ref"
[ "$merged" = "True" ] || { echo "NOT CONFIRMED: the API said 200 but the PR does not read as merged." >&2; exit 3; }
echo "== merged: #$PR, $BRANCH now $ref"
