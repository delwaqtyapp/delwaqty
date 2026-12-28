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
# Usage: tool/merge_pr.sh --pr N [--method merge|squash|rebase] [--carry-from SHA] [--dry-run]
#
# Every API call it makes goes through tool/net_call.sh, which announces the call before it blocks
# and bounds it. MERGE_API_TIMEOUT (default 90) is the bound for each one.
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
    --method) METHOD="${2:-}"; shift 2 ;;
    --carry-from) CARRY="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

[ -n "$PR" ] || { echo "usage: tool/merge_pr.sh --pr N [--method merge|squash|rebase] [--carry-from SHA] [--dry-run]" >&2; exit 2; }
# The carry is asked for explicitly, never inferred, and it names a commit rather than a branch for
# the same reason the gate refuses one: a branch or a short sha names a different commit tomorrow, and
# what the operator is asserting is that the verdicts at this head still apply to the merge.
if [ -n "$CARRY" ] && ! printf '%s' "$CARRY" | grep -Eq '^[0-9a-f]{40}$'; then
  echo "REFUSED: --carry-from '$CARRY' is not a full 40-character lowercase commit sha. A branch or a short sha names a different commit tomorrow." >&2
  exit 2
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
# EVERY API CALL GOES THROUGH tool/net_call.sh. It prints what it is about to do before it blocks
# and bounds the call, so a stall leaves evidence and a kill is reported instead of looking like
# work. The gate's api() has done this since 2026-12-22; the merge path did not, and the 100-second
# silence that cost a merge slot was one of these calls. A GET writes nothing, so it is declared
# retry-safe; the merge POST below is not, because a POST that printed nothing may already have
# been received.
API_TIMEOUT="${MERGE_API_TIMEOUT:-90}"
# THE 175 RETRY, which the wrapper's header promises and this caller has to perform: 175 means the
# child was killed and wrote nothing at all, and the rule is to retry the same call ONCE, at once,
# before deferring. A second 175 is a finding, not a reason for a third attempt. It is here rather
# than left to the operator because a GET that wrote nothing has no state to be confused about, and
# because a reader of the comment above would otherwise assume the retry already happened.
get() {
  local out rc
  out=$(bash tool/net_call.sh --label "api $1" --timeout "$API_TIMEOUT" --retry-safe -- curl -sS -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" "$1")
  rc=$?
  if [ "$rc" = 175 ]; then
    echo "   net: the call wrote nothing before it was killed; retrying it once, as the wrapper's contract says" >&2
    out=$(bash tool/net_call.sh --label "api $1 (retry after 175)" --timeout "$API_TIMEOUT" --retry-safe -- curl -sS -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" "$1")
    rc=$?
    [ "$rc" = 175 ] && echo "   net: the retry also wrote nothing before it was killed; a second 175 is a finding, not a reason for a third attempt" >&2
  fi
  printf '%s' "$out"
  return "$rc"
}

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
# runs a copy that differs from the branch it is merging into. tool/lanes.txt is on the list
# because merge_gate.sh reads it from its own directory: a fresh script beside a stale registry
# decides who may approve by a list the branch does not have, and a lane removed from the branch
# would still be honoured here. That is the accept direction, which is the one that costs.
for part in tool/check_required_contexts.py tool/required_contexts_baseline.txt tool/merge_gate.sh tool/net_call.sh tool/lanes.txt; do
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


if [ -n "$CARRY" ]; then
  echo "== carry-from: $CARRY (the gate will carry the verdicts at that head)"
fi

echo "== 2. the gate at that head"
gate_args=(--pr "$PR" --repo "$REPO")
[ -n "$CARRY" ] && gate_args+=(--carry-from "$CARRY")
if ! bash tool/merge_gate.sh "${gate_args[@]}"; then
  echo "REFUSED: the gate did not pass at $head. Nothing merged." >&2
  exit 1
fi

if [ "$DRY" = 1 ]; then
  if [ -n "$CARRY" ]; then
    echo "== dry run: both checks passed at $head; a real run would $METHOD #$PR at $head, carrying verdicts from $CARRY now."
  else
    echo "== dry run: both checks passed at $head; a real run would $METHOD #$PR now."
  fi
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
out=$(bash tool/net_call.sh --label "merge POST #$PR" --timeout "$API_TIMEOUT" -- curl -sS -w '\n%{http_code}' -X PUT -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" \
  "$api/pulls/$PR/merge" \
  -d "$(python3 -c 'import json,sys; print(json.dumps({"sha": sys.argv[1], "merge_method": sys.argv[2]}))' "$head" "$METHOD")")
post_rc=$?
# 174 means the wrapper killed the POST at its limit and will not claim it was retry-safe: the
# request may have been received. A partial body here would read as "the endpoint refused", which
# is a different and much more comfortable story than "unknown", so it is refused by name.
if [ "$post_rc" = 174 ]; then
  echo "UNKNOWN: the merge POST was killed at its ${API_TIMEOUT}s limit, so whether it landed is not known." >&2
  echo "Read #$PR and origin/$BRANCH before repeating it, and do not re-run this script blind." >&2
  exit 3
fi
body="${out%$'\n'*}"; code="${out##*$'\n'}"
echo "   HTTP $code $body"
if [ "$code" != 200 ]; then
  # Name the state, not only the status code. A 405 from this endpoint is "the head is behind the
  # base", and a 405 that says only "not accepted" sends a reader to the gate, the verdicts and the
  # checks when the answer is one merge-up away. mergeStateStatus is the field that distinguishes
  # the cases the status code collapses: BEHIND is a stale head, BLOCKED is a required context that
  # is red or missing, DIRTY is a conflict, DRAFT is a draft. A could-not-read is said out loud
  # rather than printed as a state, because "unknown" and "behind" send a reader two different ways.
  state=$(get "$api/pulls/$PR" 2>/dev/null | python3 -c 'import json,sys
d=json.load(sys.stdin)
print(d.get("mergeStateStatus") or "")' 2>/dev/null) || state=""
  case "$state" in
    BEHIND) meaning="the head is behind the base branch: merge the base in, or rebase, then gate the new head" ;;
    BLOCKED) meaning="a required context is red or missing at this head" ;;
    DIRTY) meaning="the head conflicts with the base branch" ;;
    DRAFT) meaning="the pull request is a draft" ;;
    UNSTABLE) meaning="a non-required context is red or still running" ;;
    CLEAN|HAS_HOOKS) meaning="nothing in the state explains the refusal; read the response body above" ;;
    UNKNOWN) meaning="GitHub has not finished computing the state, so this refusal is not yet attributable to the head" ;;
    "") meaning="could not be read from the API, so this run cannot say why" ;;
    *) meaning="unrecognised state" ;;
  esac
  echo "   mergeStateStatus: ${state:-unreadable} - $meaning"
  echo "REFUSED: the merge endpoint did not accept the merge. Nothing to verify." >&2
  exit 3
fi

echo "== 4. read it back"
merged=$(get "$api/pulls/$PR" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("merged"))')
ref=$(get "$api/git/ref/heads/$BRANCH" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("object",{}).get("sha") or "")')
echo "   PR merged: $merged   $BRANCH at: $ref"
[ "$merged" = "True" ] || { echo "NOT CONFIRMED: the API said 200 but the PR does not read as merged." >&2; exit 3; }
echo "== merged: #$PR, $BRANCH now $ref"
