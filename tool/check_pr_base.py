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
import json
import os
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


def guard_runs_here(repo, base):
    """Can the per-PR guard start by itself for a pull request based on this branch?

    GitHub reads a `pull_request_target` workflow from the pull request's base
    branch. So the answer is: only if that branch carries the file. A 404 here is
    not an error to work around, it is the answer - and it is the case this whole
    function exists for, because where the answer is no, the pull request shows no
    run at all, which reads exactly like nothing being wrong.
    """
    return api_maybe(f"/repos/{repo}/contents/{GUARD_WORKFLOW}?ref={quote(base, safe='')}") is not None


def mark_unjudged(repo, rows):
    """Put the guard's failing verdict on pull requests GitHub will never run it for.

    The alternative was to accept the silence: a pull request on a branch that
    predates the guard gets no run, so nobody is told anything, and a missing check
    is indistinguishable from a passed one at the merge button. That is the failure
    mode this repository keeps finding - a gate that does not run where it was
    needed. So the guard is posted from here instead, by the run that *is* on
    master, against the pull request's head: same name, same meaning, an explicit
    failure saying the pull request could not be judged.

    Nothing from the pull request is read or executed to decide this. The only
    question is whether its base branch carries the guard file, and that is asked
    of the base branch.
    """
    marked = 0
    for row in rows:
        if guard_runs_here(repo, row["base"]):
            continue
        sha = row["sha"]
        try:
            existing = api_maybe(f"/repos/{repo}/commits/{sha}/check-runs?check_name={quote(GUARD_CHECK)}")
        except Exception as err:  # noqa: BLE001 - say it, do not silently skip
            print(f"could not read existing check runs for #{row['number']}: {type(err).__name__}: {err}")
            existing = None
        runs = (existing or {}).get("check_runs") or []
        if any(run.get("conclusion") == "failure" for run in runs):
            print(f"#{row['number']} already carries a failing {GUARD_CHECK} run; not posting another")
            continue
        summary = (
            f"This pull request targets `{row['base']}`, and that branch does not contain "
            f"`{GUARD_WORKFLOW}`. GitHub reads a `pull_request_target` workflow from the pull "
            f"request's base branch, so the guard cannot start here: there is no run, no pass and "
            f"no failure. That is not a pass, and it is not a skip - it is a pull request nobody "
            f"has checked.\n\n"
            f"Two ways to fix it, both of them on the branch rather than in this check:\n"
            f"1. Retarget the pull request to `master`.\n"
            f"2. Merge `master` into `{row['base']}` so the branch carries the guard, then the "
            f"guard runs for real on the next push.\n\n"
            f"This verdict is posted by the nightly sweep, which runs from `master`."
        )
        try:
            api(f"/repos/{repo}/check-runs", "POST", {
                "name": GUARD_CHECK,
                "head_sha": sha,
                "status": "completed",
                "conclusion": "failure",
                "output": {"title": "This pull request cannot be judged", "summary": summary},
            })
        except Exception as err:  # noqa: BLE001 - a failure to warn must be loud, not fatal
            print(f"FAIL: could not post the unjudged verdict on #{row['number']}: "
                  f"{type(err).__name__}: {err}")
            marked += 1
            continue
        print(f"posted a failing {GUARD_CHECK} verdict on #{row['number']} (base {row['base']} "
              f"lacks the guard)")
        marked += 1
    return marked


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
    dead = [r for r in rows if r["state"] != "alive"]
    alive = [r for r in rows if r["state"] == "alive"]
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

    # The unjudged verdict. Where the base carries the guard, this must post
    # nothing at all; where it does not, the pull request must end up with a
    # failing run under the guard's own name on its own head sha.
    verdict_cases = 0
    calls = []

    def record_verdict(path, method="GET", payload=None):
        calls.append((method, path, payload))
        if "/check-runs" in path and method == "GET":
            return {"check_runs": []}
        return {}

    saved_api, saved_runs_here = api, guard_runs_here
    try:
        globals()["api"] = record_verdict
        target = [{"number": 71, "base": "w1-old", "sha": "a" * 40, "state": "alive",
                   "title": "t", "detail": "d", "url": "u"}]
        globals()["guard_runs_here"] = lambda repo, base: True
        calls.clear()
        mark_unjudged("o/r", target)
        verdict_cases += 1
        if [c for c in calls if c[0] == "POST"]:
            failures += 1
            print(f"  SELF-TEST FAIL: posted a verdict where the guard runs by itself: {calls}")
        else:
            print("  self-test ok: nothing is posted where the base already carries the guard")

        globals()["guard_runs_here"] = lambda repo, base: False
        calls.clear()
        mark_unjudged("o/r", target)
        posts = [c for c in calls if c[0] == "POST" and c[1].endswith("/check-runs")]
        verdict_cases += 1
        ok = (len(posts) == 1 and posts[0][2]["name"] == GUARD_CHECK
              and posts[0][2]["head_sha"] == "a" * 40
              and posts[0][2]["conclusion"] == "failure"
              and posts[0][2]["status"] == "completed")
        if ok:
            print("  self-test ok: a base without the guard gets a failing run named for the guard")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: the unjudged verdict was {posts}")

        verdict_cases += 1
        summary = posts[0][2]["output"]["summary"] if posts else ""
        if "cannot start here" in summary and "not a pass" in summary:
            print("  self-test ok: the verdict says plainly that the pull request was not checked")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: the verdict does not say the PR is unchecked: {summary!r}")

        def already_failed(path, method="GET", payload=None):
            calls.append((method, path, payload))
            if "/check-runs" in path and method == "GET":
                return {"check_runs": [{"conclusion": "failure", "name": GUARD_CHECK}]}
            return {}

        globals()["api"] = already_failed
        calls.clear()
        mark_unjudged("o/r", target)
        verdict_cases += 1
        if [c for c in calls if c[0] == "POST"]:
            failures += 1
            print(f"  SELF-TEST FAIL: a nightly sweep reposted the same verdict: {calls}")
        else:
            print("  self-test ok: a second sweep does not repost a verdict already standing")
    finally:
        globals()["api"] = saved_api
        globals()["guard_runs_here"] = saved_runs_here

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
                code = upsert_issue(repo, rows)
                if args.mark_unjudged:
                    mark_unjudged(repo, rows)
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
