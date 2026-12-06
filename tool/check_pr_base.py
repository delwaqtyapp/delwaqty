#!/usr/bin/env python3
"""Refuse a pull request whose base branch is not master, or is already dead.

The failure this exists for: PR 753 sat green, mergeable and unreviewed all night
with its base set to w875-admin-default-permissions-by-level, a branch that had
already been merged into master as #737. Merging it would have written its
migration into a dead branch, reported success, and left master unchanged. Nothing
on the surface of that PR distinguished it from a merge that worked - the checks
were green because they ran against the branch it targeted, which is exactly the
thing that was wrong.

So this check reads the one fact nobody was reading: the base. It fails when

  * the base is not master. The only base that lands on master is master, and a
    stack on another branch is a merge-order decision, not a default.
  * the base branch is dead - the PR that was its head has been merged or closed.
    A branch merged into master at 01:04 is not a place to put new work at 05:00,
    and a green run there proves only that the dead branch still builds.

The rule this file is held to: it must never report success for work it did not do.
Every failure mode below is one shape of that - a check that did not run, a verdict it
could not publish, a tracker it could not write, a base it could not classify. Where it
cannot do the thing, it says so and exits non-zero; where it can do only part of it, the
part it could not do is the report.

The message names the base it found, what happened to that branch, and the correct
base, so the fix is one click rather than an investigation.

Two modes:

  (no arguments)  check this PR, using the variables GitHub Actions sets for a
                  pull_request event. Exit 0 when the base is master.
  --sweep         list every open PR whose base is not master, and exit 1 if any.
                  For a nightly run or a queue check; the per-PR mode is the one
                  that runs on every PR without anyone remembering.
  --self-test     prove the classification fires on each shape, without network.

Exit codes: 0 fine, 1 findings, 3 could not run.
"""

import argparse
import base64
import json
import os
import re
import sys
import urllib.error
import urllib.request
from urllib.parse import quote

MASTER = "master"


def classify(base_prs):
    """Return (state, detail) for the branch that is this PR's base.

    base_prs is the list of pull requests whose head is that branch, as the API
    returns them. state is one of: dead-merged, dead-closed, alive, unknown.
    """
    if not base_prs:
        return "unknown", "no pull request has ever had this branch as its head"
    merged = [pr for pr in base_prs if pr.get("merged_at")]
    if merged:
        pr = merged[0]
        return "dead-merged", f"it was merged as #{pr['number']} at {pr['merged_at']}"
    closed = [pr for pr in base_prs if pr.get("state") == "closed"]
    if closed:
        pr = closed[0]
        return "dead-closed", f"it was closed unmerged as #{pr['number']}"
    open_prs = [pr for pr in base_prs if pr.get("state") == "open"]
    if open_prs:
        pr = open_prs[0]
        return "alive", f"it is still an open pull request, #{pr['number']}"
    return "unknown", "the branch's pull request is in a state this check does not know"


def problems(base, state, detail, pr_number=None):
    """Return the failure lines for a base branch, or [] when it is master."""
    if base == MASTER:
        return []
    where = f"#{pr_number}" if pr_number else "this pull request"
    if state == "dead-merged" or state == "dead-closed":
        consequence = (
            f"{where} targets {base}, and that branch is dead: {detail}. Merging it writes the "
            f"change into a branch master no longer follows, reports success, and leaves master "
            f"unchanged. Nothing else on this PR's checks can tell you that, because they all ran "
            f"against the same dead branch."
        )
    elif state == "alive":
        consequence = (
            f"{where} targets {base}, which is not master: {detail}. A stack on another branch is a "
            f"merge-order decision - if {base} lands first, this PR's work goes into a branch nobody "
            f"follows. Retarget it to master unless the order is deliberate and written down."
        )
    else:
        consequence = (
            f"{where} targets {base}, which is not master, and this check cannot tell what that "
            f"branch is: {detail}. The only base that lands on master is master."
        )
    return [
        consequence,
        f"Base found: {base}",
        f"Correct base: {MASTER}",
        f"Fix: retarget the pull request to {MASTER} (in the UI: Edit next to the title, then the "
        f"base branch; with the CLI: gh pr edit {pr_number or '<number>'} --base {MASTER}).",
        f"A retarget moves the pointer, it does not re-run anything: the checks on this PR were "
        f"earned against {base} and say nothing about {MASTER}. Push a new commit after retargeting "
        f"- an empty one is enough - so the checks run against the base that will receive the merge.",
    ]


def api(path, method="GET", payload=None):
    """Call the GitHub API and return parsed JSON, or raise."""
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if not token:
        raise RuntimeError("no GITHUB_TOKEN in the environment, so the API cannot be read")
    url = f"https://api.github.com{path}"
    body = None if payload is None else json.dumps(payload).encode()
    request = urllib.request.Request(
        url,
        data=body,
        method=method,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
        },
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def api_maybe(path):
    """Like api(), but a 404 is an answer (None) instead of an exception."""
    try:
        return api(path)
    except urllib.error.HTTPError as err:
        if err.code == 404:
            return None
        raise


VERDICT_KEY = "unjudged:"


