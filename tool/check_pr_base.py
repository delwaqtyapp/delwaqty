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


def _block(lines, index):
    """The lines under lines[index], as (indent, stripped) pairs, until the indent drops."""
    base_indent = len(lines[index]) - len(lines[index].lstrip())
    out = []
    for line in lines[index + 1:]:
        if not line.strip():
            continue
        indent = len(line) - len(line.lstrip())
        if indent <= base_indent:
            break
        out.append((indent, line.strip()))
    return out


def _workflow_jobs(text):
    """(job id, job name) for each job, from the text, with quotes taken off the name."""
    lines = text.splitlines()
    jobs = []
    for i, line in enumerate(lines):
        if not re.match(r"^jobs:\s*$", line):
            continue
        job_indent = 2
        current = None
        for indent, content in _block(lines, i):
            if indent == job_indent and re.match(r"^[A-Za-z0-9_-]+:\s*$", content):
                current = [content.rstrip(":").strip(), None]
                jobs.append(current)
                continue
            m = re.match(r"^name:\s*(.+)$", content)
            if current is not None and m and current[1] is None:
                value = m.group(1).strip()
                if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
                    value = value[1:-1]
                current[1] = value
    return [(job_id, name) for job_id, name in jobs]


def _glob(pattern, branch):
    rx = "^" + re.escape(pattern).replace(r"\*\*", ".*").replace(r"\*", "[^/]*").replace(r"\?", "[^/]") + "$"
    return re.match(rx, branch) is not None


def _branch_matches(patterns, branch):
    """Does a trigger's branches: filter let this branch through? No filter means yes.

    GitHub evaluates the list in order and the last matching pattern decides, so a
    later positive pattern re-includes a branch an earlier `!` excluded. Stopping at
    the first `!` would call a branch excluded that GitHub would run on, and the
    sweep would then publish a verdict for a pull request the guard had judged.
    """
    if not patterns:
        return True
    decided = None
    for pattern in patterns:
        negated = pattern.startswith("!")
        if _glob(pattern[1:] if negated else pattern, branch):
            decided = not negated
    if any(not pattern.startswith("!") for pattern in patterns):
        return decided is True
    # Only negations: everything is included except what they name.
    return decided is not False


def _read_workflow(repo, path, ref):
    """The text of a workflow at a ref, or None when there is no such file there."""
    raw = api_maybe(f"/repos/{repo}/contents/{path}?ref={quote(ref, safe='')}")
    if raw is None:
        return None
    try:
        return base64.b64decode(raw.get("content") or "").decode("utf-8", "replace")
    except Exception as err:  # noqa: BLE001 - an unreadable copy is not a verdict either way
        raise RuntimeError(f"could not read {path} on {ref}: {type(err).__name__}: {err}")


def _trigger_block(text, event):
    """The lines under `on: <event>:` in a workflow, or None if it does not start on it."""
    lines = text.splitlines()
    for i, line in enumerate(lines):
        if re.match(rf"^\s+{event}:\s*$", line):
            return _block(lines, i)
    return None


def _filters_admit(trigger, base):
    """(ok, why) for the branches filters under a trigger block."""
    branches, collecting = [], False
    ignored, collecting_ignore = [], False

    def unquote(value):
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        return value

    for indent, content in trigger:
        inline = re.match(r"^branches(-ignore)?:\s*\[(.*)\]\s*$", content)
        if inline:
            target = ignored if inline.group(1) else branches
            target += [unquote(part) for part in inline.group(2).split(",") if part.strip()]
            continue
        if re.match(r"^branches-ignore:\s*$", content):
            collecting, collecting_ignore = False, True
            continue
        if re.match(r"^branches:\s*$", content):
            collecting, collecting_ignore = True, False
            continue
        if collecting or collecting_ignore:
            m = re.match(r"^-\s*(.+)$", content)
            if m:
                (ignored if collecting_ignore else branches).append(unquote(m.group(1)))
                continue
            collecting = collecting_ignore = False
    if branches and not _branch_matches(branches, base):
        return False, (f"starts only on {branches}, which does not include `{base}`")
    if ignored and any(_glob(pattern, base) for pattern in ignored):
        return False, f"ignores `{base}`, so it never starts for it"
    return True, ""


def _caller_job(text):
    """(job id, job name, pinned ref) for the job that calls the guard, or None.

    The ref is what the reusable workflow is pinned to. It is the reason a pull
    request cannot judge itself: the caller says where the code comes from, and
    the caller is read from the base branch, which the pull request does not
    write to.
    """
    lines = text.splitlines()
    for i, line in enumerate(lines):
        if not re.match(r"^jobs:\s*$", line):
            continue
        job_indent = 2
        current, ref = None, None
        for indent, content in _block(lines, i):
            if indent == job_indent and re.match(r"^[A-Za-z0-9_-]+:\s*$", content):
                if current is not None and ref is not None:
                    return current[0], current[1], ref
                current, ref = [content.rstrip(":").strip(), None], None
                continue
            if current is None:
                continue
            m = re.match(r"^name:\s*(.+)$", content)
            if m and current[1] is None:
                value = m.group(1).strip()
                if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
                    value = value[1:-1]
                current[1] = value
                continue
            m = re.match(r"^uses:\s*(\S+)\s*$", content)
            if m and ref is None:
                target = m.group(1).strip("\"'")
                head, _, pin = target.partition("@")
                if head.endswith(GUARD_WORKFLOW):
                    ref = pin or None
        if current is not None and ref is not None:
            return current[0], current[1], ref
    return None


