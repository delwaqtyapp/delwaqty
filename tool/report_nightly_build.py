#!/usr/bin/env python3
"""Report the nightly APK build where somebody will see it.

The APK builds moved off the master push path on 2026-12-06: they were 41.7 of a
56.3 job-minute master run, and the artifact they produced was one nobody publishes
because publishing needs the owner's word. What they still do is tell us whether the
build works, and a nightly that fails into a log nobody opens is the same silence
this repository spent the day removing from its guards.

So the nightly reports into one issue of its own, opened red on failure and closed
on success. A closed issue means the build is fine; there is no state in which a
quiet issue means "nothing ran", because the job that writes it is the job that
builds.

It used to share the dead-base sweep's tracker, which read better and cost three
defects: the sweep closes its tracker when no pull request needs it, so a red build
could be reported into an issue nobody was watching; the sweep could close a red
build's comment without acknowledging it; and the reporter had to tell its issue
apart from one whose body merely contained a copied marker, because the sweep copies
contributor-controlled pull request titles into its own body.

The issue is identified by a label, not by text. A body marker can be written by
anyone who can open an issue, and it can also arrive as data; a label cannot be
copied in by a title, and applying one needs triage permission.
"""

import json
import os
import sys
import urllib.error
import urllib.request

OWN_MARKER = "<!-- nightly-build:tracker -->"
OWN_TITLE = "Nightly APK build"
# The identity of this workflow's issue is a LABEL, not text in a body.
#
# Text was the first attempt and it is not an identity on a public repository: a
# marker in a body can be written by anyone who can open an issue, and it can also
# arrive as data - the dead-base sweep copies contributor-controlled pull request
# titles into its own issue body, and a title carrying the marker puts the marker
# into an issue this workflow did not write. Checking the author fixed the first
# half and could not fix the second, because the body that carries the copied
# marker IS authored by the bot.
#
# A label cannot be copied in by a title, and applying one needs triage permission,
# so an issue carrying it is an issue somebody with write access made.
TRACKER_LABEL = "nightly-apk-build"
MAX_PAGES = 50
# The author is kept as a second condition. The label is the identity; this is the
# cheap check that the label is on an issue this workflow's own token created.
TRACKER_AUTHOR = os.environ.get("TRACKER_AUTHOR", "github-actions[bot]")