def base_guard_status(repo, base):
    """Will the guard run by itself for a pull request based on this branch?

    Returns (runs, why). `runs` is True only when the copy of the guard that
    GitHub will actually read is on `base` and can start there.

    Which branch that is, and why it is not the default branch: a
    `pull_request_target` workflow is taken from the pull request's BASE branch -
    the branch the pull request targets - not from the default branch. That is the
    whole reason a pull request on an older branch gets no run: GitHub looks on
    that older branch and finds nothing. Asking the default branch would answer a
    different question ("does master carry the guard", always yes once this lands)
    and would then suppress the verdict exactly where it is needed.

    And the file being there is not the same as the guard having reported. The
    copy on the base carries its own triggers and its own job names, so an older
    copy can exist and start on nothing, or carry a job under another name. So
    the copy is read and both are checked, because a file that cannot start is
    the same silence this verdict exists to break.
    """
    raw = api_maybe(f"/repos/{repo}/contents/{GUARD_WORKFLOW}?ref={quote(base, safe='')}")
    if raw is None:
        return False, f"`{GUARD_WORKFLOW}` is not on `{base}`"
    try:
        text = base64.b64decode(raw.get("content") or "").decode("utf-8", "replace")
    except Exception as err:  # noqa: BLE001 - an unreadable copy is not a verdict either way
        raise RuntimeError(f"could not read {GUARD_WORKFLOW} on {base}: {type(err).__name__}: {err}")
    if not re.search(r"^  pull_request_target:\s*$", text, re.M):
        return False, f"the copy on `{base}` does not start on `pull_request_target`"
    if not re.search(r"^    name: " + re.escape(GUARD_CHECK) + r"\s*$", text, re.M):
        return False, f"the copy on `{base}` has no job named `{GUARD_CHECK}`"
    return True, f"`{base}` carries the guard, which starts on its own"


def verdict_key(base, sha):
    """A verdict belongs to a (base, head) pair, not to a commit.

    A commit can be pushed to two pull requests with two different bases, and a
    pull request can be retargeted without a new commit. Keyed by the head alone,
    the first case suppresses the second pull request's verdict and the second
    leaves a failure standing that was issued about a base the pull request no
    longer has.
    """
    return f"{VERDICT_KEY}{base}@{sha}"


def our_verdicts(repo, sha):
    """The check runs on this commit that this sweep published, not the guard's own."""
    data = api_maybe(f"/repos/{repo}/commits/{sha}/check-runs?check_name={quote(GUARD_CHECK)}&per_page=100")
    runs = (data or {}).get("check_runs") or []
    return [run for run in runs if str(run.get("external_id") or "").startswith(VERDICT_KEY)]


def retract(repo, run, reason):
    """Take back a verdict this sweep published, and say why it no longer holds."""
    api(f"/repos/{repo}/check-runs/{run['id']}", "PATCH", {
        "conclusion": "neutral",
        "output": {"title": "Verdict withdrawn", "summary": reason},
    })
    print(f"withdrew the verdict on {run.get('external_id')}: {reason}")


def mark_unjudged(repo, rows):
    """Put the guard's failing verdict on pull requests GitHub will never run it for.

    The alternative was to accept the silence: a pull request on a branch that
    predates the guard gets no run, so nobody is told anything, and a missing check
    is indistinguishable from a passed one at the merge button. So the verdict is
    posted from here instead, by the run that *is* on master, against the pull
    request's head: same name, same meaning, an explicit failure saying the pull
    request could not be judged.

    Nothing from the pull request is read or executed to decide this. The only
    question is whether its base branch carries a guard that starts, and that is
    asked of the base branch.

    Returns (published, failed). `failed` counts the rows where this sweep could
    not do what it said it would - a lookup that errored, a write GitHub rejected.
    The caller turns that into a red run: a sweep that stays green while its
    promised warning is absent is reporting success for work it did not do.
    """
    published = failed = 0
    for row in rows:
        number, base, sha = row["number"], row["base"], row["sha"]
        # Revalidate immediately before publishing. The sweep's snapshot can be
        # minutes old, and a retarget in that window would get a verdict naming a
        # base the pull request no longer has.
        try:
            live = api(f"/repos/{repo}/pulls/{number}")
        except Exception as err:  # noqa: BLE001 - cannot confirm the row, so say so
            print(f"FAIL: could not re-read #{number} before publishing a verdict: "
                  f"{type(err).__name__}: {err}")
            failed += 1
            continue
        if (live.get("state") != "open" or live["base"]["ref"] != base
                or live["head"]["sha"] != sha):
            print(f"#{number} changed since the sweep read it (base {live['base']['ref']}, "
                  f"head {live['head']['sha'][:9]}); not publishing a verdict for a state it "
                  f"no longer has")
            continue

        try:
            runs, why = base_guard_status(repo, base)
            existing = our_verdicts(repo, sha)
        except Exception as err:  # noqa: BLE001 - a lookup that failed is not an answer
            print(f"FAIL: could not tell whether the guard runs for #{number} on {base}: "
                  f"{type(err).__name__}: {err}")
            failed += 1
            continue

        key = verdict_key(base, sha)
        if runs:
            for run in existing:
                retract(repo, run, f"The guard now runs here ({why}), so this verdict was "
                                   f"issued for a state the pull request no longer has.")
            continue
        for run in existing:
            if run.get("external_id") != key:
                was = str(run.get("external_id") or "").replace(VERDICT_KEY, "").split("@")[0]
                retract(repo, run, f"That verdict was issued for base `{was}`; this pull "
                                   f"request's base is `{base}`.")
        if any(run.get("external_id") == key and run.get("conclusion") == "failure"
               for run in existing):
            print(f"#{number} already carries a verdict for base {base}; not posting another")
            continue

        summary = (
            f"This pull request targets `{base}`, and the guard cannot start there: {why}. "
            f"GitHub reads a `pull_request_target` workflow from the pull request's base "
            f"branch, so where that branch has no copy that starts, there is no run, no pass "
            f"and no failure. That is not a pass, and it is not a skip - it is a pull request "
            f"nobody has checked.\n\n"
            f"Two ways to fix it, both of them on the branch rather than in this check:\n"
            f"1. Retarget the pull request to `master`.\n"
            f"2. Merge `master` into `{base}` so the branch carries the guard, then the "
            f"guard runs for real on the next push.\n\n"
            f"This verdict is posted by the nightly sweep, which runs from `master`."
        )
        try:
            api(f"/repos/{repo}/check-runs", "POST", {
                "name": GUARD_CHECK,
                "head_sha": sha,
                "external_id": key,
                "status": "completed",
                "conclusion": "failure",
                "output": {"title": "This pull request cannot be judged", "summary": summary},
            })
        except Exception as err:  # noqa: BLE001 - a write that did not happen is not a verdict
            print(f"FAIL: could not publish the unjudged verdict on #{number}: "
                  f"{type(err).__name__}: {err}")
            failed += 1
            continue
        print(f"published a failing {GUARD_CHECK} verdict on #{number} (base {base} cannot start "
              f"the guard: {why})")
        published += 1
    return published, failed


