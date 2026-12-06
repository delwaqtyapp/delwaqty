#!/usr/bin/env python3
"""Report the nightly APK build where somebody will see it.

The APK builds moved off the master push path on 2026-12-06: they were 41.7 of a
56.3 job-minute master run, and the artifact they produced was one nobody publishes
because publishing needs the owner's word. What they still do is tell us whether the
build works, and a nightly that fails into a log nobody opens is the same silence
this repository spent the day removing from its guards.

So the nightly reports:

  * into the dead-base sweep's tracker when that tracker exists - one place for
    "something in this repository is not what it looks like", rather than a second
    issue that nobody reads either;
  * otherwise into its own issue, carrying its own marker, opened red on failure and
    closed on success. A closed issue means the build is fine; there is no state in
    which a quiet tracker means "nothing ran", because the job that writes it is the
    job that builds.

The markers are how each side recognises its own issue, and they are matched on the
body rather than the title: a title gets edited, a marker does not.
"""

import json
import os
import sys
import urllib.error
import urllib.request

SWEEP_MARKER = "<!-- dead-base-sweep:tracker -->"
OWN_MARKER = "<!-- nightly-build:tracker -->"
OWN_TITLE = "Nightly APK build"
# How many pages the scan will read before it refuses to guess. It is a ceiling on
# runaway, not a result limit: reaching it fails the step, because a scan that
# cannot see the end of the list cannot say the tracker is absent.
MAX_PAGES = 50
# The marker is a string in a public issue body, so anyone can write one. What
# makes an issue this workflow's is who wrote it: the workflow token. A stranger's
# issue carrying the marker is somebody else's, and commenting into it would send
# the nightly's reports to its author instead of to the maintainers.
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
    duplicate. And it matched the marker without looking at the author, on a public
    repository, where anyone can open an issue carrying it and receive the nightly's
    reports. Pull requests are excluded too: they come back from the issues endpoint
    and a body is a body.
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


def body_for(conclusion, head, run_url):
    verdict = "passed" if conclusion == "success" else f"failed ({conclusion})"
    return (
        f"The nightly APK build {verdict} on `{head[:9]}`.\n\n"
        f"- run: {run_url}\n"
        f"- what it builds: customer, admin, driver and provider, both ABIs, signed\n\n"
        f"This is a check on the build, not a supply of the artifact that ships: "
        f"publishing still needs the owner's word and a build of master's tip.\n"
    )