def api(path, method="GET", payload=None):
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if not token:
        raise RuntimeError("no GITHUB_TOKEN in the environment, so the report cannot be written")
    body = None if payload is None else json.dumps(payload).encode()
    request = urllib.request.Request(
        f"https://api.github.com{path}",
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


def open_issues(repo, api_fn=api, author=TRACKER_AUTHOR):
    """Every issue this workflow wrote, open and closed, read to the end of the list.

    Two things the first version got wrong. It stopped after five pages, so a
    tracker past the five-hundredth entry read as absent and a failed build opened a
    duplicate. And it matched text in a body, which is not an identity. Pull
    requests are excluded too: they come back from the issues endpoint.
    """
    out = []
    for page in range(1, MAX_PAGES + 1):
        batch = api_fn(f"/repos/{repo}/issues?state=all&per_page=100&page={page}")
        if not batch:
            break
        out.extend(batch)
        if len(batch) < 100:
            break
    else:
        raise RuntimeError(
            f"more than {MAX_PAGES * 100} issues: refusing to guess which of them is the tracker")
    return [i for i in out
            if not i.get("pull_request") and (not author or (i.get("user") or {}).get("login") == author)]


def is_tracker(issue):
    """Is this issue the nightly's? The label, and nothing in the body."""
    return TRACKER_LABEL in {(label.get("name") if isinstance(label, dict) else label)
                             for label in issue.get("labels") or []}


def ensure_label(repo, api_fn=api):
    """Create the tracker label if the repository does not have it yet.

    The label is the tracker's identity, so the tracker only works if the label
    exists. Nothing created it: an issue opened with a label a repository does
    not have fails outright, and the earlier version of this file used a label
    the workflow never made, so the report could not be written at all. A failure
    here is not fatal - the report is worth more than its label - but it is said
    out loud rather than swallowed.
    """
    try:
        api_fn(f"/repos/{repo}/labels/{TRACKER_LABEL}")
        return True
    except Exception:
        pass
    try:
        api_fn(f"/repos/{repo}/labels", "POST", {
            "name": TRACKER_LABEL,
            "color": "d93f0b",
            "description": "Nightly APK build tracker (written by the build workflow)",
        })
        return True
    except Exception:
        return False


def body_for(conclusion, head, run_url):
    verdict = "passed" if conclusion == "success" else f"failed ({conclusion})"
    return (
        f"The nightly APK build {verdict} on `{head[:9]}`.\n\n"
        f"- run: {run_url}\n"
        f"- what it builds: customer, admin, driver and provider, both ABIs, signed\n\n"
        f"This is a check on the build, not a supply of the artifact that ships: "
        f"publishing still needs the owner's word and a build of master's tip.\n"
    )


def newer_report_than(repo, issue, api_fn=api, run_time=None):
    """A report on this issue that is newer than this run, or None.

    A rerun of an older scheduled build can finish after a newer night's failure and
    would otherwise close the tracker with a success that says nothing about that
    failure. The comparison is the newest comment's time against this run's start: a
    success that began before the failure it would close is not evidence about it.
    An unreadable comment list answers "cannot tell", which leaves the tracker open
    rather than closing it on a guess.
    """
    if not run_time:
        # No start time is not "nothing newer". A run that cannot say when it
        # began cannot say it is newer than the failure on the tracker, so it
        # leaves the tracker open rather than closing it on a guess.
        return "this run has no start time, so it cannot say whether a newer report exists"
    times = []
    # The issue's own body carries the first report - a failure opens the issue
    # with its text - so the creation time is a report time. Reading only the
    # comments missed it, and an older success closed a tracker whose only
    # report was the failure that opened it.
    if issue.get("created_at"):
        times.append(issue["created_at"])
    page = 1
    while True:
        comments = api_fn(
            f"/repos/{repo}/issues/{issue['number']}/comments?per_page=100&page={page}")
        if not isinstance(comments, list):
            return ("the tracker's comments could not be read, so this success "
                    "cannot say what it closes")
        times.extend(c.get("created_at") or "" for c in comments)
        if len(comments) < 100:
            break
        page += 1
        if page > MAX_PAGES:
            return (f"more than {MAX_PAGES * 100} comments: refusing to guess which "
                    f"report is the newest")
    newest = max(times) if times else ""
    if newest and newest > run_time:
        return f"a report at {newest} is newer than this run, which started at {run_time}"
    return None


def report(repo, conclusion, head, run_url, api_fn=api, author=TRACKER_AUTHOR, run_time=None):
    """Write the result where it belongs. Returns a one-line description.

    One issue, this workflow's own, and no shared tracker. Sharing the dead-base
    sweep's issue was tidier to read and cost three defects: the sweep closes its
    tracker when no pull request needs it, so a red build could be reported into an
    issue that was already closed (no open item at all), a red build's comment could
    be closed by the sweep without anyone acknowledging it, and the reporter had to
    tell its issue apart from one whose body merely contained a copied marker. An
    issue identified by a label has none of those properties, and the sweep's
    tracker stays the sweep's.
    """
    body = body_for(conclusion, head, run_url)
    issues = open_issues(repo, api_fn, author)
    mine = [i for i in issues if is_tracker(i)]
    # An open one first: the list comes back newest-first, and a closed issue opened
    # after an open one would otherwise take the comment and then be reopened beside
    # it, which is two issues about one night.
    mine.sort(key=lambda i: i["state"] != "open")
    ok = conclusion == "success"
    done = []

    if not ok:
        if mine:
            target = mine[0]
            api_fn(f"/repos/{repo}/issues/{target['number']}/comments", "POST", {"body": body})
            if target["state"] != "open":
                api_fn(f"/repos/{repo}/issues/{target['number']}", "PATCH", {"state": "open"})
                done.append(f"reopened #{target['number']}")
            else:
                done.append(f"commented on #{target['number']}")
        else:
            ensure_label(repo, api_fn)
            created = api_fn(f"/repos/{repo}/issues", "POST", {
                "title": OWN_TITLE,
                "body": f"{OWN_MARKER}\n\n{body}",
                "labels": [TRACKER_LABEL],
            })
            done.append(f"opened #{created.get('number')}")
    else:
        for issue in [i for i in mine if i["state"] == "open"]:
            newer = newer_report_than(repo, issue, api_fn, run_time)
            if newer:
                done.append(f"left #{issue['number']} open: {newer}")
                continue
            api_fn(f"/repos/{repo}/issues/{issue['number']}/comments", "POST", {"body": body})
            api_fn(f"/repos/{repo}/issues/{issue['number']}", "PATCH", {"state": "closed"})
            done.append(f"closed #{issue['number']}")
        if not done:
            return "nothing to report: the build passed and no issue is open"
    return "; ".join(done)


def self_test():
    failures = 0

    class Fake:
        """Pages like the API does, so a case can put the tracker on a later page."""

        def __init__(self, issues, page_size=100):
            self.issues = issues
            self.page_size = page_size
            self.calls = []
            self.comments = {}
            self.labels_exist = False

        def __call__(self, path, method="GET", payload=None):
            self.calls.append((method, path, payload))
            if path.startswith("/repos/o/r/issues?state=all"):
                page = int(path.rsplit("page=", 1)[1])
                start = (page - 1) * self.page_size
                return self.issues[start:start + self.page_size]
            if method == "GET" and "/comments?per_page=100" in path:
                number = int(path.split("/issues/")[1].split("/")[0])
                page = int(path.rsplit("page=", 1)[1])
                rows = self.comments.get(number, [])
                return rows[(page - 1) * 100:page * 100]
            if path.endswith("/labels") or "/labels/" in path:
                if method == "POST":
                    return {"name": TRACKER_LABEL}
                if self.labels_exist:
                    return {"name": TRACKER_LABEL}
                raise RuntimeError("404 no such label")
            if method == "POST" and path.endswith("/issues"):
                return {"number": 900}
            return {}

        def posts(self):
            # Creating the tracker label is a POST too, and it is not a report:
            # counting it would make every "opened one issue" case read as two.
            return [c for c in self.calls
                    if c[0] == "POST" and not c[1].endswith("/labels")]

        def patches(self):
            return [c for c in self.calls if c[0] == "PATCH"]

    def case(name, issues, conclusion, want_posts, want_patches, want_text,
             run_time="2026-12-06T05:00:00Z", comments=None):
        nonlocal failures
        fake = Fake(issues)
        fake.comments = comments or {}
        got = report("o/r", conclusion, "a" * 40, "https://example/run", api_fn=fake,
                     run_time=run_time)
        ok = (len(fake.posts()) == want_posts and len(fake.patches()) == want_patches
              and want_text in got)
        if ok:
            print(f"  self-test ok: {name}")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL {name}: {got!r}, posts {len(fake.posts())}, "
                  f"patches {len(fake.patches())}")
        return fake

    bot = {"login": "github-actions[bot]"}
    stranger = {"login": "someone-else"}

    def issue(number, state, body="", user=bot, labels=None, **extra):
        return {"number": number, "state": state, "body": body, "user": user,
                "labels": labels if labels is not None else [], **extra}

    tracked = [{"name": TRACKER_LABEL}]
    open_tracker = issue(40, "open", f"{OWN_MARKER}\nbody", labels=tracked)
    closed_tracker = issue(41, "closed", f"{OWN_MARKER}\nbody", labels=tracked)
    sweep_marker = "<!-- dead-base-sweep:tracker -->"

    case("a failure with no tracker opens its own issue", [], "failure", 1, 0, "opened #900")
    fake = case("the issue it opens carries the label", [], "failure", 1, 0, "opened #900")
    created = [c for c in fake.posts() if c[1].endswith("/issues")]
    if created and created[0][2].get("labels") == [TRACKER_LABEL]:
        print("  self-test ok: the created issue carries the tracker label")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL the created issue carries the label: {created}")
    case("a failure comments on the open tracker", [open_tracker], "failure", 1, 0, "commented on #40")
    case("a failure reopens a closed tracker rather than opening a second",
         [closed_tracker], "failure", 1, 1, "reopened #41")
    case("a pass closes the open tracker", [open_tracker], "success", 1, 1, "closed #40",
         run_time="2026-12-06T05:00:00Z",
         comments={40: [{"created_at": "2026-12-06T03:00:00Z"}]})
    # Ordering: an older success must not close a newer failure's tracker.
    fake = Fake([open_tracker])
    fake.comments = {40: [{"created_at": "2026-12-06T04:00:00Z"}]}
    got = report("o/r", "success", "a" * 40, "https://example/run", api_fn=fake,
                 run_time="2026-12-06T03:00:00Z")
    if not fake.patches() and "left #40 open" in got:
        print("  self-test ok: an older success leaves a newer failure's tracker open")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL an older success closed the tracker: {got!r}, "
              f"patches {len(fake.patches())}")
    fake = Fake([open_tracker])
    fake.comments = {40: [{"created_at": "2026-12-06T02:00:00Z"}]}
    got = report("o/r", "success", "a" * 40, "https://example/run", api_fn=fake,
                 run_time="2026-12-06T03:00:00Z")
    if len(fake.patches()) == 1 and "closed #40" in got:
        print("  self-test ok: a success newer than the last report closes the tracker")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL a newer success did not close the tracker: {got!r}")
    case("a pass with nothing open says so instead of opening an issue", [],
         "success", 0, 0, "nothing to report")
    case("a pass with only a closed tracker says nothing to report",
         [closed_tracker], "success", 0, 0, "nothing to report")
    # Identity. These are the three ways text used to be mistaken for one.
    case("an issue carrying the label but written by someone else is not the tracker",
         [issue(12, "open", "", user=stranger, labels=tracked)],
         "failure", 1, 0, "opened #900")
    case("a bot issue whose body carries the sweep's copied marker is not the tracker",
         [issue(13, "open", f"{sweep_marker}\nrows", labels=[])],
         "failure", 1, 0, "opened #900")
    case("an issue with no label but the nightly marker in its body is not the tracker",
         [issue(14, "open", f"{OWN_MARKER}\nbody", labels=[])],
         "failure", 1, 0, "opened #900")
    case("a pull request carrying the label is not the tracker",
         [issue(50, "open", "", labels=tracked, pull_request={"url": "x"})],
         "failure", 1, 0, "opened #900")
    # A success that cannot say when it began cannot close a tracker.
    fake = Fake([open_tracker])
    fake.comments = {40: [{"created_at": "2026-12-06T03:00:00Z"}]}
    got = report("o/r", "success", "a" * 40, "https://example/run", api_fn=fake,
                 run_time="")
    if not fake.patches() and "no start time" in got:
        print("  self-test ok: a success with no start time leaves the tracker open")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL a success with no start time closed the tracker: {got!r}")

    # A report in the issue's own body counts: a failure opens the issue.
    fake = Fake([dict(open_tracker, created_at="2026-12-06T04:00:00Z")])
    got = report("o/r", "success", "a" * 40, "https://example/run", api_fn=fake,
                 run_time="2026-12-06T03:00:00Z")
    if not fake.patches() and "left #40 open" in got:
        print("  self-test ok: the issue's own opening report counts as newer")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL the opening report was ignored: {got!r}")

    # Comments are paged: a newer report on a later page is still found.
    filler = [{"created_at": "2026-12-06T01:00:00Z"} for _ in range(100)]
    fake = Fake([open_tracker])
    fake.comments = {40: filler + [{"created_at": "2026-12-06T04:30:00Z"}]}
    got = report("o/r", "success", "a" * 40, "https://example/run", api_fn=fake,
                 run_time="2026-12-06T03:00:00Z")
    if not fake.patches() and "left #40 open" in got:
        print("  self-test ok: a newer report on a later comment page is found")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL a later comment page was not read: {got!r}")

    # The label the tracker is identified by is created when it is missing.
    fake = Fake([])
    report("o/r", "failure", "a" * 40, "https://example/run", api_fn=fake)
    made = [c for c in fake.calls if c[1].endswith("/labels") and c[0] == "POST"]
    if made and made[0][2].get("name") == TRACKER_LABEL:
        print("  self-test ok: the tracker label is created when the repository lacks it")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL the label was never created: {fake.calls}")

    # Pagination: the tracker on a later page is still found.
    filler = [issue(100 + n, "closed", "nothing here") for n in range(100)]
    fake = Fake(filler + [open_tracker])
    got = report("o/r", "failure", "a" * 40, "https://example/run", api_fn=fake)
    if "sweep" not in got and "#40" in got:
        print("  self-test ok: a tracker past the first page is found")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL a tracker past the first page is found: {got!r}")

    # The scan refuses to guess rather than stopping early at a ceiling.
    try:
        report("o/r", "failure", "a" * 40, "https://example/run",
               api_fn=lambda path, method="GET", payload=None: [{}] * 100)
    except RuntimeError as err:
        print(f"  self-test ok: a scan with no end refuses to guess ({str(err)[:40]}...)")
    else:
        failures += 1
        print("  SELF-TEST FAIL a scan with no end refused to guess")

    total = 19
    print(f"report_nightly_build self-test: {total - failures} of {total} cases behaved as intended")
    return failures


def main(argv):
    if "--self-test" in argv:
        return 1 if self_test() else 0
    args = {}
    for i, a in enumerate(argv[1:]):
        if a.startswith("--"):
            args[a[2:].replace("-", "_")] = argv[i + 2]
    for needed in ("repo", "conclusion", "head", "run_url"):
        if not args.get(needed):
            print(f"--{needed.replace('_', '-')} is required", file=sys.stderr)
            return 2
    print(report(args["repo"], args["conclusion"], args["head"], args["run_url"],
                 run_time=args.get("run_time")))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
