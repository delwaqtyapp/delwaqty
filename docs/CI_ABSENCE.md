# When a check cannot run, it must say so

Two incidents in this repository, one night apart, are the same defect arriving by two routes. Both
were found on 2026-12-07/08 while reviewing a stack of pull requests. The lesson is in the
comparison at the end, not in either story.

## 1. Runs that wrote no check at all

`.github/workflows/pr-base-guard.yml` used to run on `pull_request_target`. This repository is
public, and GitHub restricts `pull_request_target` on public repositories by default. The
restriction does not fail the job: it refuses to start the workflow. Every run in that period is a
`startup_failure` with zero jobs and no check run written on any commit.

The count is not a number to be remembered. Count it. Bound the window, because a filtered search
has a ceiling and a list that grows while you page it will double-count:

```bash
set -o pipefail
# 06:00Z-12:00Z on 2026-12-06 is the window this incident happened in
n=$(gh api --paginate "repos/delwaqtyapp/delwaqty/actions/workflows/pr-base-guard.yml/runs?per_page=100&created=2026-12-06T06:00:00Z..2026-12-06T12:00:00Z" \
  --jq '.workflow_runs[].conclusion' | awk '/^startup_failure$/{n++} END{print n+0}') \
  || { echo "the count failed; there is no number"; exit 1; }
echo "$n"
```

That returned **580** on 2026-12-08T02:47Z, out of 720 runs created in the window. The first startup
failure is 06:03:54Z and the last is 09:26:27Z, both on `pull_request_target`. Zero before the
window, zero after it.

For every workflow at once - is anything else failing this way - the same count per file:

```bash
set -o pipefail
list=$(gh api --paginate repos/delwaqtyapp/delwaqty/actions/workflows --jq '.workflows[].path') \
  || { echo "the workflow list failed; there is no scan"; exit 1; }
for w in $list; do
  b=${w##*/}   # the runs endpoint takes the file name, not the path: with the path it 404s
  out=$(gh api --paginate \
    "repos/delwaqtyapp/delwaqty/actions/workflows/$b/runs?per_page=100&created=2026-12-06T06:00:00Z..2026-12-06T12:00:00Z" \
    --jq '.workflow_runs[].conclusion') || { echo "FAILED $b"; exit 1; }
  printf '%s  %s\n' "$(printf '%s\n' "$out" | awk '/^startup_failure$/{n++} END{print n+0}')" "$b"
done | sort -rn | head
```

Run per workflow over that window on 2026-12-08, `pr-base-guard.yml` returns 580 and every other
workflow returns 0.

Two things to know about that loop before you trust a zero out of it. It needs `--paginate` on the
workflow list too: the first version of this document read page one of it, which is 30 of the
repository's workflows, so the paragraph below that warns the API's count and the tree disagree was
itself written from a truncated scan. And it has to fail loudly: `grep -c` prints 0 and exits
non-zero when it matches nothing, and a `gh api` that fails prints nothing at all, so a loop without
error handling reports a clean zero for every workflow when the token is bad. A zero from a command
that failed is not a zero, and a scan that comes back all zeros is not good news until it has
returned a nonzero once. The general form, which covers every count in this document: a number whose
provenance is a pipe that might have failed is not a number. If a count cannot be established, say
that, and print nothing.

Three traps in measuring this, all of which bit while this note was being written, and all three are
the same trap: a count that comes back clean about an object it was not looking at.

1. **The ceiling on a filtered search.** GitHub's REST documentation for workflow runs says "This
   endpoint will return up to 1,000 results for each search when using the following parameters:
   actor, branch, check_suite_id, created, event, head_sha, status"
   (docs.github.com/en/rest/actions/workflow-runs). That is a cap on the result set, not on the
   paginator: the `gh api` manual says `--paginate` requests every page "until there are no more
   pages of results" (cli.github.com/manual/gh_api). So a window holding more than 1,000 runs cannot
   be counted in one query however you paginate it, and the repository-wide run list for this
   incident window holds 1,614. Split the window until each piece is under the ceiling, which is
   what the window above is sized for.
2. **Drift.** Paging a list that is still being appended to moves the page boundaries under the
   reader. Paging this workflow's whole history returned 586 where the window returns 580, and the
   difference was six runs read twice, not six runs.
3. **The wrong list.** The Actions API lists 30 workflows for this repository; master has 17
   workflow files. The difference is files that exist only on other branches, `diag-*` and
   `tmp-proof-*` among them. Someone who asks the API what runs on master will conclude there are 30
   live workflows and then fail to find thirteen of them. A question about what runs on master has
   to be answered from the tree.

The numbers in this section will be wrong within a week. The commands will not.

The header of that workflow used to say 509. It was correct when written and wrong a day later, and
nothing about writing it made it check itself. A comment that says how to check ages well; a
comment that says what someone once found ages into a lie. The header should be replaced with the
command above - that is a one-file change to a comment and it has not been done yet.

What it cost: for the whole period, `PR base branch` was a required check on master that never
reported. In the pull request UI an absent check and a passing check look the same to anyone
scanning the list. Nothing was red. Nothing was green. Nobody was told anything.

The fix that landed before this note: the trigger moved from `pull_request_target` to
`pull_request`, so the workflow always starts and always writes a check. The cost of that move is
stated in the file: with `pull_request`, GitHub reads the workflow from the pull request's own
merge commit, so a PR could edit the guard judging it. Two things hold that - the check name is
required, so a PR that deletes the file reports nothing and cannot merge, and `workflow-lint.yml`
fails any PR whose copy of the file differs from the base branch's.

