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


GUARD_HISTORY_PAGES = 5
GUARD_HISTORY_PER_PAGE = 100


def guard_observed(repo, base):
    """Has the guard been SEEN to run for a pull request based on this base?

    Returns (observed, evidence, error). This is the only source of "the guard runs
    here", and it asks the run history rather than the workflow file: a run records
    the base of the pull requests it belongs to, and a run that started is the one
    thing a workflow file cannot tell you. A startup_failure is excluded on purpose -
    it is the exact silence this whole check exists to catch, and counting it as a
    run would make the guard's worst state its best evidence.

    Three ways this can answer, and they are not interchangeable:

    * observed - a qualifying run is on record, with its id and conclusion.
    * not observed - the history was read to its end and nothing qualified. That is
      an answer.
    * error - the history could not be read. That is NOT "not observed": the third
      return value carries why, and the caller turns it into GUARD_UNREAD and a red
      run. An unreadable lookup that resolved to "nothing there" is the failure this
      whole morning was made of.

    A workflow file that is not registered answers 404 here; that is not an error,
    it is the answer "no run of this file exists", and the other path still gets
    asked. Every other status is an error.

    The history is paginated, so one page is not the record: the loop walks up to
    GUARD_HISTORY_PAGES pages before it says no run exists. A qualifying run at
    position 101 is still a run, and calling it "never seen to run" would be a claim
    the data does not support.
    """
    errors = []
    for path in GUARD_WORKFLOWS:
        name = path.rsplit("/", 1)[-1]
        page = 1
        while page <= GUARD_HISTORY_PAGES:
            try:
                listing = api(f"/repos/{repo}/actions/workflows/{name}/runs"
                              f"?per_page={GUARD_HISTORY_PER_PAGE}&page={page}")
            except urllib.error.HTTPError as err:
                if err.code == 404:
                    break
                errors.append(f"could not list runs of {name} (page {page}): HTTP {err.code}")
                break
            except Exception as err:  # noqa: BLE001 - unreadable is not empty
                errors.append(f"could not list runs of {name} (page {page}): "
                              f"{type(err).__name__}: {err}")
                break
            runs = (listing or {}).get("workflow_runs") or []
            for run in runs:
                if run.get("status") != "completed":
                    continue
                if run.get("conclusion") in (None, "startup_failure"):
                    continue
                for pr in run.get("pull_requests") or []:
                    if ((pr.get("base") or {}).get("ref")) == base:
                        return True, (f"a `{name}` run for a pull request based on `{base}` is on "
                                      f"record (run {run.get('id')}, {run.get('conclusion')})"), None
            if len(runs) < GUARD_HISTORY_PER_PAGE:
                break
            page += 1
    if errors:
        return None, None, "; ".join(errors)
    return False, None, None


def _copy_can_start(text, base, path):
    """Can this copy of the guard start for a pull request based on `base`?

    Returns (runs, why). Text is all this reads; see the limit at the end of
    base_guard_status.
    """
    lines = text.splitlines()
    trigger = None
    for i, line in enumerate(lines):
        if re.match(r"^\s+pull_request_target:\s*$", line):
            trigger = _block(lines, i)
            break
    if trigger is None:
        return False, f"`{path}` on `{base}` does not start on `pull_request_target`"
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
        return False, (f"`{path}` on `{base}` starts only on {branches}, which does not include "
                       f"`{base}`")
    if ignored and any(_glob(pattern, base) for pattern in ignored):
        return False, f"`{path}` on `{base}` ignores `{base}`, so it never starts for it"
    names = _workflow_jobs(text)
    if not any(name == GUARD_CHECK or (name is None and job_id == GUARD_CHECK)
               for job_id, name in names):
        return False, f"`{path}` on `{base}` has no job named `{GUARD_CHECK}`"
    return True, f"`{base}` carries `{path}`, which starts on its own"


