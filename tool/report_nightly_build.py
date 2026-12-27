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

The nightly gate race - fifty repeats of the merge gate's self-test, looking for a
case that goes red on some runs and green on others - reports here too, as
--kind gate-race, into an issue of its own. It is the same mechanism and a second
tracker, not a second reporter: the label is what tells the two apart, so neither
nightly can comment on or close the other's issue. Its issue names the failing
cases, because a red night that says "one of fifty runs failed" is a bisect handed
to whoever reads it.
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
# The gate race's tracker. A label of its own, for the same reason the APK nightly
# stopped sharing the dead-base sweep's: one nightly closing another's issue is a
# failure that reads as a fix.
GATE_RACE_LABEL = "nightly-gate-race"
GATE_RACE_TITLE = "Nightly gate race"
GATE_RACE_MARKER = "<!-- nightly-gate-race:tracker -->"
# An issue is a notice, not a log. Forty lines names every case a normal red night
# produces; past that the run is the place to look, and the count says how much is
# not shown.
MAX_CASE_LINES = 40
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


def is_tracker(issue, label=TRACKER_LABEL):
    """Is this issue this nightly's? The label, and nothing in the body."""
    return label in {(l.get("name") if isinstance(l, dict) else l)
                     for l in issue.get("labels") or []}


def body_for(conclusion, head, run_url, failing=()):
    # The APK nightly has no case list. A caller that passes one has wired the gate
    # race's tracker to the build's body, and the alternative to this refusal is a
    # report that silently drops the cases it was given.
    if failing:
        raise ValueError("the APK build reports no failing cases; that is the gate race's tracker")
    verdict = "passed" if conclusion == "success" else f"failed ({conclusion})"
    return (
        f"The nightly APK build {verdict} on `{head[:9]}`.\n\n"
        f"- run: {run_url}\n"
        f"- what it builds: customer, admin, driver and provider, both ABIs, signed\n\n"
        f"This is a check on the build, not a supply of the artifact that ships: "
        f"publishing still needs the owner's word and a build of master's tip.\n"
    )


def gate_race_body_for(conclusion, head, run_url, failing=()):
    """The race's issue body: what ran, and which cases failed.

    `failing` is the loop's own lines, one per failing case, each prefixed with the
    run it came from. An empty list on a red night is reported as the input being
    missing - never as a night on which nothing failed, which is the shape of every
    control this repository has had to fix.
    """
    # "failed (failure)" is what the APK body says, and it reads as a stutter in an issue title line.
    # A conclusion that is neither a pass nor a failure - cancelled, timed_out - is named, because
    # "failed" would claim the gate said something it never got to say.
    if conclusion == "success":
        verdict = "passed"
    elif conclusion == "failure":
        verdict = "failed"
    else:
        verdict = f"did not finish ({conclusion})"
    lines = [
        f"The nightly gate race {verdict} on `{head[:9]}`.",
        "",
        f"- run: {run_url}",
        "- what it runs: `tool/merge_gate.sh --self-test` fifty times, looking for a case that",
        "  goes red on some runs and green on others",
    ]
    if conclusion != "success":
        lines.append("")
        if failing:
            shown = failing[:MAX_CASE_LINES]
            lines.append("Failing on:")
            lines.extend(f"- `{line}`" if "`" not in line else f"- {line}" for line in shown)
            if len(failing) > len(shown):
                lines.append(f"- and {len(failing) - len(shown)} more, in the run's log")
        else:
            lines.append(
                "The loop was red and wrote no failing case, so this issue cannot say which run "
                "failed. That is the reporter's input missing, not a clean night - read the run "
                "before closing this.")
    lines += [
        "",
        "A closed issue means the last nightly was clean. The mutant sweep, which is the "
        "enforcement proof, still runs in the merge path on every gate-touching pull request and "
        "is not reported here.",
    ]
    return "\n".join(lines)


class Tracker:
    """One nightly's issue: how the issue is identified, and what its body says.

    Two nightlies, one mechanism. Everything that differs between them is a value
    here - a label, a title, a body builder - so a fix to the reporting logic is a
    fix for both, and a new nightly is a third entry rather than a third reporter.
    """

    def __init__(self, label, title, marker, body):
        self.label = label
        self.title = title
        self.marker = marker
        self.body = body


APK_TRACKER = Tracker(TRACKER_LABEL, OWN_TITLE, OWN_MARKER, body_for)
GATE_RACE_TRACKER = Tracker(GATE_RACE_LABEL, GATE_RACE_TITLE, GATE_RACE_MARKER, gate_race_body_for)


def conclusion_is_red(conclusion):
    """Anything that is not a pass is red, including a cancelled or timed-out run."""
    return conclusion != "success"