def base_guard_status(repo, base):
    """Will the guard run by itself for a pull request based on this branch?

    Returns (runs, why). `runs` is True only when the files GitHub will actually
    read can start the guard for a pull request based on `base`, and would
    report it under the name this sweep publishes.

    Which branch that is, and why it is not the default branch: the caller's
    trigger is read from the pull request's BASE branch - the branch the pull
    request targets - not from the default branch. That is the whole reason a
    pull request on an older branch gets no run: GitHub looks on that older
    branch and finds nothing. Asking the default branch would answer a different
    question ("does master carry the caller", always yes once this lands) and
    would then suppress the verdict exactly where it is needed.

    And the file being there is not the same as the guard having reported. So
    four things are read, not one:

    * the caller starts on `pull_request` - the event this repository can
      actually run, since GitHub blocks `pull_request_target` by default in a
      public repository and a blocked run leaves no check at all;
    * its branches filter admits `base`;
    * it calls the guard from a job, pinned to a ref, so the code comes from
      somewhere other than the pull request;
    * that ref carries the guard as a reusable workflow with a job named
      `GUARD_JOB`, and the calling job's name composes with it to the exact
      check name this sweep publishes under.

    The last one is not pedantry. A verdict published under a name the guard
    never uses is a red that no required context reads and that the guard's own
    run can never supersede - the sweep would be manufacturing a permanent
    failure. When the names do not compose, this raises instead of answering:
    the caller treats that as "could not read the guard state", counts it, and
    the run goes red without publishing anything.

    The limit, stated rather than hidden: this reads text, and text is not a
    report. A workflow definition substituted under the same names would satisfy
    every check here without enforcing the policy. That needs write access to
    the base branch, and it is a limit of reading a workflow instead of its
    results.
    """
    text = _read_workflow(repo, CALLER_WORKFLOW, base)
    if text is None:
        return False, f"`{CALLER_WORKFLOW}` is not on `{base}`"
    trigger = _trigger_block(text, "pull_request")
    if trigger is None:
        if _trigger_block(text, "pull_request_target") is not None:
            return False, (f"the copy on `{base}` still starts on `pull_request_target`, which "
                           f"GitHub blocks by default in a public repository, so it starts on "
                           f"nothing")
        return False, f"the copy on `{base}` does not start on `pull_request`"
    admits, why = _filters_admit(trigger, base)
    if not admits:
        return False, f"the copy on `{base}` {why}"
    found = _caller_job(text)
    if found is None:
        return False, (f"the copy on `{base}` has no job that calls `{GUARD_WORKFLOW}`, so the "
                       f"guard's code never runs")
    job_id, job_name, ref = found
    reusable = _read_workflow(repo, GUARD_WORKFLOW, ref)
    if reusable is None:
        return False, (f"the copy on `{base}` pins the guard to `{ref}`, and `{GUARD_WORKFLOW}` "
                       f"is not on `{ref}`")
    if _trigger_block(reusable, "workflow_call") is None:
        return False, f"the copy of `{GUARD_WORKFLOW}` on `{ref}` is not a reusable workflow"
    names = [name or job for job, name in _workflow_jobs(reusable)]
    if GUARD_JOB not in names:
        return False, f"the copy of `{GUARD_WORKFLOW}` on `{ref}` has no job named `{GUARD_JOB}`"
    composed = f"{job_name or job_id} / {GUARD_JOB}"
    if composed != GUARD_CHECK:
        raise RuntimeError(
            f"the copy on `{base}` calls the guard from a job named `{job_name or job_id}`, so "
            f"GitHub reports the check as `{composed}`; this sweep publishes under "
            f"`{GUARD_CHECK}` and a verdict under another name could never be withdrawn or "
            f"superseded, so it published none")
    return True, f"`{base}` carries the caller, which starts on its own and calls the guard at `{ref}`"


def verdict_key(pr, base, sha):
    """A verdict belongs to one pull request, one base and one head - all three.

    A check run belongs to a commit, but a verdict belongs to a pull request. Two
    pull requests can share a head commit and target different bases, and one can
    be retargeted without a new commit. Keyed by the head alone, the first case
    lets one pull request's reconciliation withdraw the other's verdict and the
    second leaves a failure standing that was issued about a base the pull request
    no longer has. So the number is in the key, and reconciliation matches on all
    three and never on the SHA alone.
    """
    return f"{VERDICT_KEY}{pr}#{base}@{sha}"


def parse_verdict_key(external_id):
    """(pr, base, sha) from a key this sweep wrote, or None if it is not ours."""
    text = str(external_id or "")
    if not text.startswith(VERDICT_KEY):
        return None
    body = text[len(VERDICT_KEY):]
    try:
        pr, rest = body.split("#", 1)
        base, sha = rest.rsplit("@", 1)
        return int(pr), base, sha
    except ValueError:
        return None


def _check_runs(repo, sha):
    """Every check run named for the guard on this commit, not only the newest.

    `filter=latest`, which is the API's default, returns one run per check name.
    This sweep publishes every verdict under the same name and tells them apart by
    external_id, so the default hides the older ones: a verdict that should have
    been withdrawn is never seen, and a sibling run can hide the current one.
    """
    runs, page = [], 1
    while True:
        data = api_maybe(f"/repos/{repo}/commits/{sha}/check-runs"
                         f"?check_name={quote(GUARD_CHECK)}&filter=all&per_page=100&page={page}")
        batch = (data or {}).get("check_runs") or []
        runs += batch
        if len(batch) < 100:
            return runs
        page += 1


def our_verdicts(repo, sha):
    """The check runs on this commit that this sweep published, not the guard's own."""
    return [run for run in _check_runs(repo, sha)
            if parse_verdict_key(run.get("external_id")) is not None]