def base_guard_status(repo, base):
    """What the guard is on this base branch, in three states rather than two.

    Returns (state, path, why):

      GUARD_RUNNING - a guard run for a pull request based on `base` has been
                      observed in the run history. This is the only state that says
                      the guard works, and it is never read out of the YAML.
      GUARD_STUCK   - a copy is on `base` and cannot start for a pull request based
                      on it: no `pull_request_target` trigger, a branches filter
                      that excludes it, or no job under the name this check
                      publishes. The file is present, so the branch reads as
                      guarded, and nothing runs. This is the state that cost
                      2026-12-06.
      GUARD_ABSENT  - neither known path is on `base`.
      GUARD_UNOBSERVED - a copy is on `base` and reads as able to start, and no run
                      has been seen for a pull request based on it. This is a red
                      run: it is the state the guard was in all day on 2026-12-06,
                      with a correct file and no runs, and calling it "guarded"
                      because the text looked right is the mistake that cost the day.

    Two paths are tried because the guard was renamed: pr-base-guard-target.yml is
    where it lives now, pr-base-guard.yml is what every branch cut before the rename
    carries. A base that carries the old copy which still starts is GUARD_RUNNING -
    the file name is not the policy, the copy is. `path` is the file the answer is
    about, and None when there is none.

    Which branch is read, and why it is not the default branch: a
    `pull_request_target` workflow is taken from the pull request's BASE branch -
    the branch the pull request targets - not from the default branch. That is the
    whole reason a pull request on an older branch gets no run: GitHub looks on
    that older branch and finds nothing. Asking the default branch would answer a
    different question ("does master carry the guard", always yes once this lands)
    and would then suppress the verdict exactly where it is needed.

    The limit, stated rather than hidden: this reads text, and text is not a
    report. A workflow definition substituted under the same job name would satisfy
    every check here without enforcing the policy. That needs write access to the
    base branch, and it is a limit of reading a workflow instead of its results.
    """
    present = stuck = None
    for path in GUARD_WORKFLOWS:
        raw = api_maybe(f"/repos/{repo}/contents/{path}?ref={quote(base, safe='')}")
        if raw is None:
            continue
        try:
            text = base64.b64decode(raw.get("content") or "").decode("utf-8", "replace")
        except Exception as err:  # noqa: BLE001 - an unreadable copy is not a verdict either way
            raise RuntimeError(f"could not read {path} on {base}: {type(err).__name__}: {err}")
        can_start, why = _copy_can_start(text, base, path)
        if can_start and present is None:
            present = (path, why)
        elif not can_start and stuck is None:
            stuck = (path, why)
    if present is None and stuck is None:
        return GUARD_ABSENT, None, (f"neither `{GUARD_WORKFLOWS[0]}` nor `{GUARD_WORKFLOWS[1]}` "
                                    f"is on `{base}`")
    if present is None:
        path, why = stuck
        return GUARD_STUCK, path, why
    path, why = present
    if path == GUARD_WORKFLOWS[1]:
        # pull_request_target reads the workflow from the DEFAULT branch, not from
        # the base the pull request targets. So once the default branch carries the
        # renamed file, a copy of the old one sitting on an older base cannot start
        # no matter how correct it reads - the file that runs is the default
        # branch's, and there is no longer one by that name there.
        try:
            default_has_new = api_maybe(
                f"/repos/{repo}/contents/{GUARD_WORKFLOWS[0]}?ref={quote(MASTER, safe='')}") is not None
        except Exception as err:  # noqa: BLE001 - unreadable is not an answer
            return GUARD_UNREAD, path, (
                f"could not tell whether `{MASTER}` still registers `{GUARD_WORKFLOWS[1]}`: "
                f"{type(err).__name__}: {err}")
        if default_has_new:
            return GUARD_STUCK, path, (
                f"`{path}` is on `{base}`, but `pull_request_target` runs the copy on `{MASTER}`, "
                f"and `{MASTER}` carries `{GUARD_WORKFLOWS[0]}` instead. A legacy copy on an older "
                f"base cannot start: the file that runs is not the one on the base.")
    observed, evidence, error = guard_observed(repo, base)
    if error:
        return GUARD_UNREAD, path, (
            f"could not read the run history for `{base}`, so whether the guard has ever run there "
            f"is unknown rather than negative: {error}")
    if observed:
        return GUARD_RUNNING, path, evidence
    return GUARD_UNOBSERVED, path, (
        f"`{path}` is on `{base}` and reads as able to start, but no guard run for a pull "
        f"request based on `{base}` has been observed: a workflow file is not a run, and a "
        f"copy that GitHub never starts looks exactly like a copy that works")


def guard_state_for(repo, base, cache=None):
    """base_guard_status, memoised per base, with a failure recorded rather than raised.

    A base whose guard state could not be read is GUARD_UNREAD, which is not
    GUARD_ABSENT: "could not tell" and "there is none" are the two answers this
    whole check exists to keep apart.
    """
    if cache is not None and base in cache:
        return cache[base]
    try:
        answer = base_guard_status(repo, base)
    except Exception as err:  # noqa: BLE001 - recorded as unknown, and the run goes red
        answer = (GUARD_UNREAD, None, f"the guard lookup failed ({type(err).__name__})")
    if cache is not None:
        cache[base] = answer
    return answer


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


