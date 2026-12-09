# CI run volume, and what was done about it

This file exists so that a future reader looking at a day of a few thousand workflow runs does not
conclude the team was careless. The volume is real, most of it came from two causes, one of them
was a correctness bug, and the repository is public on purpose.

## The repository is public on purpose

CI minutes are free on a public repository on this account, and private-repository minutes were
about 100 dollars a day at the volume this project produces. The owner decided to keep the
repository public until the work is finished. A slow, thorough CI that costs nothing is an
acceptable end state here; saving runner minutes is not worth a gap in what gates a merge.

So the changes below were made for correctness or for the responsiveness of the merge gate, not to
save money.

## What the volume looked like

Two independent readings.

The measurement lane read workflow runs for the half hour starting 11:12 on 2026-12-09: 500 runs
across 36 distinct head commits, 125 of them cancelled. Merge gate alone was 157 runs with 86
cancelled. That window is 11:12-11:40 UTC, which is 13:12-13:40 EET; the first version of this note
labelled it EET and the runs are not there. The same reading found 812 runs of the pull request base
branch guard in a day, and 35 groups of duplicate runs on the same head commit in a 500-run sample.

Counted here for the same window, 11:12-11:40 UTC: 535 runs across 37 distinct heads, 136
cancelled, of which Merge gate was 163 runs, PR verdict 78, PR base branch 67, Returns chain 35,
Migration applier self-test 34 and CI/CD 34. So in half an hour of a day this project produced more
merge gate runs than the whole of a quiet day.

Counted from the API here for the 24 hours before 2026-12-09T12:00Z, over the newest 1000 runs and
67 distinct heads:

| workflow | runs | cancelled |
| --- | --- | --- |
| Merge gate | 296 | 134 |
| PR verdict | 144 | 38 |
| PR base branch | 121 | 0 |
| CI/CD | 64 | 21 |
| Returns chain against the production gap | 63 | 0 |
| Migration applier self-test | 63 | 0 |
| ADR convention | 60 | 2 |
| CI list guard | 42 | 0 |
| Harness suites | 27 | 5 |
| SQL body fixtures | 23 | 0 |
| Migration number guard | 21 | 0 |
| Postcheck token guard | 21 | 0 |
| Workflow lint | 20 | 0 |
| Merge gate tests | 16 | 0 |
| POS Windows cashier | 12 | 0 |
| CodeQL | 3 | 0 |

95 head-and-workflow pairs had more than one run, which is 372 extra runs.

## The one that was a bug, not waste

The merge gate triggered on `issue_comment: [created, edited, deleted]` with
`cancel-in-progress: true` in a group keyed by pull request alone. So every comment on every pull
request started a gate run, and the next comment cancelled it. A cancelled run posts nothing, so a
head could end its life with a cancelled check under a required name and no success, and the only
way out was another event that posted one. On the money pull request this afternoon that is exactly
what happened: a comment landing mid-run cancelled the run that would have posted the required
check, and the branch needed an empty commit to escape. #1389 is the same poisoning from the other
side, an older red under the name refusing a head whose newest check was green.

The rule that came out of it, and the one to keep: **a head must never end its life with a
cancelled required check.** Waste is second to that.

What changed, all in this same change:

- `issue_comment` is `created` only. An edit or a deletion does not change anything the counted
  check reads: the counted check comes from the pull_request run, and the merge script reads the
  comments itself immediately before it merges. Dropping them costs a stale line in a job summary.
- The gate's concurrency group is per pull request, per head and per event, with
  `cancel-in-progress: false`. Two events at one head now run to completion instead of one killing
  the other.
- A run whose head has been superseded stops at its next poll instead of waiting out the wait
  deadline. It cannot change a verdict: the gate refuses on the same head mismatch a moment later,
  and the check run it leaves behind is a refusal about a dead head, which is not a required name
  at the live head.
- The comment job is renamed `verdict-report on comment`, because the gate reads a context row by
  exact name or by name plus a space (a matrix job is `<job> (1)`), and the old name started with
  `verdict-lanes `, so a red or cancelled report could be read as the required context. It keeps
  its own cancellable concurrency, since nothing under a required name comes from it.

## What was deliberately not done

Paths filters on the small guards, moving CI/CD to ready-for-review, and trimming the pull request
base guard's label triggers were all on the list as speed measures. They are worth doing only when
they are free: each one trades a run for a chance that a guard does not fire on a change that
affects it, and with public minutes there is nothing to buy with the saved run. They were left
alone rather than traded against a gap.

One of them is worth a look later, on its own terms rather than as a saving: CI/CD runs the full
matrix on every push to a pull request, so a branch pushed six times in an afternoon builds six
times and only the last build is read. Running it on ready-for-review would be the right shape if
someone wants to do it carefully, with the required contexts still reporting at the head that
merges.
