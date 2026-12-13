# Heads the merge gate cannot clear

Measured on 2026-12-09 against PR #1387 (branch `lane/1262-insurance-zero-hold-release`, migration 1262). Every claim below is from the GitHub API at the time it says, with the run or comment ids that produced it. Nothing here is inferred from a check summary: where the gate writes to its job log and leaves the check summary empty, the log is quoted.

## What happens

`verdict-lanes` is a required context on `master`. It runs on every push, needs two verdict comments naming the head, and fails when it finds none. A verdict cannot exist until after the code it reviews, so **the first run of the context on any new head necessarily fails.**

That failure is recorded on the head and does not go away. A later run on the same head that passes does not clear it:

- head `3c21f59d04e45b53931163c031860539d102e425`: `verdict-lanes` 148253614750 **cancelled** at 11:16:32Z, 148264648091 **success** at 11:35:15Z with "GATE PASS". Both verdicts named that head (7549599848, 7549622218). Rollup `FAILURE`, `mergeStateStatus` `BLOCKED`.
- head `b2bb809dda4a857fd2c4212153ff45f0b40dbc2a` (an empty commit, tree identical to `3c21f59d`): `verdict-lanes` 148269083036 **failure** 11:44:52Z, a second **failure** at 12:04:31Z, 148284439804 **success** 12:08:52Z with "GATE PASS". Both verdicts named that head (7550483635, 7550487049). Rollup `FAILURE`, `mergeStateStatus` `BLOCKED`.

The merge call is the authoritative answer, and it says the same thing:

```
PUT /repos/delwaqtyapp/delwaqty/pulls/1387/merge   {"merge_method":"merge"}
HTTP 405
{
  "message": "Required status check \"verdict-lanes\" is failing.",
  "documentation_url": "https://docs.github.com/articles/about-protected-branches",
  "status": "405"
}
```

So on this repository a head that has ever carried a non-success conclusion for a required context cannot be merged, and `statusCheckRollup` reads the worst conclusion across every run of the name rather than the latest one.

## What does not clear it

- **Re-requesting the failed run.** `POST /repos/.../check-runs/148253614750/rerequest` returns **HTTP 422, "This check run is not rerequestable"**. A cancelled run cannot be re-run through the API.
- **A later successful run on the same head.** Measured above: the success at 12:08:52Z is on the same head as the failure at 11:44:52Z, and the merge still returns 405.
- **The `gate-rerun` label.** It fires a fresh `pull_request` event and a new run; it does not remove the earlier conclusion from the head.
- **A new head.** It removes a *cancelled* run, because a cancelled run belongs to the head it happened on. It does not make the context satisfiable: the new head's own first run happens before its verdicts exist, so it fails, and the head is blocked for the same reason. `b2bb809d` is the evidence.

## The rule this gives the lanes

Re-posting a verdict request on a head that already has one is not free. Each comment triggers a gate run; a run that is cancelled, or that fails before the verdicts exist, stays on the head. Post a re-verdict request only when the head changed or the verdict genuinely needs redoing, and post one at a time: a second request while a run is in flight is what leaves a cancelled run behind.

## The design fault, and the change that would fix it

A required context that runs before its own inputs exist can only pass on a head it has already seen. It blocks all new work and passes only re-runs, which is the opposite of what a required check is for.

The change: **the verdict check reports neutral, not failure, when no verdict exists for the head yet.** Neutral does not satisfy a required check, so the merge stays blocked - the safety property is preserved - but the head is not permanently poisoned, and a later run on the same head can satisfy the context once the verdicts land. Making the context advisory instead would lose the block entirely. Moving the verdicts to a different trigger does not help: a verdict is a response to the code, so it always follows the first run.

This is a proposal, recorded on 2026-12-09. It is not implemented, and no file under `.github/workflows/` was changed by the change that added this document.

## If you are looking at a blocked head

1. Read the merge call's refusal, not the check list. `405` with "Required status check ... is failing" means the head has a non-success conclusion somewhere in its history, whatever the panel shows.
2. List every run of the required name on the head, with conclusions. One non-success anywhere is enough.
3. There is no way to clear it on that head. The decision is a new head, or a change to the gate. Take it to the owner; do not push heads one after another, because each one costs a full CI cycle, two verdicts and a re-verdict request, and lands in the same place.
