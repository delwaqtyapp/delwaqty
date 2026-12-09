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
SELF_TEST=0

while [ $# -gt 0 ]; do
  case "$1" in
    --pr) PR="${2:-}"; shift 2 ;;
    --method) METHOD="${2:-}"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
    --self-test) SELF_TEST=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [ "$SELF_TEST" = 0 ]; then
  [ -n "$PR" ] || { echo "usage: tool/merge_pr.sh --pr N [--method merge|squash|rebase] [--dry-run] | --self-test" >&2; exit 2; }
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
if [ "$SELF_TEST" = 0 ]; then
  [ -n "$token" ] || { echo "REFUSED: no GITHUB_TOKEN or TOKEN in the environment." >&2; exit 2; }
fi
export GITHUB_TOKEN="$token"

api="https://api.github.com/repos/$REPO"
get() { curl -sS -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" "$1"; }


# --- rule: a migration numbered at or below master's high-water can never run ------------------
# The chain applies migrations by number, so a file numbered below the highest already on the
# branch lands behind files that have already run and is never applied. The question the applier
# asked tonight was "is this file older than the mark"; the question that decides it is "has this
# file any chance of being applied", and the answer for a number at or below the high-water is no.
# A truncated tree listing is a refusal, not a warning: a high-water you cannot prove is not one.
highwater_decision() { # $1 tree.json  $2 files.json
  python3 - "$1" "$2" <<'PYH'
import json, re, sys
tree = json.load(open(sys.argv[1]))
files = json.load(open(sys.argv[2]))
if tree.get("truncated"):
    print("REFUSED: the branch tree listing was truncated, so the migration high-water cannot be proven. Nothing merged.")
    sys.exit(1)
blobs = {e["path"] for e in tree.get("tree", []) if e.get("type") == "blob"}
nums = [int(m.group(1)) for e in tree.get("tree", [])
        for m in [re.match(r"^supabase/migrations/(\d+)", e.get("path", ""))] if m]
hi = max(nums) if nums else 0
bad = []
for f in files:
    if f.get("status") != "added":
        continue
    name = f.get("filename", "")
    m = re.match(r"^supabase/migrations/(\d+)", name)
    if not m or name in blobs:   # a stale PR reports a file master already has as added
        continue
    if int(m.group(1)) <= hi:
        bad.append((name, int(m.group(1))))
print("high-water: the branch's highest migration is %d" % hi)
if bad:
    for name, n in bad:
        print("  REFUSED: %s is numbered %d, at or below the high-water %d, so the chain can never apply it" % (name, n, hi))
    sys.exit(1)
print("  every added migration is numbered above the high-water")
PYH
}

# --- the merge request body -------------------------------------------------------------------
# Every merge commit tonight carries what the merge rested on: the head, the merge base and how
# far behind the branch was. A default GitHub message would delete that record, so the fields are
# built here and asserted by the self-test.
merge_payload() { # $1 head  $2 method  $3 merge_base  $4 behind_by
  python3 - "$1" "$2" "$3" "$4" <<'PYP'
import json, sys
head, method, mb, behind = sys.argv[1:5]
print(json.dumps({
    "sha": head,
    "merge_method": method,
    "commit_title": "Merged by Delwaqty CI lane",
    "commit_message": "head %s; merge base %s; behind_by %s at merge" % (head, (mb or "")[:9], behind),
}))
PYP
}

# --- the merge record must have values, not blanks --------------------------------------------
# A compare call that fails or answers without a merge base would leave the commit message saying
# "head X; merge base ; behind_by  at merge" - a record that is present, populated with nothing,
# and reads as evidence. That is worse than no record, so an incomplete compare refuses the merge
# (exit 2, could-not-run) instead of merging with blanks.
merge_fields() { # $1 compare.json -> "merge_base behind_by"
  python3 - "$1" <<'PYF'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception as e:
    print("REFUSED: the compare of the head against the branch could not be read (%s), so the merge record would be empty. Nothing merged." % str(e)[:120])
    sys.exit(2)
mb = (d.get("merge_base_commit") or {}).get("sha") or ""
behind = d.get("behind_by")
if not mb or behind is None:
    print("REFUSED: the compare answered without a merge base or behind_by, so the merge record would say head, merge base and behind_by and have none of them. Nothing merged.")
    sys.exit(2)
print("%s %s" % (mb, behind))
PYF
}

self_test() {
  local tmp pass=0 failn=0
  tmp=$(mktemp -d)
  jq -n '{truncated:false, tree:[{path:"supabase/migrations/1273_x.sql",type:"blob"},{path:"supabase/migrations/DEPENDENCIES.txt",type:"blob"}]}' > "$tmp/tree.json"
  jq -n '{truncated:true, tree:[]}' > "$tmp/trunc.json"
  jq -n '[{status:"added",filename:"supabase/migrations/1274_y.sql"}]' > "$tmp/above.json"
  jq -n '[{status:"added",filename:"supabase/migrations/1200_y.sql"}]' > "$tmp(below).json" 2>/dev/null || true
  jq -n '[{status:"added",filename:"supabase/migrations/1200_y.sql"}]' > "$tmp/below.json"
  jq -n '[{status:"added",filename:"supabase/migrations/1273_x.sql"}]' > "$tmp/existing.json"
  run() { # name want tree files
    local name=$1 want=$2 out got
    out=$(highwater_decision "$3" "$4" 2>&1); got=$?
    if [ "$got" = "$want" ]; then pass=$((pass+1)); echo "PASS  $name (exit $got)";
    else failn=$((failn+1)); echo "FAIL  $name (exit $got, wanted $want): $out"; fi
  }
  run "an added migration above the high-water passes" 0 "$tmp/tree.json" "$tmp/above.json"
  run "an added migration at or below the high-water is refused" 1 "$tmp/tree.json" "$tmp/below.json"
  run "a file the branch already has is not counted as added" 0 "$tmp/tree.json" "$tmp/existing.json"
  run "a truncated tree listing is refused" 1 "$tmp/trunc.json" "$tmp/above.json"

  local payload
  payload=$(merge_payload 1111111111111111111111111111111111111111 merge 2222222222222222222222222222222222222222 3)
  local ok=1
  [ "$(jq -r .sha <<<"$payload")" = "1111111111111111111111111111111111111111" ] || ok=0
  [ "$(jq -r .merge_method <<<"$payload")" = "merge" ] || ok=0
  [ "$(jq -r .commit_title <<<"$payload")" = "Merged by Delwaqty CI lane" ] || ok=0
  grep -q 'merge base 222222222; behind_by 3' <<<"$(jq -r .commit_message <<<"$payload")" || ok=0
  if [ "$ok" = 1 ]; then pass=$((pass+1)); echo "PASS  the merge body pins the head and records the merge base and behind_by";
  else failn=$((failn+1)); echo "FAIL  the merge body: $payload"; fi

  jq -n '{behind_by:3, merge_base_commit:{sha:"2222222222222222222222222222222222222222"}}' > "$tmp/cmp_ok.json"
  jq -n '{behind_by:0}' > "$tmp/cmp_nomb.json"
  printf 'not json' > "$tmp/cmp_bad.json"
  runf() { # name want file
    local name=$1 want=$2 out got
    out=$(merge_fields "$3" 2>&1); got=$?
    if [ "$got" = "$want" ]; then pass=$((pass+1)); echo "PASS  $name (exit $got)";
    else failn=$((failn+1)); echo "FAIL  $name (exit $got, wanted $want): $out"; fi
  }
  runf "a compare with a merge base and behind_by is accepted" 0 "$tmp/cmp_ok.json"
  runf "a compare without a merge base refuses the merge" 2 "$tmp/cmp_nomb.json"
  runf "an unreadable compare refuses the merge" 2 "$tmp/cmp_bad.json"

  echo "self-test: $pass passed, $failn failed"
  rm -rf "$tmp"
  [ "$failn" = 0 ]
}

if [ "$SELF_TEST" = 1 ]; then self_test; exit $?; fi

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
for part in tool/check_required_contexts.py tool/required_contexts_baseline.txt tool/merge_gate.sh tool/scope_gate.py; do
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

echo "== 0. migration numbers against the branch's high-water"
tmpd=$(mktemp -d)
get "$api/git/trees/$BRANCH?recursive=1" > "$tmpd/tree.json"
get "$api/pulls/$PR/files?per_page=100" > "$tmpd/files.json"
if ! highwater_decision "$tmpd/tree.json" "$tmpd/files.json"; then
  echo "REFUSED: this pull request adds a migration the chain can never apply. Nothing merged." >&2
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


echo "== 2. the gate at that head"
if ! bash tool/merge_gate.sh --pr "$PR" --repo "$REPO"; then
  echo "REFUSED: the gate did not pass at $head. Nothing merged." >&2
  exit 1
fi

echo "== 2b. the verdicts cover the diff"
python3 tool/scope_gate.py --pr "$PR" --head "$head" --repo "$REPO"
sg=$?
if [ "$sg" != 0 ]; then
  case "$sg" in
    2) echo "REFUSED: the scope gate could not read the verdicts or the diff (exit 2)." >&2; exit 2 ;;
    *) echo "REFUSED: the verdicts do not cover every path in this diff (exit $sg). Nothing merged." >&2; exit 1 ;;
  esac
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
get "$api/compare/$head...$BRANCH" > "$tmpd/compare.json"
fields=$(merge_fields "$tmpd/compare.json") || { echo "$fields" >&2; exit 2; }
mb=${fields% *}; behind=${fields##* }
out=$(curl -sS -w '\n%{http_code}' -X PUT -H "Authorization: Bearer $token" -H "Accept: application/vnd.github+json" \
  "$api/pulls/$PR/merge" \
  -d "$(merge_payload "$head" "$METHOD" "$mb" "$behind")")
body="${out%$'\n'*}"; code="${out##*$'\n'}"
echo "   HTTP $code $body"
[ "$code" = 200 ] || { echo "REFUSED: the merge endpoint did not accept the merge. Nothing to verify." >&2; exit 3; }

echo "== 4. read it back"
merged=$(get "$api/pulls/$PR" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("merged"))')
ref=$(get "$api/git/ref/heads/$BRANCH" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("object",{}).get("sha") or "")')
echo "   PR merged: $merged   $BRANCH at: $ref"
[ "$merged" = "True" ] || { echo "NOT CONFIRMED: the API said 200 but the PR does not read as merged." >&2; exit 3; }
echo "== merged: #$PR, $BRANCH now $ref"