def prs_for_head(repo, branch):
    """Every pull request, in any state, whose head is branch in this repo.

    The branch goes through urlencode, not into an f-string. Git allows '#' and
    '&' in a branch name; '#' would end the URL at the fragment and the request
    would quietly look up a shorter branch, and a wrong answer here is what
    decides whether a base is called dead.
    """
    owner = repo.split("/")[0]
    query = urllib.parse.urlencode({"head": f"{owner}:{branch}", "state": "all", "per_page": 100})
    return api(f"/repos/{repo}/pulls?{query}")


def event_pr():
    """Return (repo, base, number) for the pull request that triggered this run."""
    repo = os.environ.get("GITHUB_REPOSITORY", "")
    path = os.environ.get("GITHUB_EVENT_PATH", "")
    if not repo or not path or not os.path.isfile(path):
        raise RuntimeError("GITHUB_REPOSITORY or GITHUB_EVENT_PATH is missing, so this is not a pull_request run")
    with open(path) as handle:
        event = json.load(handle)
    pr = event.get("pull_request")
    if not pr:
        raise RuntimeError("the event payload has no pull_request, so there is no base to check")
    return repo, pr["base"]["ref"], pr.get("number")


def check_one(repo, base, number):
    if base == MASTER:
        print(f"OK: #{number} targets {MASTER}, the only base that lands on master.")
        return 0
    state, detail = classify(prs_for_head(repo, base))
    print(f"FAIL: #{number} does not target {MASTER}.")
    for line in problems(base, state, detail, number):
        print(f"  {line}")
    return 1


DEAD = ("dead-merged", "dead-closed")


def sweep_rows(repo, dead_only=False):
    """Return every open PR whose base is not master, with its base's state."""
    rows, page = [], 1
    while True:
        open_prs = api(f"/repos/{repo}/pulls?state=open&per_page=100&page={page}")
        if not open_prs:
            break
        for pr in open_prs:
            base = pr["base"]["ref"]
            if base == MASTER:
                continue
            state, detail = classify(prs_for_head(repo, base))
            if dead_only and state not in DEAD:
                continue
            rows.append(
                {
                    "number": pr["number"],
                    "title": pr["title"],
                    "base": base,
                    "state": state,
                    "detail": detail,
                    "url": pr["html_url"],
                    "sha": pr["head"]["sha"],
                }
            )
        if len(open_prs) < 100:
            break
        page += 1
    return rows


TRACKER_TITLE = "Open pull requests that are not based on master"
GUARD_WORKFLOW = ".github/workflows/pr-base-guard.yml"
GUARD_CHECK = "PR base branch"
# The marker is what says an issue was made to be rewritten by this sweep; the
# title alone is a string anyone can type.
TRACKER_MARKER = "<!-- dead-base-sweep:tracker -->"
# GITHUB_TOKEN cannot read /user - installation tokens get 403 there - so the
# identity is the one Actions creates issues under. If that ever changes, the
# sweep opens a fresh issue instead of writing into one it cannot prove it owns.
TOKEN_LOGIN = "github-actions[bot]"


def cell(text, limit=120):
    """One table cell, from a string this repository does not control.

    A pull request title is written by whoever opened the pull request, and it
    lands in a table in a bot-authored issue. A pipe ends the cell, a newline ends
    the row, and markdown in it renders: `[click](url)` becomes a link with our
    name on it. So the title is flattened to one line and wrapped in a code span,
    where markdown is literal. Backticks come out because a code span cannot hold
    one, and the result is cut to `limit` characters so a pasted novel cannot make
    the table unreadable.
    """
    flat = " ".join(str(text).split())
    flat = flat.replace("`", "'").replace("|", "\\|")
    if len(flat) > limit:
        flat = flat[: limit - 1].rstrip() + "\u2026"
    return f"`{flat}`"