def report(repo, conclusion, head, run_url, api_fn=api, author=TRACKER_AUTHOR):
    """Write the result where it belongs. Returns a one-line description."""
    body = body_for(conclusion, head, run_url)
    issues = open_issues(repo, api_fn, author)
    ok = conclusion == "success"
    sweep = [i for i in issues if SWEEP_MARKER in (i.get("body") or "")]
    mine = [i for i in issues if OWN_MARKER in (i.get("body") or "")]
    # An open one first: the list comes back newest-first, and a closed issue opened
    # after an open one would otherwise take the comment and then be reopened beside
    # it, which is two issues about one night.
    mine.sort(key=lambda i: i["state"] != "open")

    # A sweep tracker that is closed is not a place anyone reads, and the sweep
    # closes it again on its next run when no pull request needs it. Commenting the
    # failure into it and stopping left a red build with no open item at all, which
    # is the one outcome this job exists to prevent. Only an open tracker takes the
    # comment; otherwise the failure gets an issue of its own.
    sweep_open = [i for i in sweep if i["state"] == "open"]
    done = []

    if not ok:
        if sweep_open:
            target = sweep_open[0]
            api_fn(f"/repos/{repo}/issues/{target['number']}/comments", "POST", {"body": body})
            done.append(f"commented on the sweep tracker #{target['number']}")
        elif mine:
            target = mine[0]
            api_fn(f"/repos/{repo}/issues/{target['number']}/comments", "POST", {"body": body})
            if target["state"] != "open":
                api_fn(f"/repos/{repo}/issues/{target['number']}", "PATCH", {"state": "open"})
                done.append(f"reopened #{target['number']}")
            else:
                done.append(f"commented on #{target['number']}")
        else:
            created = api_fn(f"/repos/{repo}/issues", "POST", {
                "title": OWN_TITLE,
                "body": f"{OWN_MARKER}\n\n{body}",
            })
            done.append(f"opened #{created.get('number')}")
    elif sweep_open:
        # A pass goes in too, so the tracker shows the night ran rather than leaving
        # a silence that could be either.
        target = sweep_open[0]
        api_fn(f"/repos/{repo}/issues/{target['number']}/comments", "POST", {"body": body})
        done.append(f"commented on the sweep tracker #{target['number']}")

    # A recovered build resolves what was open about it, wherever this result was
    # posted. Left to the branch that comments, a pass that went into the sweep
    # tracker returned with the build's own red issue still open - the same night
    # reported twice, in opposite directions.
    if ok:
        for issue in [i for i in mine if i["state"] == "open"]:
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

        def __call__(self, path, method="GET", payload=None):
            self.calls.append((method, path, payload))
            if path.startswith("/repos/o/r/issues?state=all"):
                page = int(path.rsplit("page=", 1)[1])
                start = (page - 1) * self.page_size
                return self.issues[start:start + self.page_size]
            if method == "POST" and path.endswith("/issues"):
                return {"number": 900}
            return {}

        def posts(self):
            return [c for c in self.calls if c[0] == "POST"]

        def patches(self):
            return [c for c in self.calls if c[0] == "PATCH"]

        def bodies(self):
            return [c[2].get("body", "") for c in self.posts()]

    def case(name, issues, conclusion, want_posts, want_patches, want_text, page_size=100):
        nonlocal failures
        fake = Fake(issues, page_size=page_size)
        got = report("o/r", conclusion, "a" * 40, "https://example/run", api_fn=fake)
        ok = (len(fake.posts()) == want_posts and len(fake.patches()) == want_patches
              and want_text in got)
        if ok:
            print(f"  self-test ok: {name}")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL {name}: {got!r}, posts {len(fake.posts())}, "
                  f"patches {len(fake.patches())}")

    bot = {"login": "github-actions[bot]"}
    stranger = {"login": "someone-else"}

    def issue(number, state, body, user=bot, **extra):
        return {"number": number, "state": state, "body": body, "user": user, **extra}

    sweep_open = issue(12, "open", f"{SWEEP_MARKER}\nrows")
    sweep_closed = issue(13, "closed", f"{SWEEP_MARKER}\nrows")
    own_open = issue(40, "open", f"{OWN_MARKER}\nbody")
    own_closed = issue(41, "closed", f"{OWN_MARKER}\nbody")

    case("a failure goes to the open sweep tracker", [sweep_open],
         "failure", 1, 0, "sweep tracker #12")
    case("a pass also goes there, so the tracker shows the night ran", [sweep_open],
         "success", 1, 0, "sweep tracker #12")
    case("a failure with no tracker opens its own issue", [], "failure", 1, 0, "opened #900")
    case("a pass with nothing open says so instead of opening an issue", [],
         "success", 0, 0, "nothing to report")
    case("a pass closes the open issue it reported into before", [own_open],
         "success", 1, 1, "closed #40")
    case("a failure reopens a closed issue rather than opening a second", [own_closed],
         "failure", 1, 1, "reopened #41")
    case("a failure comments on the open issue", [own_open], "failure", 1, 0, "commented on #40")
    # The one this round added: a closed sweep tracker is not a place anyone reads.
    case("a failure with only a closed sweep tracker opens its own issue", [sweep_closed],
         "failure", 1, 0, "opened #900")
    case("and does not comment into the closed tracker", [sweep_closed],
         "failure", 1, 0, "opened #900")
    # A recovered build resolves its own red issue even when the comment goes to the
    # sweep tracker.
    case("a pass closes its own open issue and comments the sweep tracker",
         [sweep_open, own_open], "success", 2, 1, "closed #40")
    # Ownership: the marker is public text, the author is not.
    case("a stranger's sweep marker is not the tracker", [issue(12, "open", f"{SWEEP_MARKER}", user=stranger)],
         "failure", 1, 0, "opened #900")
    case("a pull request carrying the marker is not the tracker",
         [issue(50, "open", f"{SWEEP_MARKER}", pull_request={"url": "x"})],
         "failure", 1, 0, "opened #900")
    # Pagination: the tracker on a later page is still found.
    # A full first page is what makes the scan ask for a second one.
    filler = [issue(100 + n, "closed", "nothing here") for n in range(100)]
    case("a tracker past the first page is found", filler + [sweep_open],
         "failure", 1, 0, "sweep tracker #12")

    # The scan refuses to guess rather than stopping early at a ceiling.
    fake = Fake([issue(100 + n, "closed", "nothing here") for n in range(6)], page_size=100)
    fake.page_size = 100
    try:
        report("o/r", "failure", "a" * 40, "https://example/run",
               api_fn=lambda path, method="GET", payload=None: (
                   fake.calls.append((method, path, payload)) or [{}] * 100))
    except RuntimeError as err:
        print(f"  self-test ok: a scan with no end refuses to guess ({str(err)[:40]}...)")
    else:
        failures += 1
        print("  SELF-TEST FAIL a scan with no end refused to guess")

    total = 14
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
    print(report(args["repo"], args["conclusion"], args["head"], args["run_url"]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