def night_conclusion(race_conclusion, job_status=""):
    """What to report for the night: the worse of the race step and the job it runs in.

    The race step's own outcome is not the whole job. The reporter's self-test is a step above the
    reporting step, and when it breaks the job goes red while `steps.race.outcome` is still
    'success' - so a report that reads only the race conclusion closes the tracking issue on a night
    that never ran properly, which is a green that measured less than it claimed in the one place
    anyone reads. A red job therefore wins over a green race step; it never softens a red race.
    """
    if race_conclusion == "success" and job_status and job_status != "success":
        return job_status
    return race_conclusion


def read_failing(path):
    """The race loop's lines, one per failing case. A missing file is an empty list.

    Empty is not "nothing failed": the caller reports it as missing input when the
    night was red, and the body says so in those words.
    """
    if not path or not os.path.exists(path):
        return []
    with open(path, encoding="utf-8", errors="replace") as fh:
        return [line.rstrip("\n") for line in fh if line.strip()]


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
        return None
    comments = api_fn(f"/repos/{repo}/issues/{issue['number']}/comments?per_page=100")
    if not isinstance(comments, list):
        return "the tracker's comments could not be read, so this success cannot say what it closes"
    times = [c.get("created_at") or "" for c in comments]
    newest = max(times) if times else ""
    if newest and newest > run_time:
        return f"a report at {newest} is newer than this run, which started at {run_time}"
    return None