def render_markdown(rows):
    """The body of the tracking issue: what is wrong, and what to do about it."""
    # Three outcomes, not two. "Unknown" is not a kind of dead: the branch has
    # never had a pull request of its own, so this sweep cannot say whether it is
    # alive or dead, and printing it under a heading that says "already merged or
    # closed" would state a fact nobody established.
    dead = [r for r in rows if r["state"] in DEAD]
    alive = [r for r in rows if r["state"] == "alive"]
    unknown = [r for r in rows if r["state"] not in DEAD and r["state"] != "alive"]
    lines = [
        TRACKER_MARKER,
        "Every open pull request here targets a branch that is not `master`. Two different problems "
        "end up in this one list, because they have the same cause: the base branch.",
        "",
    ]
    if dead:
        lines += [
            f"**{len(dead)} on a dead base.** The base has already been merged or closed. Merging one "
            "of these writes its change into a branch master no longer follows, reports success, and "
            "leaves master unchanged - and every check on it is green, because the checks ran against "
            "the same dead branch. No further `pull_request` event will ever fire for it, so the "
            "per-PR check cannot see it. This issue is the only thing that can.",
            "",
            "| PR | base branch | what happened to it |",
            "| --- | --- | --- |",
        ]
        for row in dead:
            lines.append(f"| [#{row['number']}]({row['url']}) {cell(row['title'])} | "
                         f"{cell(row['base'])} | {cell(row['detail'])} |")
        lines.append("")
    if alive:
        lines += [
            f"**{len(alive)} on a branch that is still open.** A stack on another branch is a "
            "merge-order decision, not a dead base - but it is also a pull request the per-PR check "
            "**cannot judge**. GitHub reads a `pull_request_target` workflow from the pull request's "
            "*base* branch, so where that branch predates `.github/workflows/pr-base-guard.yml` there "
            "is no run at all: no pass, no failure, nothing. A branch cut from master after the guard "
            "landed does carry it, and then the guard does run.",
            "",
            "| PR | base branch | the base's state |",
            "| --- | --- | --- |",
        ]
        for row in alive:
            lines.append(f"| [#{row['number']}]({row['url']}) {cell(row['title'])} | "
                         f"{cell(row['base'])} | {cell(row['detail'])} |")
        lines.append("")
    if unknown:
        lines += [
            f"**{len(unknown)} on a branch this sweep cannot classify.** No pull request has ever "
            "had these branches as its head, so whether they are alive or dead is not established "
            "here. They are still not `master`, which is the only base that lands on `master`, and "
            "the guard cannot judge them either for the same reason as the stack above.",
            "",
            "| PR | base branch | what is known |",
            "| --- | --- | --- |",
        ]
        for row in unknown:
            lines.append(f"| [#{row['number']}]({row['url']}) {cell(row['title'])} | "
                         f"{cell(row['base'])} | {cell(row['detail'])} |")
        lines.append("")
    lines += [
        "**Fix:** retarget each one to `master`, then push a new commit (an empty one is enough) so "
        "its checks run against the base that will receive the merge. A retarget on its own moves "
        "the pointer and leaves the old greens standing. A stack that is deliberate belongs on the "
        "base it names - say so on the pull request, because nothing else records it.",
        "",
        "This issue is rewritten by the nightly sweep and closes itself when the list is empty.",
    ]
    return "\n".join(lines)


def choose_tracker(issues, me):
    """Split marker-carrying issues into (the one to write, duplicates to close, not ours).

    A title is not an identity: anyone who can open an issue can copy the title,
    and this run writes a body, a comment and a close. The marker says an issue
    was made for this purpose; the author says it is this workflow's to rewrite.
    Both, or the issue is left alone.
    """
    mine = [i for i in issues if ((i.get("user") or {}).get("login")) == me]
    foreign = [i for i in issues if ((i.get("user") or {}).get("login")) != me]
    mine.sort(key=lambda i: i["number"])
    return (mine[0] if mine else None), mine[1:], foreign


def tracker_issues(repo):
    """Every issue, open or closed, that carries this sweep's marker."""
    found = []
    page = 1
    while True:
        batch = api(f"/repos/{repo}/issues?state=all&per_page=100&page={page}")
        if not batch:
            break
        found += [i for i in batch
                  if "pull_request" not in i and TRACKER_MARKER in (i.get("body") or "")]
        if len(batch) < 100:
            break
        page += 1
    return found


def open_duplicates(duplicates):
    """The duplicates that still need closing.

    A closed duplicate is finished business. Re-sending the comment and the close
    every night is a replay, not a repair: it pings everyone who subscribed to the
    duplicate and it makes the run look busy while changing nothing. The issue's
    own state is the record that the work was done, so the state decides.
    """
    return [i for i in duplicates if i.get("state") == "open"]


def upsert_issue(repo, rows):
    """Keep exactly one tracking issue, in step with the list, across open and closed.

    The order of writes is the safety property. The report goes up first, then the
    duplicates are retired - never the other way round. If this run dies between
    the two, the next one finds one open tracker holding the current list plus a
    duplicate to close, and finishes the job. Reversed, a run that died after
    closing the only open duplicate and before reopening the keeper would leave no
    open report at all while the work it describes was still there.
    """
    keep, duplicates, foreign = choose_tracker(tracker_issues(repo), TOKEN_LOGIN)
    for issue in foreign:
        print(f"leaving #{issue['number']} alone: it carries the marker but was opened by "
              f"{(issue.get('user') or {}).get('login')!r}, not {TOKEN_LOGIN!r}. A copied marker "
              f"is not authority to rewrite someone else's issue")

    if not rows:
        if keep and keep["state"] == "open":
            api(f"/repos/{repo}/issues/{keep['number']}/comments", "POST",
                {"body": "The list is empty again. Closing; the sweep reopens this if a pull request "
                         "outside master comes back."})
            api(f"/repos/{repo}/issues/{keep['number']}", "PATCH", {"state": "closed"})
            print(f"no pull requests outside {MASTER}; closed issue #{keep['number']}")
        else:
            print(f"OK: every open pull request targets {MASTER}, and there is no issue to close.")
        retire(repo, keep, open_duplicates(duplicates))
        return 0

    body = render_markdown(rows)
    if keep:
        # Closed is a state, not a new issue: reopening keeps the subscribers and
        # the history, which is what the previous open-only lookup threw away.
        patch = {"body": body, "state": "open"}
        api(f"/repos/{repo}/issues/{keep['number']}", "PATCH", patch)
        verb = "reopened" if keep["state"] == "closed" else "updated"
        print(f"{verb} issue #{keep['number']} with {len(rows)} pull request(s)")
        tracker = keep["number"]
    else:
        created = api(f"/repos/{repo}/issues", "POST",
                      {"title": TRACKER_TITLE, "body": body})
        tracker = created["number"]
        print(f"opened issue #{tracker} with {len(rows)} pull request(s)")
    for row in rows:
        print(f"  #{row['number']} targets {row['base']} ({row['state']}: {row['detail']})")
    retire(repo, {"number": tracker}, open_duplicates(duplicates))
    # A scheduled sweep's red has to mean the sweep failed, not that it found
    # something: a job that is red every night for doing its job is a job people
    # learn to ignore, and then it is not a check any more. The issue is the report.
    return 0