def _run_belongs_to(repo, run, number):
    """Did this check run come from a workflow run on this pull request?

    A check run belongs to a commit, and two pull requests can share a commit while
    targeting different bases. Without this, the guard run that judged the other
    pull request would be read as having judged this one, and this one's fallback
    would be withdrawn while nothing had checked it.
    """
    match = re.search(r"/actions/runs/(\d+)", str(run.get("details_url") or ""))
    if not match:
        return False
    data = api_maybe(f"/repos/{repo}/actions/runs/{match.group(1)}")
    if not data:
        return False
    return any(pr.get("number") == number for pr in (data.get("pull_requests") or []))


def guard_reported(repo, sha, number):
    """Has the guard itself judged this pull request on this head?

    Presence of a workflow file is not a report, and neither is the text of one.
    This asks for a check run the guard produced *for this pull request* - and when
    it cannot establish that, it answers no, because the cost of being wrong that
    way is a warning that stays too long, and the cost of the other is a pull
    request with no warning at all.
    """
    for run in _check_runs(repo, sha):
        if parse_verdict_key(run.get("external_id")) is not None:
            continue
        if run.get("conclusion") not in ("success", "failure"):
            continue
        try:
            if _run_belongs_to(repo, run, number):
                return True
        except Exception as err:  # noqa: BLE001 - unattributable is not judged
            print(f"could not attribute a guard run on {sha[:9]} to #{number}: "
                  f"{type(err).__name__}: {err}")
    return False


def retract(repo, run, reason):
    """Take back a verdict this sweep published, and say why it no longer holds."""
    api(f"/repos/{repo}/check-runs/{run['id']}", "PATCH", {
        "conclusion": "neutral",
        "output": {"title": "Verdict withdrawn", "summary": reason},
    })
    print(f"withdrew {run.get('external_id')}: {reason}")