## 2. PR 753: green and mergeable on a dead base

PR 753 sat green, mergeable and unreviewed all night with its base set to a branch that had already
merged into master. Every check on it was green because every check ran against the branch it
targeted, which was the thing that was wrong. Merging it would have written to a dead branch,
reported success, and left master unchanged.

Nobody lied and nothing failed. The checks were answering a question nobody had asked.

The guard that exists now answers part of that question, and it is worth being exact about which
part. `pr-base-guard.yml` runs on `pull_request` for `opened`, `synchronize`, `reopened`, `edited`
and `ready_for_review`, and it flags a pull request whose base is not master or whose base has
already merged or closed. A deliberate stack is allowed only when the body carries one fixed line,
`Stacked-on: #<number>`, naming a pull request that is open and whose head is this PR's base branch.
A stack nobody wrote down is indistinguishable from a mistake.

A parent merging is not one of those five events. A child that went green before its parent merged
stays green, on a base that is now dead, and nothing re-examines it: the merge changes the parent,
not the child. That is the case `dead-base-sweep.yml` exists to close, and its schedule is paused.
So the guard catches the dead bases it is asked about at the moments it is asked, and the sweep would
catch the ones nobody asked about. Only one of the two is running, and the paragraph below is where
the other one says so in its own words.

## The rule

**A check that cannot run must report "cannot judge". It must never report nothing.**

An absent check and a passing check render identically. Anything anyone concluded from that silence
is unsupported, and there is no way to tell afterwards which conclusions those were.

## Two gaps, two answers, and why the difference is the whole lesson

This repository has two live gaps of exactly this kind. They are the same question - what does the
absence of a check mean here - answered in opposite ways.

| | `pr-base-guard.yml`, 2026-12-06 | `dead-base-sweep.yml`, 2026-12-07 |
| --- | --- | --- |
| What is missing | the check never started | the sweep never runs on a timer |
| Was it noticed | no | yes, by the person who paused it |
| Is the reason recorded | no, because nobody knew | yes, at the top of the file |
| What a reader sees | a green-looking PR list | a paused schedule and a stated reason |
| What it costs to reason about | impossible: silence has no cause | the reason, and what would unblock it |

**The paused nightly sweep.** `dead-base-sweep.yml` has its `schedule:` block commented out and
only `workflow_dispatch` active. It is the coverage for pull requests whose base branch predates
the guard, which get no run at all from the `pull_request` trigger. It was paused on 2026-12-07
before its first fire, with the reason written at the top of the file: its script,
`tool/check_pr_base.py`, carries thirteen open findings on #888 and none of them is fixed on
master.

The dispatch still existing is not a way around the pause, and it is worth saying so because it
looks like one. `base_guard_status()` in `tool/check_pr_base.py` recognises a guard only when the
copy of the workflow on the base starts on `pull_request_target`; the live guard now starts on
`pull_request`, so the sweep would judge every current base unguarded. With `--mark-unjudged` and
`checks: write`, a manual dispatch can therefore post a failing check under the guard's own name on
a pull request the live guard has already judged correctly. Do not run it by hand to get a verdict.
The pause is the state of that coverage, and it stays the state until the script knows the trigger
the guard actually uses.

That pause is the correct shape. A gap written down is coverage you can reason about: someone can
read why it is closed, decide whether the reason still holds, and reopen it. A gap that silently
reports nothing is coverage you believe you have. In a green UI the two are indistinguishable. In a
design review they are opposite, and only one of them can be fixed by someone who was not there.

The 580 and the pause are the same defect with one difference: one of them was written down at the
moment it was created. That is the whole lesson, and it is cheaper to apply than to learn.

## Other places this repository still relies on someone remembering

1. **The required check gates master only.** A required status check configured on master gates
   pull requests targeting master. It does not gate a merge into any other branch. Closing that gap
   is a repository ruleset with the check required for all branches, which is an admin change.
2. **A stale comment is a trap.** `pr-base-guard-manual.yml` still says "pr-base-guard.yml runs on
   `pull_request_target`". It no longer does. The next reader who trusts it will believe a guard is
   armed that is not: a stale comment inside the guard that exists to catch stale bases. It is a
   paragraph, not a line, so it gets its own change.
3. **Trigger audit, 2026-12-08.** Of the 17 workflow files in `.github/workflows/` on master, none
   has a live `pull_request_target` trigger; the remaining mentions are in comments. Ask the Actions
   API and it will say 30, which is the third trap above. Re-run rather than trusting this line:
   `git grep -nE '^\s*pull_request_target:' origin/master -- .github/workflows`

## What to check next time something is quiet

1. Did the workflow run at all? `startup_failure` runs have zero jobs; they appear under Actions but
   write no check on the commit.
2. If it ran, did it write a check on the commit being merged, or on some other commit?
3. Was the base branch the branch that would actually receive the merge?
4. Does the guard state what it could not judge, in words, on the pull request?
5. **When this check is green, what exactly did it look at?** If nobody can answer that in a
   sentence, the green means nothing yet. This is the cheapest question on the list and the one
   that would have caught both incidents above: the 580 looked at nothing at all, and PR 753's
   checks looked at a branch nobody was going to merge into.
