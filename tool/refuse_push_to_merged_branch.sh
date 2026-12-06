#!/usr/bin/env bash
# Refuse to push to a branch whose pull request is already merged.
#
# A merged PR's branch still accepts a push and the push still reports success:
# the ref moves, the PR page keeps showing the old head, and the commit lands
# nowhere. Nothing warns you. This happened here: the migration-number section
# was pushed to #769's branch after #769 merged at 01:25:30Z, and it was never
# on master until it was re-landed in #794.
#
# The rule is not enough, so this is the check. Run it before the push:
#
#   GITHUB_TOKEN=... tool/refuse_push_to_merged_branch.sh
#   GITHUB_TOKEN=... tool/refuse_push_to_merged_branch.sh delwaqtyapp/delwaqty some/branch
#
# Exit 0: no merged PR for that head, push is fine (an open PR is reported).
# Exit 2: a PR for that head is merged. Do not push; branch off master instead.
# Exit 3: the answer could not be read. Treat it as refused, never as allowed.
set -uo pipefail

repo=${1:-delwaqtyapp/delwaqty}
branch=${2:-$(git rev-parse --abbrev-ref HEAD)}
token=${GITHUB_TOKEN:-}

if [ -z "$token" ]; then
  echo "refuse_push_to_merged_branch: GITHUB_TOKEN is not set" >&2
  exit 3
fi

owner=${repo%%/*}
q=$(jq -rn --arg h "$owner:$branch" '$h|@uri')
json=$(curl -s -H "Authorization: Bearer $token" \
  "https://api.github.com/repos/$repo/pulls?state=all&head=$q&per_page=10")

if ! jq -e 'type=="array"' >/dev/null 2>&1 <<<"$json"; then
  echo "refuse_push_to_merged_branch: cannot read PRs for $branch: $(jq -r '.message? // "no answer"' <<<"$json")" >&2
  exit 3
fi

merged=$(jq -r '[.[] | select(.merged_at != null)] | length' <<<"$json")
if [ "$merged" -gt 0 ]; then
  echo "refuse_push_to_merged_branch: REFUSED - a PR for $branch is already merged:" >&2
  jq -r '.[] | select(.merged_at != null) | "  #\(.number) merged \(.merged_at) as \(.merge_commit_sha[0:9])  \(.title)"' <<<"$json" >&2
  echo "  A push here succeeds and lands nowhere. Branch off master instead." >&2
  exit 2
fi

if [ "$(jq -r '[.[] | select(.state=="open")] | length' <<<"$json")" -eq 0 ]; then
  echo "refuse_push_to_merged_branch: no PR for $branch yet, push allowed"
else
  jq -r '.[] | select(.state=="open") | "refuse_push_to_merged_branch: PR #\(.number) is open at \(.head.sha[0:9]), push allowed"' <<<"$json"
fi
exit 0