def mark_unjudged(repo, rows):
    """Put the guard's failing verdict on pull requests GitHub will never run it for.

    The alternative was to accept the silence: a pull request on a branch that
    predates the guard gets no run, so nobody is told anything, and a missing check
    is indistinguishable from a passed one at the merge button. So the verdict is
    posted from here instead, by the run that *is* on master, against the pull
    request's head: same name, same meaning, an explicit failure saying the pull
    request could not be judged.

    Three rules the order of operations follows:

    * The replacement is published before the old verdict is withdrawn. A
      withdrawal that lands first leaves the pull request with no verdict at all
      for as long as the run takes, and no verdict reads exactly like a pull
      request nobody looked at. If the replacement cannot be published, the old
      failure stays and the next sweep tries again.
    * A verdict is withdrawn only when it no longer describes this pull request -
      a different base or head than it has now - or when the guard itself has
      reported on this head and so supersedes it. A base becoming eligible is not
      enough: until something judges the head, the unjudged verdict is still true.
    * One row's failure never strands another. Every write is attempted; the
      failures are counted and the run goes red.

    Returns (published, withdrawn, failed).
    """
    published = withdrawn = failed = 0
    for row in rows:
        number = row["number"]
        # Revalidate immediately before touching anything: the sweep's snapshot can
        # be minutes old, and a retarget in that window would be reconciled against
        # a base or head the pull request no longer has.
        try:
            live = api(f"/repos/{repo}/pulls/{number}")
        except Exception as err:  # noqa: BLE001 - cannot confirm the row, so say so
            print(f"FAIL: could not re-read #{number}: {type(err).__name__}: {err}")
            failed += 1
            continue
        if live.get("state") != "open":
            continue
        base, sha = live["base"]["ref"], live["head"]["sha"]

        try:
            runs, why = base_guard_status(repo, base)
            existing = our_verdicts(repo, sha)
            judged = guard_reported(repo, sha, number) if runs else False
        except Exception as err:  # noqa: BLE001 - a lookup that failed is not an answer
            print(f"FAIL: could not read the guard state for #{number} on {base}: "
                  f"{type(err).__name__}: {err}")
            failed += 1
            continue

        key = verdict_key(number, base, sha)
        current = [run for run in existing if run.get("external_id") == key]
        # Only this pull request's own verdicts are ever reconciled. A verdict
        # carrying another number belongs to another pull request that happens to
        # share this head commit, and withdrawing it would be this sweep deleting
        # a warning it never issued for work it does not own.
        others = [run for run in existing
                  if (parsed := parse_verdict_key(run.get("external_id")))
                  and parsed[0] == number and run.get("external_id") != key]

        # 1. Publish first, and only if this pull request needs a verdict of its own.
        if not runs and not any(run.get("conclusion") == "failure" for run in current):
            summary = (
                f"This pull request targets `{base}`, and the guard cannot start there: {why}. "
                f"GitHub reads the workflow that starts the guard from the pull request's base "
                f"branch, so where that branch carries nothing that can start it, there is no "
                f"run, no pass and no failure. That is not a pass, and it is not a skip - it is "
                f"a pull request nobody has checked.\n\n"
                f"Two ways to fix it, both of them on the branch rather than in this check:\n"
                f"1. Retarget the pull request to `master`.\n"
                f"2. Merge `master` into `{base}` so the branch carries the caller, then the "
                f"guard runs for real on the next push.\n\n"
                f"This verdict is posted by the nightly sweep, which runs from `master`."
            )
            # Revalidate immediately before publishing, for the same reason the
            # withdrawal below re-reads: the base and head used for the lookups are
            # a snapshot, and a retarget inside that window would put a failure on
            # the head naming a base the pull request no longer has. Skipping is not
            # a failure - the next sweep reconciles - but publishing it would be a
            # wrong verdict, which is worse than a late one.
            try:
                again = api(f"/repos/{repo}/pulls/{number}")
            except Exception as err:  # noqa: BLE001 - cannot confirm, so do not publish
                print(f"FAIL: could not re-read #{number} before publishing: "
                      f"{type(err).__name__}: {err}")
                failed += 1
                continue
            if (again.get("state") != "open" or again["base"]["ref"] != base
                    or again["head"]["sha"] != sha):
                print(f"#{number} moved while this sweep was reading it (base {base} -> "
                      f"{again['base']['ref']}, head {sha[:9]} -> {again['head']['sha'][:9]}); "
                      f"not publishing a verdict about a base it no longer has")
                continue
            try:
                api(f"/repos/{repo}/check-runs", "POST", {
                    "name": GUARD_CHECK,
                    "head_sha": sha,
                    "external_id": key,
                    "status": "completed",
                    "conclusion": "failure",
                    "output": {"title": "This pull request cannot be judged", "summary": summary},
                })
                published += 1
                print(f"published a failing {GUARD_CHECK} verdict on #{number} "
                      f"(base {base}: {why})")
            except Exception as err:  # noqa: BLE001 - a write that did not happen is not a verdict
                print(f"FAIL: could not publish the verdict on #{number}: "
                      f"{type(err).__name__}: {err}")
                failed += 1
                # Leave every existing verdict in place: a withdrawal now would take
                # away the only warning this pull request has.
                continue

        # 2. Withdraw only what no longer describes this pull request - and re-read
        # the pull request first, because it can be retargeted back to an earlier
        # base while this run is working, and then the verdict withdrawn here would
        # be the one that describes it again.
        for run in others:
            parsed = parse_verdict_key(run.get("external_id"))
            try:
                now = api(f"/repos/{repo}/pulls/{number}")
                if (now.get("state") == "open" and now["base"]["ref"] == parsed[1]
                        and now["head"]["sha"] == parsed[2]):
                    print(f"#{number} is back on {parsed[1]} at {parsed[2][:9]}; leaving that "
                          f"verdict in place, it describes the pull request again")
                    continue
            except Exception as err:  # noqa: BLE001 - cannot confirm, so leave it alone
                print(f"FAIL: could not re-read #{number} before withdrawing: "
                      f"{type(err).__name__}: {err}")
                failed += 1
                continue
            reason = ("it was issued for a base or head this pull request no longer has")
            try:
                retract(repo, run, reason)
                withdrawn += 1
            except Exception as err:  # noqa: BLE001 - one row must not strand the rest
                print(f"FAIL: could not withdraw {run.get('external_id')}: "
                      f"{type(err).__name__}: {err}")
                failed += 1

        # 3. A verdict left on a head this pull request has moved off. The check run
        # lives on the commit, so it stays visible there and on any other pull
        # request that shares that commit, which is a warning nobody owns.
        try:
            earlier = api_maybe(f"/repos/{repo}/pulls/{number}/commits?per_page=5") or []
        except Exception as err:  # noqa: BLE001
            # Counted, not swallowed: this list is how an obsolete verdict on an old
            # head gets found, so a lookup that failed leaves a warning standing and
            # the run must say so rather than exit zero with the failure still there.
            print(f"FAIL: could not list the commits of #{number}: {type(err).__name__}: {err}")
            failed += 1
            earlier = []
        for commit in earlier:
            if not isinstance(commit, dict):
                continue
            old_sha = commit.get("sha")
            if not old_sha or old_sha == sha:
                continue
            try:
                for run in our_verdicts(repo, old_sha):
                    parsed = parse_verdict_key(run.get("external_id"))
                    if not (parsed and parsed[0] == number
                            and run.get("conclusion") == "failure"):
                        continue
                    # Re-read before withdrawing, for the reason step 2 re-reads: a
                    # pull request can be retargeted back to the head this verdict
                    # describes while this run is working, and then the verdict is
                    # current again and withdrawing it takes away the only warning
                    # the pull request has.
                    try:
                        now = api(f"/repos/{repo}/pulls/{number}")
                    except Exception as err:  # noqa: BLE001 - cannot confirm, so leave it
                        print(f"FAIL: could not re-read #{number} before withdrawing the "
                              f"verdict on {old_sha[:9]}: {type(err).__name__}: {err}")
                        failed += 1
                        continue
                    if now.get("state") == "open" and now["head"]["sha"] == parsed[2]:
                        print(f"#{number} is back on {parsed[2][:9]}; leaving that verdict in "
                              f"place, it describes the pull request again")
                        continue
                    retract(repo, run, "this pull request's head has moved on, so the "
                                       "verdict belongs to a commit it no longer has")
                    withdrawn += 1
            except Exception as err:  # noqa: BLE001
                print(f"FAIL: could not reconcile the previous head {old_sha[:9]} of "
                      f"#{number}: {type(err).__name__}: {err}")
                failed += 1
        if runs and judged:
            for run in current:
                try:
                    retract(repo, run, "the guard itself has reported on this head, so this "
                                       "verdict is superseded")
                    withdrawn += 1
                except Exception as err:  # noqa: BLE001
                    print(f"FAIL: could not withdraw {run.get('external_id')}: "
                          f"{type(err).__name__}: {err}")
                    failed += 1
    return published, withdrawn, failed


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


