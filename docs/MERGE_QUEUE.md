# The merge queue: what has to be true before it is switched on

Status: prepared on this branch. Nothing here is active. No ruleset has been
applied and the queue is off; switching it on is the owner's call.

## Why

`strict` is on for master, so every pull request is unmergeable the moment
another pull request merges. Its head is behind, the green it bought is spent,
and it has to be updated and tested again. With fifteen merge-bound pull
requests that is fifteen re-runs of a suite whose critical path is about ten
minutes, and the backlog grows while they wait. On 2026-12-07 that showed up as
117 queued runs, 41 superseded runs cancelled, and a wait before a job even
started that grew from under a minute to almost eighteen.

A merge queue builds a batch of pull requests on a temporary ref, runs the
required checks once against that batch, and merges the batch when they pass.
One run per batch instead of one per head.

## The rule that has to hold first

Every required context must be produced under `merge_group`, or the queue
blocks.

A queue entry is not a pull request. It is a temporary ref the queue builds from
the batch, and it runs the workflows that exist on the base branch, triggered by
`merge_group`. If a workflow that produces a required check does not listen for
that event, the check is never produced for the entry. The queue does not read a
missing context as a pass: the entry waits for it until
`check_response_timeout_minutes` expires. That is the failure this branch exists
to avoid, and it is why the order below is fixed.

1. Land the `merge_group` triggers on master. Until they are on master they do
   not exist for the queue, because the queue runs the base branch's workflows.
2. Apply `.github/rulesets/merge-queue.json`.
3. Push one pull request through the queue and watch all six contexts report
   under `merge_group` before anything else is queued.

## Where each required context comes from under merge_group

| context | workflow | what changes for a queue entry |
| --- | --- | --- |
| Analyze & Format | ci.yml | nothing, the job runs as it does on a pull request |
| Test | ci.yml | nothing |
| Secret scan | ci.yml | nothing |
| pgTAP RLS negative tests | ci.yml | nothing, it is still decided by the detector and still reports skipped when the diff cannot reach the database |
| adr-convention | adr-convention.yml | the scope step diffs `origin/master...HEAD`, and HEAD is the batch, so the check answers for the batch |
| PR base branch | pr-base-guard.yml | there is no pull request and no base_ref, so the step says that and passes; a queue entry only exists for the branch the ruleset names |

The detector in ci.yml is the one job that needed real work. `github.base_ref`
is empty on `merge_group` and the base arrives as
`github.event.merge_group.base_sha`. Reading that sha is what keeps path
filtering working in the queue. Falling through to the "not a pull request"
branch would set both flags true and run the whole suite per batch.

## What the ruleset does, and what it does not

`.github/rulesets/merge-queue.json` is the payload for
`POST /repos/{owner}/{repo}/rulesets`. It carries the merge queue rule and
repeats the six required contexts, so the set the queue reads sits in one
reviewable file instead of being split between a ruleset and the legacy branch
protection rule.

Legacy branch protection is still in place and still requires the same five
contexts. Both apply. Moving those contexts into the ruleset and deleting the
legacy rule is a separate change and needs the owner's word.

## What is not proven yet

Nothing in this branch has run under `merge_group`. The event only exists once a
queue does, and a queue cannot be configured until these triggers are on master.
The first queue entry is the first test of this branch, which is why step 3 is
one pull request and not a release.

To turn it off, delete the ruleset. The triggers do nothing without a queue.