def _run_belongs_to(repo, run, number, base):
    """Did this check run come from a workflow run on this pull request?

    A check run belongs to a commit, and two pull requests can share a commit while
    targeting different bases. Without this, the guard run that judged the other
    pull request would be read as having judged this one, and this one's fallback
    would be withdrawn while nothing had checked it.

    The base is checked as well as the number, and for the same reason one step
    further out: a pull request that passes the guard on master and is then
    retargeted at an older branch keeps its head commit, so a report earned against
    master would be read as a report on the older base. That report is true of
    something - just not of what is about to merge.
    """
    match = re.search(r"/actions/runs/(\d+)", str(run.get("details_url") or ""))
    if not match:
        return False
    data = api_maybe(f"/repos/{repo}/actions/runs/{match.group(1)}")
    if not data:
        return False
    return any(pr.get("number") == number
               and ((pr.get("base") or {}).get("ref")) == base
               for pr in (data.get("pull_requests") or []))


def guard_reported(repo, sha, number, base):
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
            if _run_belongs_to(repo, run, number, base):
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
            guard_state, guard_path, why = base_guard_status(repo, base)
            existing = our_verdicts(repo, sha)
            # The observation that decides is about THIS pull request: has the guard
            # itself reported on this head? The base-level state only explains a
            # missing report - it never stands in for one, because a file that reads
            # correctly is not a run.
            judged = guard_reported(repo, sha, number, base)
            print(f"#{number} base {base}: guard {guard_state}"
                  f"{' (' + guard_path + ')' if guard_path else ''}, "
                  f"reported on this head: {judged}")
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
        #    A pull request that targets master is never given one: the guard runs for
        #    these, so a missing report on the head means the guard has not got there
        #    yet, and a failing verdict posted by the sweep would be the sweep
        #    inventing a result for the one base the guard actually covers. Withdrawal
        #    below still applies, so an old verdict on master can still be taken back.
        if base == MASTER:
            print(f"#{number} targets {MASTER}: no fallback verdict is published for these")
        elif not judged and not any(run.get("conclusion") == "failure" for run in current):
            if guard_state == GUARD_STUCK:
                state_line = (
                    f"That branch carries a copy of the guard and that copy cannot start for a "
                    f"pull request based on it. A copy that is present and cannot start is the "
                    f"state that looks fixed: the file is on the branch, and it reports nothing."
                )
            elif guard_state == GUARD_RUNNING:
                state_line = (
                    f"A guard run for a pull request based on this base is on record, so the guard "
                    f"does run here - and nothing has reported on this pull request's head. The "
                    f"guard runs and did not judge this pull request, which is still a pull request "
                    f"nobody has checked."
                )
            elif guard_state == GUARD_UNOBSERVED:
                state_line = (
                    f"That branch carries a copy of the guard that reads as able to start, and no "
                    f"guard run for a pull request based on it has ever been observed. A workflow "
                    f"file is not a run: a copy GitHub never starts looks exactly like a copy that "
                    f"works, and this is the state the guard itself was in all day on 2026-12-06."
                )
            else:
                state_line = (
                    f"That branch carries no copy of the guard at either "
                    f"`{GUARD_WORKFLOWS[0]}` or `{GUARD_WORKFLOWS[1]}`."
                )
            summary = (
                f"This pull request targets `{base}`, and the guard cannot start there: {why}. "
                f"{state_line} "
                f"GitHub reads a `pull_request_target` workflow from the pull request's base "
                f"branch, so where that branch has no copy that can start, there is no run, no "
                f"pass and no failure. That is not a pass, and it is not a skip - it is a pull "
                f"request nobody has checked.\n\n"
                f"Two ways to fix it, both of them on the branch rather than in this check:\n"
                f"1. Retarget the pull request to `master`.\n"
                f"2. Merge `master` into `{base}` so the branch carries the guard, then the "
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
        if judged:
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
    guard_cache = {}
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
                guard_state, guard_path, guard_why = None, None, "not asked: this is master"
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
                # Which guard this base carries, and whether it can start: the
                # tracker used to say "a base that predates the guard cannot start
                # it" and leave the reader to work out which case a branch is in.
                # Cached per base - a stack of ten pull requests asks once.
                guard_state, guard_path, guard_why = guard_state_for(repo, base, guard_cache)
                if guard_state == GUARD_UNREAD:
                    lookup_failed = True
            # A row whose guard state could not be read is kept even when the filter
            # would drop it: --dead-only is a view, not a reason to lose the one
            # finding that says this run did not establish what it claims. Dropping
            # it here let the sweep print OK and exit 0 with a lookup failure in hand.
            if dead_only and state not in DEAD and not lookup_failed:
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
                    "guard": guard_state,
                    "guard_path": guard_path,
                    "guard_why": guard_why,
                    "lookup_failed": lookup_failed,
                }
            )
        if len(open_prs) < 100:
            break
        page += 1
    return rows