def sweep_rows(repo, dead_only=False, include_master=False):
    """Return every open PR whose base is not master, with its base's state.

    `include_master` is for the verdict pass, not the tracker. A pull request that
    was retargeted to master leaves the tracker - correctly, it is no longer
    anybody's problem - but it can still be carrying a verdict this sweep published
    about the base it used to have, and that verdict has to be reconciled or it
    stays on the head for ever.
    """
    rows, page = [], 1
    while True:
        open_prs = api(f"/repos/{repo}/pulls?state=open&per_page=100&page={page}")
        if not open_prs:
            break
        for pr in open_prs:
            base = pr["base"]["ref"]
            if base == MASTER and not include_master:
                continue
            if base == MASTER:
                # A master row is only here for the verdict pass, which re-reads the
                # pull request and never uses this classification. Classifying it
                # would ask the API about the branch every commit has as its head,
                # and a failure there would end the sweep before it wrote anything.
                state, detail = "master", f"the base is {MASTER}"
            else:
                try:
                    state, detail = classify(prs_for_head(repo, base))
                    lookup_failed = False
                except Exception as err:  # noqa: BLE001 - one unreadable branch is not the sweep
                    # A lookup that failed is not an answer, and it is not a reason to
                    # reconcile nothing: every other pull request is still judged, the
                    # tracker still goes up, and the run goes red at the end. Before
                    # this, a single 502 here returned before either half ran.
                    print(f"FAIL: could not classify the base {base!r} of #{pr['number']}: "
                          f"{type(err).__name__}: {err}")
                    state = "unknown"
                    detail = (f"the branch lookup failed ({type(err).__name__}); "
                              f"not classified this run")
                    lookup_failed = True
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
                    "lookup_failed": lookup_failed,
                }
            )
        if len(open_prs) < 100:
            break
        page += 1
    return rows