def report(repo, conclusion, head, run_url, api_fn=api, author=TRACKER_AUTHOR, run_time=None,
           tracker=APK_TRACKER, failing=()):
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
    body = tracker.body(conclusion, head, run_url, failing)
    issues = open_issues(repo, api_fn, author)
    mine = [i for i in issues if is_tracker(i, tracker.label)]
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
            created = api_fn(f"/repos/{repo}/issues", "POST", {
                "title": tracker.title,
                "body": f"{tracker.marker}\n\n{body}",
                "labels": [tracker.label],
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
            return f"nothing to report: {tracker.title.lower()} passed and no issue is open"
    return "; ".join(done)


def self_test():
    failures = 0
    checked = 0

    class Fake:
        """Pages like the API does, so a case can put the tracker on a later page."""

        def __init__(self, issues, page_size=100):
            self.issues = issues
            self.page_size = page_size
            self.calls = []
            self.comments = {}

        def __call__(self, path, method="GET", payload=None):
            self.calls.append((method, path, payload))
            if path.startswith("/repos/o/r/issues?state=all"):
                page = int(path.rsplit("page=", 1)[1])
                start = (page - 1) * self.page_size
                return self.issues[start:start + self.page_size]
            if method == "GET" and "/comments?per_page=100" in path:
                number = int(path.split("/issues/")[1].split("/")[0])
                return self.comments.get(number, [])
            if method == "POST" and path.endswith("/issues"):
                return {"number": 900}
            return {}

        def posts(self):
            return [c for c in self.calls if c[0] == "POST"]

        def patches(self):
            return [c for c in self.calls if c[0] == "PATCH"]

    def case(name, issues, conclusion, want_posts, want_patches, want_text,
             tracker=APK_TRACKER, failing=()):
        nonlocal failures, checked
        checked += 1
        fake = Fake(issues)
        got = report("o/r", conclusion, "a" * 40, "https://example/run", api_fn=fake,
                     tracker=tracker, failing=failing)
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
    checked += 1
    if created and created[0][2].get("labels") == [TRACKER_LABEL]:
        print("  self-test ok: the created issue carries the tracker label")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL the created issue carries the label: {created}")
    case("a failure comments on the open tracker", [open_tracker], "failure", 1, 0, "commented on #40")
    case("a failure reopens a closed tracker rather than opening a second",
         [closed_tracker], "failure", 1, 1, "reopened #41")
    case("a pass closes the open tracker", [open_tracker], "success", 1, 1, "closed #40")
    # Ordering: an older success must not close a newer failure's tracker.
    fake = Fake([open_tracker])
    fake.comments = {40: [{"created_at": "2026-12-06T04:00:00Z"}]}
    got = report("o/r", "success", "a" * 40, "https://example/run", api_fn=fake,
                 run_time="2026-12-06T03:00:00Z")
    checked += 1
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
    checked += 1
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
    # Pagination: the tracker on a later page is still found.
    filler = [issue(100 + n, "closed", "nothing here") for n in range(100)]
    fake = Fake(filler + [open_tracker])
    got = report("o/r", "failure", "a" * 40, "https://example/run", api_fn=fake)
    checked += 1
    if "sweep" not in got and "#40" in got:
        print("  self-test ok: a tracker past the first page is found")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL a tracker past the first page is found: {got!r}")

    # The scan refuses to guess rather than stopping early at a ceiling.
    checked += 1
    try:
        report("o/r", "failure", "a" * 40, "https://example/run",
               api_fn=lambda path, method="GET", payload=None: [{}] * 100)
    except RuntimeError as err:
        print(f"  self-test ok: a scan with no end refuses to guess ({str(err)[:40]}...)")
    else:
        failures += 1
        print("  SELF-TEST FAIL a scan with no end refused to guess")

    # The gate race. Its own label, its own body, and the one thing it adds: which
    # cases failed. Every case here is about the two trackers not touching each other
    # and about a red night that cannot name a case not reading as a clean one.
    race_tracked = [{"name": GATE_RACE_LABEL}]
    open_race = issue(60, "open", f"{GATE_RACE_MARKER}\nbody", labels=race_tracked)
    race_lines = ["run 7 of 50: FAIL zq the alias spelling and its own lane are one lane (exit 2)",
                  "run 7 of 50: self-test: 208 passed, 1 failed"]

    fake = case("a red gate race opens its own issue", [], "failure", 1, 0, "opened #900",
                tracker=GATE_RACE_TRACKER, failing=race_lines)
    created = [c for c in fake.posts() if c[1].endswith("/issues")]
    body = created[0][2]["body"] if created else ""
    checked += 1
    if (created and created[0][2].get("labels") == [GATE_RACE_LABEL]
            and created[0][2].get("title") == GATE_RACE_TITLE
            and "run 7 of 50: FAIL zq" in body):
        print("  self-test ok: the race issue carries its own label and names the failing case")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL the race issue's label, title or body: {created}")
    case("a red gate race does not comment on the APK build's issue", [open_tracker],
         "failure", 1, 0, "opened #900", tracker=GATE_RACE_TRACKER, failing=race_lines)
    fake = case("a red gate race with no case list still opens its issue", [], "failure", 1, 0,
                "opened #900", tracker=GATE_RACE_TRACKER)
    body = [c for c in fake.posts() if c[1].endswith("/issues")][0][2]["body"]
    checked += 1
    if "cannot say which run failed" in body:
        print("  self-test ok: a red night with no case list says the input was missing")
    else:
        failures += 1
        print(f"  SELF-TEST FAIL a red night with no case list did not say so: {body[:160]!r}")
    case("a green gate race closes its own issue", [open_race], "success", 1, 1, "closed #60",
         tracker=GATE_RACE_TRACKER)
    case("a green gate race does not close the APK build's issue", [open_tracker], "success",
         0, 0, "nothing to report", tracker=GATE_RACE_TRACKER)
    # The APK body refuses a case list rather than dropping it on the floor.
    checked += 1
    try:
        body_for("failure", "a" * 40, "https://example/run", race_lines)
    except ValueError:
        print("  self-test ok: the APK body refuses a case list instead of dropping it")
    else:
        failures += 1
        print("  SELF-TEST FAIL the APK body accepted a case list")

    # The night is the whole job, not the race step: the reporter's own self-test can red the job
    # while the race step still says success, and that night must not be reported as a pass.
    for race, job, want, why in (
            ("success", "failure", "failure", "a red job with a green race step is reported red"),
            ("success", "", "success", "no job status given leaves the race step's answer alone"),
            ("failure", "success", "failure", "a red race is never softened by a green job"),
            ("failure", "cancelled", "failure", "a red race stays red whatever the job says"),
            ("success", "cancelled", "cancelled", "a cancelled job is named, not called a pass"),
    ):
        checked += 1
        got = night_conclusion(race, job)
        if got == want:
            print(f"  self-test ok: {why}")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL {why}: got {got!r}, wanted {want!r}")

    total = checked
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
    kind = args.get("kind") or "apk"
    trackers = {"apk": APK_TRACKER, "gate-race": GATE_RACE_TRACKER}
    if kind not in trackers:
        print(f"--kind {kind!r} is not one of {', '.join(sorted(trackers))}", file=sys.stderr)
        return 2
    tracker = trackers[kind]
    failing = read_failing(args.get("failing_file"))
    # --job-status is the job's own status, which the workflow passes from `job.status`. Absent, the
    # race step's conclusion stands alone, which is what every existing caller gets.
    conclusion = night_conclusion(args["conclusion"], args.get("job_status") or "")
    if conclusion != args["conclusion"]:
        print(f"the race step said {args['conclusion']!r} and the job is {args['job_status']!r}, "
              f"so the night is reported {conclusion!r}", file=sys.stderr)
    if conclusion_is_red(conclusion) and tracker is GATE_RACE_TRACKER and not failing:
        # Not a refusal - the issue still has to be opened. The body says the input was
        # missing, and this line puts the same thing in the step's own output.
        print("no failing case was written, so the issue will say the input was missing",
              file=sys.stderr)
    print(report(args["repo"], conclusion, args["head"], args["run_url"],
                 run_time=args.get("run_time"), tracker=tracker, failing=failing))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
