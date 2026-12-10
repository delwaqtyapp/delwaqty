# The dead-base sweep's open findings

`tool/check_pr_base.py` publishes verdicts about other people's work: for a pull
request whose base branch cannot start the guard, it posts a failing `PR base
branch` check run on that pull request's head. Thirteen findings are open against
it. None is fixed on master; all thirteen are addressed in #888, which is open and
unmerged.

This file exists because the findings lived only in a conversation. It is the list,
so that the next person can act on it without the agent that found them, and so
that a run of the sweep can be read against what is known to be wrong with it.

Reconstructed on 2026-12-07 from #888's own account of the fix and from the code at
master `28b69c2b`. Every item names where it lives, so each can be checked against
the tree rather than taken on trust.

**Until these land, do not put the sweep back on a timer.** It is
`workflow_dispatch` only on purpose. A hand run before they land reports what it
could not check as if it had checked it.

## The findings

1. **Presence is not a run.** `base_guard_status` (`tool/check_pr_base.py:252`)
   concludes that the guard can start on a base branch by reading the *text* of the
   workflow file there. On 2026-12-06 master's own copy read correctly and 100 of
   100 `pull_request_target` runs of it were `startup_failure` with zero jobs. "The
   text says it can start" was true all day and meant nothing, so the verdict was
   suppressed exactly where it was needed. The answer has to come from observed
   runs, not from a file.

2. **A 404 is not an absence.** `api_maybe` (`:176`) answers `None` for a 404,
   `base_guard_status` (`:287`) turns that into "`GUARD_WORKFLOW` is not on
   `base`", and `mark_unjudged` (`:436`) publishes it as a failing check on the
   pull request's head. A read that did not happen becomes a statement about the
   branch.

3. **A `startup_failure` counted as an observation.** A run that started zero jobs
   is the exact silence this whole check exists to break. Counting it as "the guard
   ran here" is how a decorative guard keeps looking alive.

4. **The suppression rule reads the wrong source.** `mark_unjudged` suppressed a
   verdict only when the workflow YAML said the copy could start. The YAML is the
   thing that was wrong; the observation is the only thing that should suppress a
   verdict, and only when it is an observation of that head.

5. **Master's status published for a pull request based elsewhere.** Reporting
   master's guard state against a pull request whose base is another branch states
   something about the wrong branch. There is no master fallback in the fixed
   version.

6. **One guard path, discovered by name.** `GUARD_WORKFLOW` (`:749`) is a single
   literal path. After the guard moved to `pr-base-guard-target.yml`, a base branch
   may carry either path, and an older base carries the legacy one. A single path
   finds neither the renamed guard nor the copy that older branches still hold.

7. **`unknown` is not a kind of dead.** `sweep_rows` (`:689`) classifies a base with
   no pull request history as `unknown`. The tracker must show that as
   unclassifiable; presenting it as dead is a claim the sweep cannot support.

8. **A pull request title is not an identity.** `choose_tracker` (`:852`) and
   `tracker_issues` (`:866`) find the tracking issue by title, and anyone who can
   open an issue can copy a title. The tracker has to be recognised by a marker it
   writes itself.

9. **A verdict keyed by the head alone.** `verdict_key` (`:334`) needs all three of
   pull request, base and head. Keyed by the head, one pull request's
   reconciliation withdraws another's verdict when two share a commit, and a
   retarget is invisible.

10. **Withdraw after replace, never before.** The replacement verdict must be
    published before the old one is withdrawn, so a pull request never sits with no
    verdict at all in between.

11. **One failed retraction stops the rest.** `retract` (`:427`) raising inside
    `mark_unjudged`'s loop leaves every later row unpublished. The run has to carry
    on, publish everything it can, and fail at the end.

12. **A guard report is only evidence about that head.** `guard_reported` (`:404`)
    suppresses a verdict only for a report on that pull request's head. A run
    observed for the base proves the guard runs there and says nothing about this
    pull request, which keeps its verdict in different words.

13. **Red means "could not publish", not "found something".** The run turns red when
    a tracker write fails, a guard lookup errors, or GitHub rejects a verdict. It
    stays green when it merely finds wrong-base pull requests. A job that is red
    every night for finding something is a job people learn to ignore.

## What it would have done, for scale

Measured at 02:15 EET on 2026-12-07, before the first scheduled fire: 100 open pull
requests, 5 of them not based on master. Four of those five target branches that
carry a copy of the guard, so master's version would have published one verdict, on
#890, whose base `fix/926-wallet-credit-reference` carries no guard at all. That
claim is true on its face. The reason the first run still should not be an
unattended one is finding 1: the method behind every verdict in that run is the
method this repository disproved twice in one day.

## Turning it back on

Restore the `schedule:` block in `.github/workflows/dead-base-sweep.yml` in the same
change that lands these findings, and run it once by hand with `workflow_dispatch`
first, watching it. The first execution of a check that decides things about other
people's work should be observed rather than discovered.
