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
# How it looks: it pages through every pull request in the repository, open and
# closed, and compares the head branch NAME across all of them, not the head
# repository. The first version asked the API for head=<owner>:<branch>, which
# silently never sees a pull request opened from a fork, because a fork's head
# is <fork-owner>:<branch>. Matching the name over the whole list costs a few
# more requests and covers forks. Paging is what catches an older merged PR: the
# first version read one page of ten and could miss one.
#
# What it cannot prove, and says so: a fork PR whose branch was renamed before
# it merged, or a repository that has grown past the page cap, is outside the
# search. Both end in exit 3, never in exit 0.
#
# Exit 0: no merged PR for that branch name, push is fine (an open PR is named).
# Exit 2: a PR for that branch name is merged. Do not push; branch off master.
# Exit 3: the answer could not be established. Treat it as refused, never as
#         allowed: a check that cannot tell "nothing to check" from "the check
#         did not run" must never pass.
set -uo pipefail

repo=${1:-delwaqtyapp/delwaqty}
branch=${2:-$(git rev-parse --abbrev-ref HEAD)}
token=${GITHUB_TOKEN:-}
max_pages=${MAX_PAGES:-20}   # 20 x 100 = 2000 pull requests

if [ -z "$token" ]; then
  echo "refuse_push_to_merged_branch: GITHUB_TOKEN is not set" >&2
  exit 3
fi
if [ "$branch" = "HEAD" ] || [ -z "$branch" ]; then
  echo "refuse_push_to_merged_branch: detached HEAD, pass the branch name" >&2
  exit 3
fi

page=1
merged_hits=""
open_hits=""
capped=0
while :; do
  body=$(curl -s -H "Authorization: Bearer $token" \
    "https://api.github.com/repos/$repo/pulls?state=all&per_page=100&page=$page")
  if ! jq -e 'type=="array"' >/dev/null 2>&1 <<<"$body"; then
    echo "refuse_push_to_merged_branch: cannot read pull requests (page $page): $(jq -r '.message? // "no answer"' <<<"$body")" >&2
    exit 3
  fi
  merged_hits+=$(jq -r --arg b "$branch" '.[] | select(.head.ref == $b and .merged_at != null) | "  #\(.number) merged \(.merged_at) as \(.merge_commit_sha[0:9])  \(.title)"' <<<"$body")
  open_hits+=$(jq -r --arg b "$branch" '.[] | select(.head.ref == $b and .state == "open") | "  #\(.number) open at \(.head.sha[0:9])  \(.title)"' <<<"$body")
  if [ "$(jq 'length' <<<"$body")" -lt 100 ]; then
    break
  fi
  page=$((page + 1))
  if [ "$page" -gt "$max_pages" ]; then
    capped=1
    break
  fi
done

if [ -n "$merged_hits" ]; then
  echo "refuse_push_to_merged_branch: REFUSED - a PR for $branch is already merged:" >&2
  printf '%s\n' "$merged_hits" >&2
  echo "  A push here succeeds and lands nowhere. Branch off master instead." >&2
  exit 2
fi

if [ "$capped" -eq 1 ]; then
  echo "refuse_push_to_merged_branch: searched $max_pages pages and did not reach the oldest PR, so it cannot prove $branch was never merged" >&2
  exit 3
fi

if [ -z "$open_hits" ]; then
  echo "refuse_push_to_merged_branch: no PR for $branch in $page page(s), push allowed"
else
  echo "refuse_push_to_merged_branch: push allowed, this branch's open PR:"
  printf '%s\n' "$open_hits"
fi
exit 0