TRACKER_TITLE = "Open pull requests that are not based on master"
# Two files, and the split matters for everything below. The caller is the thin
# file that carries the trigger; it sits in the pull request, so the copy GitHub
# reads is the one on the pull request's BASE branch. The reusable workflow is
# the code, pinned to a ref, so what judges a pull request is never the pull
# request's own copy of it.
GUARD_WORKFLOW = ".github/workflows/pr-base-guard.yml"
CALLER_WORKFLOW = ".github/workflows/pr-base-guard-call.yml"
# The job name inside the reusable workflow.
GUARD_JOB = "PR base branch"
# What GitHub calls the check: "<caller job> / <reusable job>". A reusable
# workflow's check run is named for the calling job first, so the name this
# sweep publishes under has to be the composed one - a verdict under any other
# name is a red nobody's required context looks at, and nothing the guard's own
# run can ever supersede. base_guard_status() refuses to publish if the two
# files stop composing to this.
GUARD_CHECK = "base / PR base branch"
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
            "merge-order decision, not a dead base - but it is also a pull request whose per-PR "
            "check this sweep cannot count on. GitHub reads the workflow that starts the guard "
            "from the pull request's *base* branch, so a base that predates "
            "`.github/workflows/pr-base-guard-call.yml` cannot start the guard, and a branch cut "
            "from master after the caller landed does carry it and does run. Which of the two a given "
            "pull request is, is not claimed here: the verdict pass reads it, leaves a real guard "
            "result alone, and posts a failing verdict where there is none.",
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
            "whether the guard can start on them is not established here either, for the same "
            "reason as the stack above.",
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

    # ---- the unjudged verdict: what is published, what is withdrawn, in what order ----
    # Two files now. The caller carries the trigger and sits in the pull request,
    # so the copy that matters is the one on the base branch; the reusable
    # workflow carries the code and is pinned to a ref. Both are read, and a base
    # is only "carrying a guard that runs" when the pair composes to the check
    # name this sweep publishes under.
    REUSABLE_OK = ("on:\n"
                   "  workflow_call:\n"
                   "jobs:\n"
                   "  base:\n"
                   "    name: PR base branch\n")
    CALLER_OK = ("on:\n"
                 "  pull_request:\n"
                 "    types: [opened, edited]\n"
                 "jobs:\n"
                 "  base:\n"
                 "    uses: o/r/.github/workflows/pr-base-guard.yml@master\n")
    verdict_cases = 0

    def files(caller, guard=REUSABLE_OK):
        return {"call": caller, "guard": guard}

    class Fake:
        """A recorder standing in for the API, so the assertions are about calls made."""

        def __init__(self, pr=None, contents=None, runs=None, post_error=None,
                     patch_error=None, guard_run=None):
            self.calls = []
            self.pr = pr if pr is not None else {
                "state": "open", "base": {"ref": "w1-old"}, "head": {"sha": "a" * 40}}
            self.contents = contents
            self.runs = runs or []
            self.post_error = post_error
            self.patch_error = patch_error
            self.guard_run = guard_run
            self.commits = []
            self.run_prs = [71]

        def __call__(self, path, method="GET", payload=None):
            self.calls.append((method, path, payload))
            if re.search(r"/pulls/\d+/commits", path):
                return self.commits
            if "/actions/runs/" in path:
                return {"pull_requests": [{"number": n} for n in self.run_prs]}
            if "/pulls/" in path:
                return self.pr
            if "/contents/" in path:
                if self.contents is None:
                    raise urllib.error.HTTPError(path, 404, "Not Found", {}, None)
                if "call" in self.contents or "guard" in self.contents:
                    # The caller is read from the base branch, the reusable
                    # workflow from the ref the caller pins. Two reads, two files.
                    key = "call" if "pr-base-guard-call.yml" in path else "guard"
                    text = self.contents.get(key)
                    if text is None:
                        raise urllib.error.HTTPError(path, 404, "Not Found", {}, None)
                    return {"content": base64.b64encode(text.encode()).decode()}
                return self.contents
            if "/check-runs" in path and method == "GET":
                runs = list(self.runs)
                if self.guard_run:
                    runs.append({"id": 77, "external_id": None, "conclusion": self.guard_run,
                                 "details_url": "https://github.com/o/r/actions/runs/4242/job/9"})
                return {"check_runs": runs}
            if path.endswith("/check-runs") and method == "POST":
                if self.post_error:
                    raise RuntimeError(self.post_error)
                return {"id": 1}
            if method == "PATCH":
                if self.patch_error:
                    raise RuntimeError(self.patch_error)
                return {}
            return {}

        def posts(self):
            return [c for c in self.calls if c[0] == "POST" and c[1].endswith("/check-runs")]

        def patches(self):
            return [c for c in self.calls if c[0] == "PATCH"]

    target = [{"number": 71, "base": "w1-old", "sha": "a" * 40, "state": "alive",
               "title": "t", "detail": "d", "url": "u"}]
    saved_api = api
    try:
        def run(fake, rows=None):
            globals()["api"] = fake
            return mark_unjudged("o/r", rows or target)

        # A base that carries a caller which starts and a reusable guard it can
        # reach: nothing to say.
        fake = Fake(contents=files(CALLER_OK))
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if fake.posts() or fake.patches() or published or failed:
            failures += 1
            print(f"  SELF-TEST FAIL: touched a PR whose base carries a working guard: {fake.calls}")
        else:
            print("  self-test ok: nothing is published where the base carries a guard that starts")

        # Presence is not a report, and text is not a report either.
        for name, contents in [
            ("a caller with no pull_request trigger",
             files("on:\n  push:\njobs:\n  base:\n"
                   "    uses: o/r/.github/workflows/pr-base-guard.yml@master\n")),
            ("a caller still on pull_request_target",
             files("on:\n  pull_request_target:\njobs:\n  base:\n"
                   "    uses: o/r/.github/workflows/pr-base-guard.yml@master\n")),
            ("a caller whose branches filter excludes the base",
             files("on:\n  pull_request:\n    branches: [master, 'release/**']\n"
                   "jobs:\n  base:\n"
                   "    uses: o/r/.github/workflows/pr-base-guard.yml@master\n")),
            ("a caller whose job never calls the guard",
             files("on:\n  pull_request:\njobs:\n  base:\n    runs-on: ubuntu-latest\n"
                   "    steps:\n      - run: echo hi\n")),
            ("a caller pinning a ref that does not carry the guard",
             files(CALLER_OK, guard=None)),
            ("a pinned copy that is not a reusable workflow",
             files(CALLER_OK, guard="on:\n  push:\njobs:\n  base:\n    name: PR base branch\n")),
            ("a pinned copy with the job renamed",
             files(CALLER_OK, guard="on:\n  workflow_call:\njobs:\n  base:\n"
                                    "    name: Something else\n")),
        ]:
            fake = Fake(contents=contents)
            published, withdrawn, failed = run(fake)
            verdict_cases += 1
            if len(fake.posts()) == 1 and published == 1 and failed == 0:
                print(f"  self-test ok: {name} gets a verdict")
            else:
                failures += 1
                print(f"  SELF-TEST FAIL {name}: {fake.calls}")

        # A branches filter that admits the base, and a quoted job name, both count.
        for name, contents in [
            ("a branches filter that admits the base",
             files("on:\n  pull_request:\n    branches: [master, 'w1-*']\n"
                   "jobs:\n  base:\n"
                   "    uses: o/r/.github/workflows/pr-base-guard.yml@master\n")),
            ("a quoted job name",
             files('on:\n  pull_request:\njobs:\n  base:\n    name: "base"\n'
                   "    uses: o/r/.github/workflows/pr-base-guard.yml@master\n")),
        ]:
            fake = Fake(contents=contents)
            published, withdrawn, failed = run(fake)
            verdict_cases += 1
            if not fake.posts() and not published and failed == 0:
                print(f"  self-test ok: {name} is read as the guard running")
            else:
                failures += 1
                print(f"  SELF-TEST FAIL {name} (failed={failed}): {fake.calls}")

        # The names must compose to the name this sweep publishes under. A caller
        # whose job would produce a different check name gets no verdict at all:
        # a red under a name nothing reads could never be withdrawn or superseded,
        # so the sweep says it could not read the state and the run goes red.
        fake = Fake(contents=files('on:\n  pull_request:\njobs:\n  base:\n'
                                   '    name: guard\n'
                                   "    uses: o/r/.github/workflows/pr-base-guard.yml@master\n"))
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if not fake.posts() and failed == 1:
            print("  self-test ok: a caller whose check name would differ publishes nothing and "
                  "fails the run")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: published under a name the guard never uses: {fake.calls}")

        # The published verdict: its name, its head, and a key carrying all three parts.
        fake = Fake()
        published, withdrawn, failed = run(fake)
        posts = fake.posts()
        verdict_cases += 1
        ok = (len(posts) == 1 and published == 1 and failed == 0
              and posts[0][2]["name"] == GUARD_CHECK
              and posts[0][2]["head_sha"] == "a" * 40
              and posts[0][2]["conclusion"] == "failure"
              and posts[0][2]["external_id"] == verdict_key(71, "w1-old", "a" * 40))
        if ok:
            print("  self-test ok: the verdict is keyed by pull request, base and head")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: the published verdict was {posts}")

        # Two pull requests sharing a head: reconciling one must not touch the other.
        shared = [{"id": 31, "external_id": verdict_key(72, "w9-other", "a" * 40),
                   "conclusion": "failure"}]
        fake = Fake(runs=shared)
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if not fake.patches():
            print("  self-test ok: another pull request's verdict on the same head is left alone")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: withdrew another PR's verdict: {fake.calls}")

        # A verdict for this pull request on an older base: replacement first, then withdrawal.
        stale = [{"id": 9, "external_id": verdict_key(71, "w0-older", "a" * 40),
                  "conclusion": "failure"}]
        fake = Fake(runs=stale)
        published, withdrawn, failed = run(fake)
        order = [i for i, c in enumerate(fake.calls)
                 if (c[0] == "POST" and c[1].endswith("/check-runs")) or c[0] == "PATCH"]
        verdict_cases += 1
        ok = (len(order) == 2 and fake.calls[order[0]][0] == "POST"
              and fake.calls[order[1]][0] == "PATCH"
              and fake.calls[order[1]][2]["conclusion"] == "neutral"
              and published == 1 and withdrawn == 1)
        if ok:
            print("  self-test ok: the replacement is published before the old verdict is withdrawn")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: order was {fake.calls}")

        # If the replacement cannot be published, nothing is withdrawn.
        fake = Fake(runs=stale, post_error="422 Validation Failed")
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if not fake.patches() and failed == 1:
            print("  self-test ok: a failed replacement leaves the old failure standing")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: {fake.calls}")

        # The guard has reported on the head: our verdict is superseded and withdrawn.
        current_key = [{"id": 9, "external_id": verdict_key(71, "w1-old", "a" * 40),
                        "conclusion": "failure"}]
        fake = Fake(contents=files(CALLER_OK), runs=current_key, guard_run="success")
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if len(fake.patches()) == 1 and not fake.posts():
            print("  self-test ok: a verdict is withdrawn once the guard reports on that head")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: {fake.calls}")

        # The base carries the guard but the guard has not reported: the verdict stays.
        fake = Fake(contents=files(CALLER_OK), runs=current_key)
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if not fake.patches() and not fake.posts():
            print("  self-test ok: an unjudged verdict stays until something judges that head")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: withdrew before anything judged the head: {fake.calls}")

        # A retarget to master: out of the tracker, still reconciled.
        master_row = [{"number": 71, "base": MASTER, "sha": "a" * 40, "state": "alive",
                       "title": "t", "detail": "d", "url": "u"}]
        fake = Fake(pr={"state": "open", "base": {"ref": MASTER}, "head": {"sha": "a" * 40}},
                    contents=files(CALLER_OK), runs=stale)
        published, withdrawn, failed = run(fake, master_row)
        verdict_cases += 1
        if len(fake.patches()) == 1 and not fake.posts():
            print("  self-test ok: a pull request retargeted to master has its old verdict withdrawn")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: retarget to master was {fake.calls}")

        # One row's failed withdrawal does not strand the next row.
        two = [{"number": 71, "base": "w1-old", "sha": "a" * 40, "state": "alive",
                "title": "t", "detail": "d", "url": "u"},
               {"number": 72, "base": "w2-other", "sha": "b" * 40, "state": "alive",
                "title": "t", "detail": "d", "url": "u"}]

        class TwoRows(Fake):
            def __init__(self, **kw):
                super().__init__(**kw)
                self.runs = [{"id": 9, "external_id": verdict_key(71, "w0-older", "a" * 40),
                              "conclusion": "failure"}]

            def __call__(self, path, method="GET", payload=None):
                if "/pulls/72" in path:
                    self.calls.append((method, path, payload))
                    return {"state": "open", "base": {"ref": "w2-other"}, "head": {"sha": "b" * 40}}
                if "/commits/" in path and "b" * 40 in path and method == "GET":
                    self.calls.append((method, path, payload))
                    return {"check_runs": []}
                return super().__call__(path, method, payload)

        fake = TwoRows(patch_error="500 Server Error")
        published, withdrawn, failed = run(fake, two)
        verdict_cases += 1
        posted_for_72 = [c for c in fake.posts() if c[2]["head_sha"] == "b" * 40]
        if failed >= 1 and posted_for_72:
            print("  self-test ok: a failed withdrawal is counted and the next row is still handled")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: {fake.calls}")

        # A guard lookup that errored is a failure, not an answer.
        class Broken(Fake):
            def __call__(self, path, method="GET", payload=None):
                self.calls.append((method, path, payload))
                if "/contents/" in path:
                    raise RuntimeError("502 Bad Gateway")
                return super().__call__(path, method, payload)

        fake = Broken()
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if failed == 1 and not fake.posts():
            print("  self-test ok: a guard lookup that failed makes the sweep fail instead of continuing")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: a failed lookup returned {published}/{failed}")

        # A pull request that moved under the sweep is reconciled against what it is now.
        fake = Fake(pr={"state": "open", "base": {"ref": "w2-other"}, "head": {"sha": "b" * 40}})
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if fake.posts() and fake.posts()[0][2]["head_sha"] == "b" * 40:
            print("  self-test ok: a pull request that moved is judged where it is now, not where it was")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: {fake.calls}")
    finally:
        globals()["api"] = saved_api

        # A guard run produced for another pull request does not judge this one.
        shared_head = Fake(contents=files(CALLER_OK),
                           runs=current_key, guard_run="success")
        shared_head.run_prs = [72]
        published, withdrawn, failed = run(shared_head)
        verdict_cases += 1
        if not shared_head.patches():
            print("  self-test ok: a guard run for another pull request on the same head "
                  "does not clear this one's verdict")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: withdrew on another PR's guard run: {shared_head.calls}")

        # branches-ignore: a base the workflow ignores gets no run, so it needs a verdict.
        fake = Fake(contents=files(
            "on:\n  pull_request:\n    branches-ignore: [w1-old]\n"
            "jobs:\n  base:\n"
            "    uses: o/r/.github/workflows/pr-base-guard.yml@master\n"))
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if len(fake.posts()) == 1:
            print("  self-test ok: a base matched by branches-ignore gets a verdict")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: branches-ignore was {fake.calls}")

        # Ordered branch filters: the last match decides, so a later positive
        # pattern re-includes a branch an earlier negation excluded.
        ordered = files(
            "on:\n  pull_request:\n"
            "    branches: [release/**, '!release/private/**', release/private/hotfix]\n"
            "jobs:\n  base:\n"
            "    uses: o/r/.github/workflows/pr-base-guard.yml@master\n")
        fake = Fake(contents=ordered,
                    pr={"state": "open", "base": {"ref": "release/private/hotfix"},
                        "head": {"sha": "a" * 40}})
        published, withdrawn, failed = run(fake, [dict(target[0], base="release/private/hotfix")])
        verdict_cases += 1
        if not fake.posts():
            print("  self-test ok: a later positive branch pattern re-includes the base")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: ordered filters were {fake.calls}")

        # A verdict left on a head the pull request has moved off is withdrawn.
        old_head_verdict = [{"id": 55, "external_id": verdict_key(71, "w1-old", "b" * 40),
                             "conclusion": "failure"}]

        class OldHead(Fake):
            def __call__(self, path, method="GET", payload=None):
                if "/commits/" + "b" * 40 + "/check-runs" in path:
                    self.calls.append((method, path, payload))
                    return {"check_runs": old_head_verdict}
                return super().__call__(path, method, payload)

        fake = OldHead()
        fake.commits = [{"sha": "b" * 40}]
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if withdrawn >= 1 and any(c[1].endswith("/check-runs/55") for c in fake.patches()):
            print("  self-test ok: a verdict on a head the pull request left is withdrawn")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: previous-head cleanup was {fake.calls}")

        # Retargeted back while the sweep works: the matching verdict is left alone.
        back = Fake(pr={"state": "open", "base": {"ref": "w0-older"}, "head": {"sha": "a" * 40}},
                    runs=stale)
        published, withdrawn, failed = run(back)
        verdict_cases += 1
        if not back.patches():
            print("  self-test ok: a verdict that matches the pull request again is not withdrawn")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: withdrew a matching verdict: {back.calls}")

        # The previous-head path has the same window as the old-base one: the pull
        # request can return to the head a verdict describes while this run is
        # working, and then that verdict is current again. The re-read has to happen
        # before the withdrawal, not after it.
        class BackToOldHead(Fake):
            def __init__(self, *args, **kwargs):
                super().__init__(*args, **kwargs)
                self.pull_reads = 0

            def __call__(self, path, method="GET", payload=None):
                if "/pulls/" in path and not path.endswith("/commits"):
                    self.pull_reads += 1
                    if self.pull_reads > 1:
                        self.pr = dict(self.pr, head={"sha": "b" * 40})
                return super().__call__(path, method, payload)

        back_old = BackToOldHead()
        back_old.commits = [{"sha": "b" * 40}]

        class BackToOldHeadApi(BackToOldHead):
            def __call__(self, path, method="GET", payload=None):
                if "/commits/" + "b" * 40 + "/check-runs" in path:
                    self.calls.append((method, path, payload))
                    return {"check_runs": [{"id": 56,
                                            "external_id": verdict_key(71, "w1-old", "b" * 40),
                                            "conclusion": "failure"}]}
                return super().__call__(path, method, payload)

        back_old = BackToOldHeadApi()
        back_old.commits = [{"sha": "b" * 40}]
        published, withdrawn, failed = run(back_old)
        verdict_cases += 1
        if not any(c[1].endswith("/check-runs/56") for c in back_old.patches()) and failed == 0:
            print("  self-test ok: a pull request that returned to an old head keeps that "
                  "head's verdict")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: withdrew a verdict the pull request is back on: "
                  f"{back_old.calls}")

        # A previous-head lookup that failed is a sweep failure, not a clean exit: the
        # list is how an obsolete verdict gets found, so silence here leaves a warning
        # standing and reports success.
        class CommitsFail(Fake):
            def __call__(self, path, method="GET", payload=None):
                if re.search(r"/pulls/\d+/commits", path):
                    self.calls.append((method, path, payload))
                    raise RuntimeError("502 Bad Gateway")
                return super().__call__(path, method, payload)

        broken = CommitsFail()
        published, withdrawn, failed = run(broken)
        verdict_cases += 1
        if failed >= 1:
            print("  self-test ok: a failed previous-head lookup makes the sweep fail")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: a failed previous-head lookup exited clean: {broken.calls}")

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
                rows = sweep_rows(repo, dead_only=False, include_master=True)
                tracker_rows = [row for row in rows if row["base"] != MASTER]
                # The tracker goes up and the verdicts are reconciled either way; the
                # run is red because a branch it could not read means the list is
                # incomplete, and an incomplete list that reports success is the
                # silence this whole check exists to break.
                unclassified = [row["number"] for row in rows if row.get("lookup_failed")]
                # The two halves are independent, and one failing must not stop the
                # other: a tracker that could not be written is not a reason to skip
                # the verdicts, and a verdict that could not be published is not a
                # reason to skip the tracker. Both are collected and both are
                # reported, and either one turns the run red.
                code = 0
                try:
                    code = upsert_issue(repo, tracker_rows)
                except Exception as err:  # noqa: BLE001 - report it, then do the other half
                    print(f"FAIL: the tracking issue could not be written: "
                          f"{type(err).__name__}: {err}")
                    code = 1
                if unclassified:
                    print(f"FAIL: {len(unclassified)} branch lookup(s) failed, so this list is "
                          f"incomplete: {', '.join('#' + str(n) for n in unclassified)}")
                    code = 1
                if args.mark_unjudged:
                    published, withdrawn, failed = mark_unjudged(repo, rows)
                    print(f"verdicts: {published} published, {withdrawn} withdrawn, {failed} failed")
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
