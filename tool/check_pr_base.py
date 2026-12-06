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
                }
            )
        if len(open_prs) < 100:
            break
        page += 1
    return rows


TRACKER_TITLE = "Open pull requests whose base branch is dead"
# The marker is what says an issue was made to be rewritten by this sweep; the
# title alone is a string anyone can type.
TRACKER_MARKER = "<!-- dead-base-sweep:tracker -->"
# GITHUB_TOKEN cannot read /user - installation tokens get 403 there - so the
# identity is the one Actions creates issues under. If that ever changes, the
# sweep opens a fresh issue instead of writing into one it cannot prove it owns.
TOKEN_LOGIN = "github-actions[bot]"


def render_markdown(rows):
    """The body of the tracking issue: what is wrong, and what to do about it."""
    lines = [
        TRACKER_MARKER,
        "Open pull requests whose base branch has already been merged or closed. Merging one of "
        "these writes its change into a branch master no longer follows, reports success, and leaves "
        "master unchanged - and every check on it is green, because the checks ran against the same "
        "dead branch.",
        "",
        "| PR | base branch | what happened to it |",
        "| --- | --- | --- |",
    ]
    for row in rows:
        lines.append(f"| [#{row['number']}]({row['url']}) {row['title']} | `{row['base']}` | {row['detail']} |")
    lines += [
        "",
        "**Fix:** retarget each one to `master`, then push a new commit (an empty one is enough) so "
        "its checks run against the base that will receive the merge. A retarget on its own moves "
        "the pointer and leaves the old greens standing.",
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


def upsert_issue(repo, rows):
    """Keep exactly one tracking issue, in step with the list, across open and closed."""
    keep, duplicates, foreign = choose_tracker(tracker_issues(repo), TOKEN_LOGIN)
    for issue in foreign:
        print(f"leaving #{issue['number']} alone: it carries the marker but was opened by "
              f"{(issue.get('user') or {}).get('login')!r}, not {TOKEN_LOGIN!r}. A copied marker "
              f"is not authority to rewrite someone else's issue")
    for issue in duplicates:
        api(f"/repos/{repo}/issues/{issue['number']}/comments", "POST",
            {"body": f"Duplicate tracker; #{keep['number']} is the one the sweep keeps current."})
        api(f"/repos/{repo}/issues/{issue['number']}", "PATCH", {"state": "closed"})
        print(f"closed duplicate tracker #{issue['number']} in favour of #{keep['number']}")

    if not rows:
        if keep and keep["state"] == "open":
            api(f"/repos/{repo}/issues/{keep['number']}/comments", "POST",
                {"body": "The last dead base is gone. Closing; the sweep reopens this if one comes back."})
            api(f"/repos/{repo}/issues/{keep['number']}", "PATCH", {"state": "closed"})
            print(f"no dead bases left; closed issue #{keep['number']}")
            return 0
        print("OK: no open pull request targets a dead base, and there is no issue to close.")
        return 0

    body = render_markdown(rows)
    if keep:
        # Closed is a state, not a new issue: reopening keeps the subscribers and
        # the history, which is what the previous open-only lookup threw away.
        patch = {"body": body, "state": "open"}
        api(f"/repos/{repo}/issues/{keep['number']}", "PATCH", patch)
        verb = "reopened" if keep["state"] == "closed" else "updated"
        print(f"{verb} issue #{keep['number']} with {len(rows)} pull request(s)")
    else:
        created = api(f"/repos/{repo}/issues", "POST",
                      {"title": TRACKER_TITLE, "body": body})
        print(f"opened issue #{created['number']} with {len(rows)} pull request(s)")
    for row in rows:
        print(f"  #{row['number']} targets {row['base']} ({row['state']}: {row['detail']})")
    # A scheduled sweep's red has to mean the sweep failed, not that it found
    # something: a job that is red every night for doing its job is a job people
    # learn to ignore, and then it is not a check any more. The issue is the report.
    return 0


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

    total = len(cases) + 1 + 4 + 3 + tracker_cases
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
                        help="keep one open issue in step with the open PRs on a dead base")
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
                return upsert_issue(repo, sweep_rows(repo, dead_only=True))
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