TRACKER_TITLE = "Open pull requests that are not based on master"
# Two paths, because the guard moved. It was pr-base-guard.yml until 2026-12-06,
# when it was renamed to pr-base-guard-target.yml to escape a workflow registration
# that had been stuck since 06:03:51Z. A long-lived branch cut before the rename
# carries the old file and will never be given the new one, so "no guard at all" is
# only true when neither path is there - and a sweep that looked at one name would
# have called every such branch guarded, or unguarded, depending on which name it
# happened to know. Newest first: when a base carries both, the one that can start
# is the one that decides.
GUARD_WORKFLOWS = (
    ".github/workflows/pr-base-guard-target.yml",
    ".github/workflows/pr-base-guard.yml",
)
GUARD_WORKFLOW = GUARD_WORKFLOWS[0]
# Four states, and only one of them comes from watching rather than reading.
# GUARD_RUNNING needs an observed run: a copy that is present and reads correctly is
# still not evidence that GitHub will ever start it - that is the whole lesson of
# 2026-12-06, when the file was correct and every run was a startup_failure. GUARD_STUCK
# is the definite negative text can give (a copy is there and cannot start); GUARD_ABSENT
# is the other one (no copy at all); GUARD_UNOBSERVED is everything left, and it is a
# red run, not a guess.
GUARD_RUNNING = "running"
GUARD_STUCK = "stuck"
GUARD_ABSENT = "absent"
GUARD_UNOBSERVED = "not-observed"
GUARD_UNREAD = "unknown"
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