def retire(repo, keep, duplicates):
    """Close duplicate trackers that are still open, once the keeper holds the list.

    Close first, comment second. The close is what makes the next run skip this
    issue, so it is the step that must not be replayed; a run interrupted between
    the two leaves a closed duplicate with no note, which is a missing sentence,
    while the other order leaves a note repeated every night forever.
    """
    for issue in duplicates:
        api(f"/repos/{repo}/issues/{issue['number']}", "PATCH", {"state": "closed"})
        api(f"/repos/{repo}/issues/{issue['number']}/comments", "POST",
            {"body": f"Duplicate tracker; #{keep['number']} is the one the sweep keeps current."})
        print(f"closed duplicate tracker #{issue['number']} in favour of #{keep['number']}")


def sweep(repo, dead_only=False):
    rows = sweep_rows(repo, dead_only=dead_only)
    if not rows:
        print(f"OK: no open pull request targets a dead base." if dead_only else f"OK: every open pull request targets {MASTER}.")
        return 0
    for row in rows:
        print(f"#{row['number']} {row['title']!r} targets {row['base']} ({row['state']}: {row['detail']})")
        for line in problems(row["base"], row["state"], row["detail"], row["number"]):
            print(f"  {line}")
    print(f"\nFAIL: {len(rows)} open pull request(s) with a base that is not {MASTER}.")
    return 1


