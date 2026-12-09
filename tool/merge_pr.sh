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
# Usage: tool/merge_pr.sh --pr N [--method merge|squash|rebase] [--dry-run]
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

while [ $# -gt 0 ]; do
  case "$1" in
    --pr) PR="${2:-}"; shift 2 ;;
    --method) METHOD="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

[ -n "$PR" ] || { echo "usage: tool/merge_pr.sh --pr N [--method merge|squash|rebase] [--dry-run]" >&2; exit 2; }
case "$METHOD" in merge|squash|rebase) ;; *) echo "unknown method: $METHOD" >&2; exit 2 ;; esac
token="${GITHUB_TOKEN:-${TOKEN:-}}"
[ -n "$token" ] || { echo "REFUSED: no GITHUB_TOKEN or TOKEN in the environment." >&2; exit 2; }
export GITHUB_TOKEN="$token"

api="https://api.github.com/repos/$REPO"
get() { curl -sS -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" "$1"; }

HOLD_FILE="tool/MERGE_HOLD"
if [ -e "$HOLD_FILE" ]; then
  echo "REFUSED: a hold on merges is in force ($HOLD_FILE)." >&2
  sed -n 's/^\(owner\|reason\|since\):[[:space:]]*/  \1: /p' "$HOLD_FILE" >&2
  echo "Nothing merged. Lifting the hold is a commit that removes the file." >&2
  exit 1
fi

# Fail closed on a missing part. A merge path that skips a check because the check is not where
# it expected is worse than no merge path, because it will be trusted.
for part in tool/check_required_contexts.py tool/required_contexts_baseline.txt tool/merge_gate.sh; do
  [ -f "$part" ] || {
    echo "REFUSED: $part is missing, so the merge cannot be checked. Nothing merged." >&2
    exit 1
  }
done

echo "== 1. protection on $BRANCH, read now"
python3 tool/check_required_contexts.py
prc=$?
if [ "$prc" != 0 ]; then
  case "$prc" in
    1) echo "REFUSED: the required contexts on $BRANCH differ from tool/required_contexts_baseline.txt (exit 1)." >&2
       echo "A merge now would merge under protection nobody decided on. Fix the protection, or change the baseline in a commit with the reason." >&2 ;;
    2) echo "REFUSED: the protection check could not read the protection (exit 2)." >&2
       echo "A check that cannot tell 'nothing to check' from 'the check did not run' must never pass, so this is a refusal and not an advisory." >&2 ;;
    *) echo "REFUSED: the protection check failed with exit $prc." >&2 ;;
  esac
  exit 1
fi

head=$(get "$api/pulls/$PR" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("head",{}).get("sha") or "")')
[ -n "$head" ] || { echo "REFUSED: could not read the head of #$PR." >&2; exit 2; }
echo "== head of #$PR: $head"

echo "== 2. the gate at that head"
if ! bash tool/merge_gate.sh --pr "$PR" --repo "$REPO"; then
  echo "REFUSED: the gate did not pass at $head. Nothing merged." >&2
  exit 1
fi

if [ "$DRY" = 1 ]; then
  echo "== dry run: both checks passed at $head; a real run would $METHOD #$PR now."
  exit 0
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