def guard_cell(row):
    """One cell describing the guard on a base, in the three states it can be in."""
    state = row.get("guard")
    if state == GUARD_RUNNING:
        return f"carries `{row.get('guard_path')}`, which starts"
    if state == GUARD_STUCK:
        return f"carries `{row.get('guard_path')}`, which cannot start"
    if state == GUARD_ABSENT:
        return "no guard at either path"
    if state == GUARD_UNOBSERVED:
        return f"carries `{row.get('guard_path')}`, never seen to run"
    if state == GUARD_UNREAD:
        return "not read this run"
    return "not asked"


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
            "check this sweep cannot count on. GitHub reads a `pull_request_target` workflow from "
            "the pull request's *base* branch, so what that branch carries decides whether the "
            "guard runs at all. The guard is at "
            f"`{GUARD_WORKFLOWS[0]}` now and was at `{GUARD_WORKFLOWS[1]}` before it was renamed, "
            "and a long-lived branch can carry either, both or neither. The last column says which "
            "of the three it is, because they are not the same problem: a base with no guard has "
            "never been guarded, and a base whose copy cannot start is the worse case - the file is "
            "there, so it reads as fixed, and it reports nothing. The verdict pass reads the same "
            "answer, leaves a real guard result alone, and posts a failing verdict where the guard "
            "cannot start.",
            "",
            "| PR | base branch | the base's state | the guard on that base |",
            "| --- | --- | --- | --- |",
        ]
        for row in alive:
            lines.append(f"| [#{row['number']}]({row['url']}) {cell(row['title'])} | "
                         f"{cell(row['base'])} | {cell(row['detail'])} | {guard_cell(row)} |")
        lines.append("")
    if unknown:
        lines += [
            f"**{len(unknown)} on a branch this sweep cannot classify.** No pull request has ever "
            "had these branches as its head, so whether they are alive or dead is not established "
            "here. They are still not `master`, which is the only base that lands on `master`, and "
            "whether the guard can start on them is not established here either, for the same "
            "reason as the stack above.",
            "",
            "| PR | base branch | what is known | the guard on that base |",
            "| --- | --- | --- | --- |",
        ]
        for row in unknown:
            lines.append(f"| [#{row['number']}]({row['url']}) {cell(row['title'])} | "
                         f"{cell(row['base'])} | {cell(row['detail'])} | {guard_cell(row)} |")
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
    # A lookup that failed is its own verdict, and it is not a dead base: the run
    # goes red for it whatever the filter was asked for, because the answer this
    # sweep exists to give was not obtained.
    unread = [row for row in rows if row.get("lookup_failed")]
    for row in unread:
        print(f"FAIL: #{row['number']} on {row['base']}: the guard state could not be read "
              f"({row.get('guard_why') or row.get('detail')}), so this run cannot say whether "
              f"that base is guarded")
    rows = [row for row in rows if not row.get("lookup_failed")]
    if unread and not rows:
        print(f"\nFAIL: {len(unread)} pull request(s) could not be read; nothing was confirmed.")
        return 1
    for row in rows:
        print(f"#{row['number']} {row['title']!r} targets {row['base']} ({row['state']}: {row['detail']})")
        for line in problems(row["base"], row["state"], row["detail"], row["number"]):
            print(f"  {line}")
    print(f"\nFAIL: {len(rows) + len(unread)} finding(s): {len(rows)} open pull request(s) with a "
          f"base that is not {MASTER}, {len(unread)} that could not be read.")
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
    guard_file = ("on:\n"
                  "  pull_request_target:\n"
                  "    types: [opened]\n"
                  "jobs:\n"
                  "  base:\n"
                  "    name: PR base branch\n")
    encoded = base64.b64encode(guard_file.encode()).decode()
    verdict_cases = 0

    def guard_with(text):
        return {"content": base64.b64encode(text.encode()).decode()}

    class Fake:
        """A recorder standing in for the API, so the assertions are about calls made."""

        def __init__(self, pr=None, contents=None, runs=None, post_error=None,
                     patch_error=None, guard_run=None, guard_runs=None,
                     guard_error=None, run_base="w1-old", history_pages=None):
            self.calls = []
            self.guard_runs = guard_runs or []
            self.guard_error = guard_error
            self.run_base = run_base
            # {page number: runs} for the pagination case; page 1 is guard_runs.
            self.history_pages = history_pages or {}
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
            if "/actions/workflows/" in path and re.search(r"/runs\?per_page=\d+", path):
                if self.guard_error:
                    raise RuntimeError(self.guard_error)
                page = re.search(r"[&?]page=(\d+)", path)
                page = int(page.group(1)) if page else 1
                if page == 1:
                    return {"workflow_runs": self.guard_runs}
                return {"workflow_runs": self.history_pages.get(page, [])}
            if "/actions/runs/" in path:
                return {"pull_requests": [{"number": n, "base": {"ref": self.run_base}}
                                          for n in self.run_prs]}
            if "/pulls/" in path:
                return self.pr
            if "/contents/" in path:
                if isinstance(self.contents, dict) and "content" not in self.contents:
                    # {path suffix: text}: which copy of the guard is on the base, by
                    # name, so the two-path lookup can be tested instead of assumed.
                    for name, text in self.contents.items():
                        if path.split("?")[0].endswith(name):
                            return {"content": base64.b64encode(text.encode()).decode()}
                    raise urllib.error.HTTPError(path, 404, "Not Found", {}, None)
                if self.contents is None:
                    raise urllib.error.HTTPError(path, 404, "Not Found", {}, None)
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

        # A base that carries a guard that starts AND a guard that has reported on this
        # head: nothing to say. The second half is not decoration - it is the only
        # thing that may suppress the verdict.
        fake = Fake(contents={"content": encoded}, guard_run="success")
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if fake.posts() or fake.patches() or published or failed:
            failures += 1
            print(f"  SELF-TEST FAIL: touched a PR whose base carries a working guard: {fake.calls}")
        else:
            print("  self-test ok: nothing is published where the base carries a guard that starts")

        # Presence is not a report, and text is not a report either.
        for name, text in [
            ("a copy with no pull_request_target trigger",
             "on:\n  push:\njobs:\n  base:\n    name: PR base branch\n"),
            ("a copy with the job renamed",
             "on:\n  pull_request_target:\njobs:\n  base:\n    name: Something else\n"),
            ("a copy whose branches filter excludes the base",
             "on:\n  pull_request_target:\n    branches: [master, 'release/**']\n"
             "jobs:\n  base:\n    name: PR base branch\n"),
        ]:
            fake = Fake(contents=guard_with(text))
            published, withdrawn, failed = run(fake)
            verdict_cases += 1
            if len(fake.posts()) == 1 and published == 1 and failed == 0:
                print(f"  self-test ok: {name} gets a verdict")
            else:
                failures += 1
                print(f"  SELF-TEST FAIL {name}: {fake.calls}")

        # A branches filter that admits the base, and a quoted job name, both count.
        for name, text in [
            ("a branches filter that admits the base",
             "on:\n  pull_request_target:\n    branches: [master, 'w1-*']\n"
             "jobs:\n  base:\n    name: PR base branch\n"),
            ("a quoted job name",
             'on:\n  pull_request_target:\njobs:\n  base:\n    name: "PR base branch"\n'),
        ]:
            fake = Fake(contents=guard_with(text), guard_run="success")
            published, withdrawn, failed = run(fake)
            verdict_cases += 1
            if not fake.posts() and not published and failed == 0:
                print(f"  self-test ok: {name} is read as the guard running")
            else:
                failures += 1
                print(f"  SELF-TEST FAIL {name} (failed={failed}): {fake.calls}")

        # The same copy, with no guard run on this head: a verdict, and it says the
        # guard was never observed rather than that the file is missing.
        for name, kwargs, wanted in [
            ("a copy that reads correctly and never reported", {},
             "no guard run for a pull request based on"),
            ("a copy that reads correctly with only a startup_failure on record",
             {"guard_runs": [{"id": 5, "status": "completed", "conclusion": "startup_failure",
                              "pull_requests": [{"number": 71, "base": {"ref": "w1-old"}}]}]},
             "no guard run for a pull request based on"),
        ]:
            fake = Fake(contents={"content": encoded}, **kwargs)
            published, withdrawn, failed = run(fake)
            posts = fake.posts()
            verdict_cases += 1
            summary = posts[0][2]["output"]["summary"] if posts else ""
            if len(posts) == 1 and wanted in summary:
                print(f"  self-test ok: {name} gets a verdict, not a pass")
            else:
                failures += 1
                print(f"  SELF-TEST FAIL: {name} was treated as guarded: {summary[:200]!r}")

        # A run on record for the base proves the guard runs there - and it is still not
        # a report about THIS head. The verdict stands, and it says which of the two it
        # is: the guard runs here and did not judge this pull request.
        fake = Fake(contents={"content": encoded},
                    guard_runs=[{"id": 6, "status": "completed", "conclusion": "success",
                                 "pull_requests": [{"number": 71, "base": {"ref": "w1-old"}}]}])
        published, withdrawn, failed = run(fake)
        posts = fake.posts()
        verdict_cases += 1
        summary = posts[0][2]["output"]["summary"] if posts else ""
        if len(posts) == 1 and "did not judge this pull request" in summary:
            print("  self-test ok: a run for the base does not stand in for a report on this head")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: a base-level run was treated as a report on the head: "
                  f"{summary[:160]!r}")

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
        fake = Fake(contents={"content": encoded}, runs=current_key, guard_run="success")
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if len(fake.patches()) == 1 and not fake.posts():
            print("  self-test ok: a verdict is withdrawn once the guard reports on that head")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: {fake.calls}")

        # The base carries the guard but the guard has not reported: the verdict stays.
        fake = Fake(contents={"content": encoded}, runs=current_key)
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
                    contents={"content": encoded}, runs=stale, guard_run="success")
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
        shared_head = Fake(contents={"content": encoded},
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
        fake = Fake(contents=guard_with(
            "on:\n  pull_request_target:\n    branches-ignore: [w1-old]\n"
            "jobs:\n  base:\n    name: PR base branch\n"))
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if len(fake.posts()) == 1:
            print("  self-test ok: a base matched by branches-ignore gets a verdict")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: branches-ignore was {fake.calls}")

        # Ordered branch filters: the last match decides, so a later positive
        # pattern re-includes a branch an earlier negation excluded.
        ordered = guard_with(
            "on:\n  pull_request_target:\n"
            "    branches: [release/**, '!release/private/**', release/private/hotfix]\n"
            "jobs:\n  base:\n    name: PR base branch\n")
        fake = Fake(contents=ordered, guard_run="success", run_base="release/private/hotfix",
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

        # The guard has two homes, and the report has three states. A branch cut
        # before the rename carries the old file and will never be given the new
        # one; a branch cut after it carries the new one and never the old. Looking
        # for one name would have called one of those two kinds unguarded.
        working = "on:\n  pull_request_target:\njobs:\n  base:\n    name: PR base branch\n"
        stuck = "on:\n  push:\njobs:\n  base:\n    name: PR base branch\n"
        OLD = ".github/workflows/pr-base-guard.yml"
        NEW = ".github/workflows/pr-base-guard-target.yml"
        for name, contents, want_state, want_posts in [
            ("only the new path, and it starts", {NEW: working}, GUARD_RUNNING, 0),
            ("only the old path, and it starts", {OLD: working}, GUARD_RUNNING, 0),
            ("the old path stuck and the new one starting", {OLD: stuck, NEW: working},
             GUARD_RUNNING, 0),
            ("the old path stuck and no new path", {OLD: stuck}, GUARD_STUCK, 1),
            ("the new path stuck and no old path", {NEW: stuck}, GUARD_STUCK, 1),
            ("neither path", {}, GUARD_ABSENT, 1),
        ]:
            fake = Fake(contents=contents,
                        guard_run="success" if want_state == GUARD_RUNNING else None,
                        guard_runs=[{"id": 9, "status": "completed", "conclusion": "success",
                                     "pull_requests": [{"number": 71, "base": {"ref": "w1-old"}}]}]
                        if want_state == GUARD_RUNNING else None)
            state, path, why = (lambda: (None, None, None))()
            globals()["api"] = fake
            try:
                state, path, why = base_guard_status("o/r", "w1-old")
            finally:
                globals()["api"] = saved_api
            published, withdrawn, failed = run(fake)
            verdict_cases += 1
            got = (state, len(fake.posts()))
            if got == (want_state, want_posts):
                print(f"  self-test ok: {name} reads as {state}"
                      f"{' (' + str(path) + ')' if path else ''}")
            else:
                failures += 1
                print(f"  self-test FAIL: {name} read as {got}, wanted "
                      f"{(want_state, want_posts)} ({why})")

        # A report earned against another base is not a report on this one. Same pull
        # request, same head, retargeted: the master result must not stand in for the
        # older base, or the older base's fallback is suppressed by evidence about a
        # tree that is not about to merge.
        fake = Fake(contents=guard_with(working), guard_run="success", run_base=MASTER)
        published, withdrawn, failed = run(fake)
        verdict_cases += 1
        if len(fake.posts()) == 1:
            print("  self-test ok: a report earned against another base does not suppress this one")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: a report from another base suppressed the verdict: {fake.calls}")

        # An unreadable run history is not an empty one. 404 means the file is not
        # registered; anything else means we do not know, and not knowing is a red
        # run with its own sentence, never "never seen to run".
        fake = Fake(contents=guard_with(working), guard_error="502 Bad Gateway")
        globals()["api"] = fake
        try:
            state, path, why = base_guard_status("o/r", "w1-old")
        finally:
            globals()["api"] = saved_api
        verdict_cases += 1
        if state == GUARD_UNREAD and "502" in (why or ""):
            print("  self-test ok: a run history that could not be read is not 'never ran'")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: an unreadable history read as {state}: {why!r}")

        # The history is paginated: one page is not the record, so a qualifying run
        # on page 2 has to be found before anyone says it never ran.
        fake = Fake(contents=guard_with(working),
                    guard_runs=[{"id": 1, "status": "completed", "conclusion": "success",
                                 "pull_requests": [{"number": 90, "base": {"ref": "other"}}]}
                                ] * GUARD_HISTORY_PER_PAGE,
                    history_pages={2: [{"id": 12, "status": "completed", "conclusion": "success",
                                        "pull_requests": [{"number": 71,
                                                           "base": {"ref": "w1-old"}}]}]})
        globals()["api"] = fake
        try:
            state, path, why = base_guard_status("o/r", "w1-old")
        finally:
            globals()["api"] = saved_api
        verdict_cases += 1
        if state == GUARD_RUNNING and "run 12" in (why or ""):
            print("  self-test ok: a qualifying run on a later page is found")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: pagination stopped at the first page: {state} {why!r}")

        # A legacy copy on an older base cannot start once master carries the new
        # name: pull_request_target runs the default branch's file, not the base's.
        class LegacyOnlyBase(Fake):
            def __call__(self, path, method="GET", payload=None):
                if NEW in path and "ref=master" not in path:
                    self.calls.append((method, path, payload))
                    raise urllib.error.HTTPError(path, 404, "Not Found", {}, None)
                return super().__call__(path, method, payload)

        legacy = LegacyOnlyBase(contents={OLD: working, NEW: working},
                                guard_runs=[{"id": 9, "status": "completed",
                                             "conclusion": "success",
                                             "pull_requests": [{"number": 71,
                                                                "base": {"ref": "w1-old"}}]}])
        globals()["api"] = legacy
        try:
            state, path, why = base_guard_status("o/r", "w1-old")
        finally:
            globals()["api"] = saved_api
        verdict_cases += 1
        if state == GUARD_STUCK and "cannot start" in (why or ""):
            print("  self-test ok: a legacy copy on an older base cannot start after the rename")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: a legacy copy read as {state}: {why!r}")

        # A pull request that targets master is never given a fallback verdict: the
        # guard runs for these, so a missing report means it has not got there yet.
        fake = Fake(contents=guard_with(working),
                    pr={"state": "open", "base": {"ref": MASTER}, "head": {"sha": "a" * 40}})
        published, withdrawn, failed = run(fake, [dict(target[0], base=MASTER)])
        verdict_cases += 1
        if not fake.posts() and failed == 0:
            print("  self-test ok: no fallback verdict is published for a pull request to master")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: published a fallback verdict for master: {fake.calls}")

        # A lookup that failed must survive the filter. With --dead-only, a live base
        # whose guard state could not be read was dropped from the row list, and the
        # sweep printed OK and exited 0 - a permissions failure diagnosed as a clean
        # result, which is the exact class this whole morning has been about.
        class SweepFake(Fake):
            def __call__(self, path, method="GET", payload=None):
                if re.search(r"/pulls\?state=open", path):
                    self.calls.append((method, path, payload))
                    return [{"number": 71, "title": "t", "base": {"ref": "w1-old"},
                             "head": {"sha": "a" * 40}, "html_url": "u"}]
                if "/pulls?" in path and "head=" in path:
                    self.calls.append((method, path, payload))
                    return []
                return super().__call__(path, method, payload)

        sweep_fake = SweepFake(contents=guard_with(working), guard_error="502 Bad Gateway")
        globals()["api"] = sweep_fake
        try:
            kept = sweep_rows("o/r", dead_only=True)
        finally:
            globals()["api"] = saved_api
        verdict_cases += 1
        if len(kept) == 1 and kept[0]["lookup_failed"]:
            print("  self-test ok: --dead-only keeps a row whose guard state could not be read")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL: a failed lookup was filtered out of the sweep: {kept}")

        # The verdict says which of the three it found, not just "the guard cannot
        # start": a copy that is there and cannot start is a different problem from
        # no copy at all, and it is the one that looks fixed.
        for name, contents, wanted in [
            ("a stuck copy", {OLD: stuck}, "cannot start"),
            ("no copy", {}, "no copy of the guard at either"),
        ]:
            fake = Fake(contents=contents)
            published, withdrawn, failed = run(fake)
            posts = fake.posts()
            verdict_cases += 1
            summary = posts[0][2]["output"]["summary"] if posts else ""
            if len(posts) == 1 and wanted in summary:
                print(f"  self-test ok: the verdict names {name} for what it is")
            else:
                failures += 1
                print(f"  self-test FAIL: the verdict for {name} did not say {wanted!r}: {summary!r}")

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

    # The report has three guard states, not two. A base with no guard has never
    # been guarded; a base whose copy cannot start looks fixed and reports nothing.
    # Printing one as the other is the mistake this column exists to stop.
    body = render_markdown([
        {"number": 21, "title": "runs", "base": "w-a", "state": "alive", "detail": "d",
         "url": "u", "guard": GUARD_RUNNING, "guard_path": GUARD_WORKFLOW},
        {"number": 22, "title": "stuck", "base": "w-b", "state": "alive", "detail": "d",
         "url": "u", "guard": GUARD_STUCK, "guard_path": ".github/workflows/pr-base-guard.yml"},
        {"number": 23, "title": "absent", "base": "w-c", "state": "alive", "detail": "d",
         "url": "u", "guard": GUARD_ABSENT, "guard_path": None},
        {"number": 24, "title": "unread", "base": "w-d", "state": "unknown", "detail": "d",
         "url": "u", "guard": GUARD_UNREAD, "guard_path": None},
        {"number": 25, "title": "unobserved", "base": "w-e", "state": "alive", "detail": "d",
         "url": "u", "guard": GUARD_UNOBSERVED, "guard_path": GUARD_WORKFLOW},
    ])
    verdict_cases += 1
    wanted = ["which starts", "which cannot start", "no guard at either path",
              "never seen to run", "not read this run"]
    if all(w in body for w in wanted) and len(set(wanted)) == 5:
        print("  self-test ok: the report separates guard running, guard stuck, no guard and not read")
    else:
        failures += 1
        print(f"  self-test FAIL: the report collapsed the guard states: {body!r}")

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