def self_test():
    """Prove each shape classifies and fails, without a network call."""
    failures = 0
    merged = [{"number": 737, "state": "closed", "merged_at": "2026-12-06T01:04:00Z"}]
    closed = [{"number": 700, "state": "closed", "merged_at": None}]
    alive = [{"number": 760, "state": "open", "merged_at": None}]

    cases = [
        # name, base_prs, expected state
        ("the base branch was merged", merged, "dead-merged"),
        ("the base branch was closed unmerged", closed, "dead-closed"),
        ("the base branch is still open", alive, "alive"),
        ("no pull request ever had this base", [], "unknown"),
        # a branch that has both an old merged PR and a new open one is dead: the
        # merge is what master followed, and a later PR on the same name does not
        # revive the history that landed.
        ("merged once, reopened as a new PR", merged + alive, "dead-merged"),
    ]
    for name, base_prs, want in cases:
        state, _ = classify(base_prs)
        if state != want:
            failures += 1
            print(f"  SELF-TEST FAIL {name}: {state}, want {want}")
        else:
            print(f"  self-test ok: {name}")

    # The gate itself: master passes, and every other base fails with a message
    # that names the base it found and the one it wants.
    if problems(MASTER, "alive", "irrelevant") != []:
        failures += 1
        print("  SELF-TEST FAIL: master was flagged, so every PR would be red")
    else:
        print("  self-test ok: master passes")

    for name, state in [("merged", "dead-merged"), ("closed", "dead-closed"), ("alive", "alive"), ("unknown", "unknown")]:
        lines = problems("w875-admin-default-permissions-by-level", state, "detail", 753)
        text = "\n".join(lines)
        wanted = ["w875-admin-default-permissions-by-level", "Base found:", f"Correct base: {MASTER}", "gh pr edit 753"]
        missing = [w for w in wanted if w not in text]
        if missing:
            failures += 1
            print(f"  SELF-TEST FAIL {name} message is missing {missing}")
        else:
            print(f"  self-test ok: the {name} message names the base found, the base wanted and the fix")

    # The retarget line matters as much as the finding: a retargeted PR keeps the
    # greens it earned against the dead base, so the message has to ask for a new
    # head rather than a new base alone.
    retarget = "\n".join(problems("w875-x", "dead-merged", "merged as #737", 753))
    if "does not re-run" not in retarget or "empty one is enough" not in retarget:
        failures += 1
        print("  SELF-TEST FAIL: the message does not say a retarget needs a new head")
    else:
        print("  self-test ok: the message asks for a new head, not only a new base")

    rows = [
        {"number": 741, "title": "884: drop the flat list", "base": "w876-admin", "state": "dead-merged",
         "detail": "it was merged as #739 at 03:49", "url": "https://github.com/o/r/pull/741"},
        {"number": 636, "title": "778: a cash order can be refunded", "base": "w772-coupon", "state": "dead-closed",
         "detail": "it was closed unmerged as #634", "url": "https://github.com/o/r/pull/636"},
    ]
    body = render_markdown(rows)
    wanted = ["#741", "w876-admin", "#739", "#636", "w772-coupon", "#634", "closes itself"]
    missing = [w for w in wanted if w not in body]
    if missing:
        failures += 1
        print(f"  SELF-TEST FAIL: the issue body is missing {missing}")
    else:
        print("  self-test ok: the issue body names each PR, its base and what happened to it")
    if body.count("| [#") != len(rows):
        failures += 1
        print(f"  SELF-TEST FAIL: {body.count('| [#')} table rows for {len(rows)} pull requests")
    else:
        print("  self-test ok: one table row per pull request")

    # Ownership: a copied title and a copied marker are not authority to rewrite
    # an issue, and a second tracker is closed in favour of the first.
    mine = {"number": 12, "state": "closed", "user": {"login": TOKEN_LOGIN}, "body": TRACKER_MARKER}
    dup = {"number": 15, "state": "open", "user": {"login": TOKEN_LOGIN}, "body": TRACKER_MARKER}
    stranger = {"number": 9, "state": "open", "user": {"login": "someone"}, "body": TRACKER_MARKER}
    keep, extras, foreign = choose_tracker([dup, stranger, mine], TOKEN_LOGIN)
    tracker_cases = 0
    for name, ok in [
        ("the issue this run owns is the one written, oldest first", keep is mine),
        ("a second tracker of ours is closed", [i["number"] for i in extras] == [15]),
        ("an issue someone else opened with our marker is left alone", [i["number"] for i in foreign] == [9]),
    ]:
        tracker_cases += 1
        if ok:
            print(f"  self-test ok: {name}")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL {name}: keep={keep}, extras={extras}, foreign={foreign}")
    tracker_cases += 1
    if TRACKER_MARKER not in render_markdown(rows):
        failures += 1
        print("  SELF-TEST FAIL: the issue body does not carry the marker, so the next run cannot find it")
    else:
        print("  self-test ok: the issue body carries the marker that makes it findable after it closes")

    # A pull request title is attacker-controlled text landing in a bot's issue.
    # The test is a title built to break out: a pipe ends the cell, a newline ends
    # the row, and a link renders with our name on it.
    hostile = "x | [reset your password](https://evil.example) `rm -rf /`\n\n## heading"
    flat = cell(hostile)
    title_cases = 0
    for name, ok in [
        ("a title cannot end the table cell", "|" not in flat.replace("\\|", "")),
        ("a title cannot start a new line", "\n" not in flat and "\r" not in flat),
        ("a title cannot open a markdown link or a code span", "[reset" in flat and "`" == flat[0] == flat[-1]),
        ("a title is cut to a readable length", len(cell("a" * 500)) <= 122),
    ]:
        title_cases += 1
        if ok:
            print(f"  self-test ok: {name}")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL {name}: {flat!r}")
    body = render_markdown([{"number": 5, "title": hostile, "base": "w1|x", "state": "dead-merged",
                             "detail": "d", "url": "https://github.com/o/r/pull/5"}])
    table_rows = [ln for ln in body.splitlines() if ln.startswith("| [#5]")]
    title_cases += 1
    if len(table_rows) == 1:
        print("  self-test ok: a hostile title still renders as exactly one row")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL: a hostile title rendered {len(table_rows)} rows")

    # Ordering and replay. The api is replaced with a recorder, so the assertion is
    # about the calls this code makes, in the order it makes them.
    calls = []

    def record(path, method="GET", payload=None):
        calls.append((method, path, payload))
        if method == "POST" and path.endswith("/issues"):
            return {"number": 99}
        return {}

    closed_keeper = {"number": 12, "state": "closed", "user": {"login": TOKEN_LOGIN}, "body": TRACKER_MARKER}
    open_dup = {"number": 15, "state": "open", "user": {"login": TOKEN_LOGIN}, "body": TRACKER_MARKER}
    done_dup = {"number": 16, "state": "closed", "user": {"login": TOKEN_LOGIN}, "body": TRACKER_MARKER}
    saved_api, saved_trackers = api, tracker_issues
    order_cases = 0
    try:
        globals()["api"] = record
        globals()["tracker_issues"] = lambda repo: [closed_keeper, open_dup, done_dup]
        calls.clear()
        upsert_issue("o/r", rows)
        keeper_at = next(i for i, c in enumerate(calls)
                         if c[1].endswith("/issues/12") and c[0] == "PATCH")
        dup_at = next(i for i, c in enumerate(calls) if "/issues/15" in c[1])
        for name, ok in [
            ("the report is written before any duplicate is retired", keeper_at < dup_at),
            ("the reopened keeper is the current list", calls[keeper_at][2].get("state") == "open"),
            ("an already-closed duplicate gets no comment and no close",
             not [c for c in calls if "/issues/16" in c[1]]),
            ("the open duplicate is closed exactly once",
             len([c for c in calls if c[1].endswith("/issues/15") and c[0] == "PATCH"]) == 1),
            ("the close comes before the note, so a replay cannot repeat the note",
             calls.index(next(c for c in calls if c[1].endswith("/issues/15") and c[0] == "PATCH"))
             < calls.index(next(c for c in calls if c[1].endswith("/issues/15/comments")))),
        ]:
            order_cases += 1
            if ok:
                print(f"  self-test ok: {name}")
            else:
                failures += 1
                print(f"  SELF-TEST FAIL {name}: {calls}")
        # Second run: the duplicate is closed now, so the sweep must be quiet about it.
        calls.clear()
        globals()["tracker_issues"] = lambda repo: [dict(closed_keeper, state="open"),
                                                   dict(open_dup, state="closed"), done_dup]
        upsert_issue("o/r", rows)
        order_cases += 1
        if [c for c in calls if "/issues/15" in c[1] or "/issues/16" in c[1]]:
            failures += 1
            print(f"  SELF-TEST FAIL: a second sweep replayed the duplicate cleanup: {calls}")
        else:
            print("  self-test ok: running the sweep twice says the same thing as running it once")
    finally:
        globals()["api"] = saved_api
        globals()["tracker_issues"] = saved_trackers

    # ---- the unjudged verdict, its key, its retraction and its failures ----
    guard_file = ("on:\n"
                  "  pull_request_target:\n"
                  "    types: [opened]\n"
                  "jobs:\n"
                  "  base:\n"
                  "    name: PR base branch\n")
    encoded = base64.b64encode(guard_file.encode()).decode()
    verdict_cases = 0

    class Fake:
        """A recorder standing in for the API, so the assertions are about calls made."""

        def __init__(self, pr=None, contents=None, runs=None, post_error=None):
            self.calls = []
            self.pr = pr if pr is not None else {
                "state": "open", "base": {"ref": "w1-old"}, "head": {"sha": "a" * 40}}
            self.contents = contents
            self.runs = runs or []
            self.post_error = post_error

        def __call__(self, path, method="GET", payload=None):
            self.calls.append((method, path, payload))
            if "/pulls/" in path:
                return self.pr
            if "/contents/" in path:
                if self.contents is None:
                    raise urllib.error.HTTPError(path, 404, "Not Found", {}, None)
                return self.contents
            if "/check-runs" in path and method == "GET":
                return {"check_runs": self.runs}
            if path.endswith("/check-runs") and method == "POST":
                if self.post_error:
                    raise RuntimeError(self.post_error)
                return {"id": 1}
            return {}

        def posts(self):
            return [c for c in self.calls if c[0] == "POST" and c[1].endswith("/check-runs")]

        def patches(self):
            return [c for c in self.calls if c[0] == "PATCH"]

    target = [{"number": 71, "base": "w1-old", "sha": "a" * 40, "state": "alive",
               "title": "t", "detail": "d", "url": "u"}]
    saved_api = api
    try:
        # A base that carries the guard: nothing to say.
        fake = Fake(contents={"content": encoded})
        globals()["api"] = fake
        published, failed = mark_unjudged("o/r", target)
        verdict_cases += 1
        if fake.posts() or published or failed:
            failures += 1
            print(f"  SELF-TEST FAIL: posted where the guard starts by itself: {fake.calls}")
        else:
            print("  self-test ok: nothing is published where the base carries a guard that starts")

        # The file existing is not the guard reporting: an older copy can carry
        # neither the trigger nor the job name.
        for name, text in [
            ("the copy on the base does not start on pull_request_target",
             "on:\n  push:\njobs:\n  base:\n    name: PR base branch\n"),
            ("the copy on the base has no job by the guard's name",
             "on:\n  pull_request_target:\njobs:\n  base:\n    name: Something else\n"),
        ]:
            fake = Fake(contents={"content": base64.b64encode(text.encode()).decode()})
            globals()["api"] = fake
            published, failed = mark_unjudged("o/r", target)
            verdict_cases += 1
            if len(fake.posts()) == 1 and published == 1:
                print(f"  self-test ok: {name}, so a verdict is published")
            else:
                failures += 1
                print(f"  SELF-TEST FAIL {name}: {fake.calls}")

        # The published verdict, and what it says.
        fake = Fake()
        globals()["api"] = fake
        published, failed = mark_unjudged("o/r", target)
        posts = fake.posts()
        verdict_cases += 1
        ok = (len(posts) == 1 and published == 1 and failed == 0
              and posts[0][2]["name"] == GUARD_CHECK
              and posts[0][2]["head_sha"] == "a" * 40
              and posts[0][2]["conclusion"] == "failure"
              and posts[0][2]["external_id"] == verdict_key("w1-old", "a" * 40))
        if ok:
            print("  self-test ok: a base without a guard gets a failing run keyed by base and head")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: the published verdict was {posts}")

        verdict_cases += 1
        summary = posts[0][2]["output"]["summary"] if posts else ""
        if "cannot start" in summary and "not a pass" in summary and "w1-old" in summary:
            print("  self-test ok: the verdict names the base and says the pull request was not checked")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: the verdict does not say the PR is unchecked: {summary!r}")

        # Same key already failing: no second verdict.
        fake = Fake(runs=[{"id": 9, "external_id": verdict_key("w1-old", "a" * 40),
                           "conclusion": "failure"}])
        globals()["api"] = fake
        published, failed = mark_unjudged("o/r", target)
        verdict_cases += 1
        if fake.posts() or published:
            failures += 1
            print(f"  SELF-TEST FAIL: republished the same verdict: {fake.calls}")
        else:
            print("  self-test ok: the same base and head is not published twice")

        # A verdict issued about another base: withdrawn, then the new one published.
        stale = {"id": 9, "external_id": verdict_key("w0-older", "a" * 40), "conclusion": "failure"}
        fake = Fake(runs=[stale])
        globals()["api"] = fake
        published, failed = mark_unjudged("o/r", target)
        withdrawn = fake.patches()
        verdict_cases += 1
        ok = (len(withdrawn) == 1 and withdrawn[0][1].endswith("/check-runs/9")
              and withdrawn[0][2]["conclusion"] == "neutral" and len(fake.posts()) == 1)
        if ok:
            print("  self-test ok: a verdict for an obsolete base is withdrawn before the new one")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: retarget handling was {fake.calls}")

        # Retargeted to a branch that carries the guard: the old verdict goes.
        fake = Fake(pr={"state": "open", "base": {"ref": "w1-old"}, "head": {"sha": "a" * 40}},
                    contents={"content": encoded},
                    runs=[{"id": 9, "external_id": verdict_key("w0-older", "a" * 40),
                           "conclusion": "failure"}])
        globals()["api"] = fake
        mark_unjudged("o/r", target)
        verdict_cases += 1
        if len(fake.patches()) == 1 and not fake.posts():
            print("  self-test ok: a verdict is withdrawn once the base carries the guard")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: withdrawal on a guard-carrying base was {fake.calls}")

        # The row moved under the sweep: no verdict for a state it no longer has.
        fake = Fake(pr={"state": "open", "base": {"ref": "w2-other"}, "head": {"sha": "b" * 40}})
        globals()["api"] = fake
        published, failed = mark_unjudged("o/r", target)
        verdict_cases += 1
        if fake.posts() or published or failed:
            failures += 1
            print(f"  SELF-TEST FAIL: published a verdict for a base the PR no longer has: {fake.calls}")
        else:
            print("  self-test ok: a pull request that moved is revalidated, not published against")

        # A rejected write is a failure of the control, and it is counted.
        fake = Fake(post_error="422 Validation Failed")
        globals()["api"] = fake
        published, failed = mark_unjudged("o/r", target)
        verdict_cases += 1
        if failed == 1 and published == 0:
            print("  self-test ok: a rejected verdict write is counted as a failure of the sweep")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: a rejected write returned published={published} failed={failed}")

        # A lookup that errored is not an answer either.
        class Broken(Fake):
            def __call__(self, path, method="GET", payload=None):
                self.calls.append((method, path, payload))
                if "/contents/" in path:
                    raise RuntimeError("502 Bad Gateway")
                return super().__call__(path, method, payload)

        fake = Broken()
        globals()["api"] = fake
        published, failed = mark_unjudged("o/r", target)
        verdict_cases += 1
        if failed == 1 and not fake.posts():
            print("  self-test ok: a guard lookup that failed makes the sweep fail instead of continuing")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: a failed lookup returned published={published} failed={failed}")
    finally:
        globals()["api"] = saved_api

    # Unknown is its own section, never counted as dead.
    body = render_markdown([
        {"number": 11, "title": "dead", "base": "w-dead", "state": "dead-merged",
         "detail": "merged as #3", "url": "u"},
        {"number": 12, "title": "unknown", "base": "w-unknown", "state": "unknown",
         "detail": "no pull request has ever had this branch as its head", "url": "u"},
    ])
    verdict_cases += 1
    dead_part, _, unknown_part = body.partition("cannot classify")
    if "#11" in dead_part and "#12" in unknown_part and "#12" not in dead_part:
        print("  self-test ok: a base the sweep cannot classify is not listed as dead")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL: unknown landed in the dead section: {body!r}")

    total = len(cases) + 1 + 4 + 3 + tracker_cases + title_cases + order_cases + verdict_cases
    if failures:
        print(f"SELF-TEST FAILED: {failures} of {total} cases")
        return 1
    print(f"self-test: {total} of {total} cases behaved as intended")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--sweep", action="store_true", help="check every open pull request, not just this one")
    parser.add_argument("--dead-only", action="store_true", help="with --sweep, only the ones on a dead base")
    parser.add_argument("--tracking-issue", action="store_true",
                        help="keep one open issue in step with every open PR whose base is not master")
    parser.add_argument("--mark-unjudged", action="store_true",
                        help="with --tracking-issue, post a failing guard verdict on PRs whose base "
                             "branch does not carry the guard, so they cannot pass by silence")
    parser.add_argument("--pr", type=int,
                        help="check this pull request number, reading its base from the API "
                             "(workflow_dispatch has no pull_request payload)")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        return self_test()
    try:
        if args.sweep or args.tracking_issue:
            repo = os.environ.get("GITHUB_REPOSITORY", "")
            if not repo:
                raise RuntimeError("GITHUB_REPOSITORY is missing, so there is no repository to sweep")
            if args.tracking_issue:
                # Every base that is not master, not only the dead ones: a pull
                # request stacked on a live branch is one the per-PR guard cannot
                # judge either, because GitHub reads that guard from the PR's base
                # and an older branch does not carry it. "No run" and "passed" look
                # the same on the pull request; here they do not.
                rows = sweep_rows(repo, dead_only=False)
                # The two halves are independent, and one failing must not stop the
                # other: a tracker that could not be written is not a reason to skip
                # the verdicts, and a verdict that could not be published is not a
                # reason to skip the tracker. Both are collected and both are
                # reported, and either one turns the run red.
                code = 0
                try:
                    code = upsert_issue(repo, rows)
                except Exception as err:  # noqa: BLE001 - report it, then do the other half
                    print(f"FAIL: the tracking issue could not be written: "
                          f"{type(err).__name__}: {err}")
                    code = 1
                if args.mark_unjudged:
                    published, failed = mark_unjudged(repo, rows)
                    print(f"verdicts: {published} published, {failed} failed")
                    if failed:
                        print(f"FAIL: {failed} verdict(s) this sweep promised were not published, "
                              f"so the control did not run")
                        code = 1
                return code
            return sweep(repo, dead_only=args.dead_only)
        if args.pr is not None:
            # workflow_dispatch has no pull_request payload: the number is given
            # and the base is read from the API, so the guard can be proved on
            # master before anyone makes its status required.
            repo = os.environ.get("GITHUB_REPOSITORY", "")
            if not repo:
                raise RuntimeError("GITHUB_REPOSITORY is missing, so there is no repository to check")
            pr = api(f"/repos/{repo}/pulls/{args.pr}")
            return check_one(repo, pr["base"]["ref"], pr["number"])
        repo, base, number = event_pr()
        return check_one(repo, base, number)
    except Exception as err:  # noqa: BLE001 - a check that cannot run must not pass
        print(f"FAIL: the base branch could not be checked: {type(err).__name__}: {err}", file=sys.stderr)
        return 3


if __name__ == "__main__":
    sys.exit(main())
