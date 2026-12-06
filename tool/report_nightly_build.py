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
MAX_PAGES = 5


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


def open_issues(repo, api_fn=api):
    """Every issue, open and closed, up to MAX_PAGES pages."""
    out = []
    for page in range(1, MAX_PAGES + 1):
        batch = api_fn(f"/repos/{repo}/issues?state=all&per_page=100&page={page}")
        if not batch:
            break
        out.extend(batch)
        if len(batch) < 100:
            break
    return out


def body_for(conclusion, head, run_url):
    verdict = "passed" if conclusion == "success" else f"failed ({conclusion})"
    return (
        f"The nightly APK build {verdict} on `{head[:9]}`.\n\n"
        f"- run: {run_url}\n"
        f"- what it builds: customer, admin, driver and provider, both ABIs, signed\n\n"
        f"This is a check on the build, not a supply of the artifact that ships: "
        f"publishing still needs the owner's word and a build of master's tip.\n"
    )


def report(repo, conclusion, head, run_url, api_fn=api):
    """Write the result where it belongs. Returns a one-line description."""
    body = body_for(conclusion, head, run_url)
    issues = open_issues(repo, api_fn)

    sweep = [i for i in issues if SWEEP_MARKER in (i.get("body") or "")]
    if sweep:
        target = sorted(sweep, key=lambda i: i["state"] != "open")[0]
        api_fn(f"/repos/{repo}/issues/{target['number']}/comments", "POST", {"body": body})
        return f"commented on the sweep tracker #{target['number']}"

    mine = [i for i in issues if OWN_MARKER in (i.get("body") or "")]
    ok = conclusion == "success"
    if ok:
        open_mine = [i for i in mine if i["state"] == "open"]
        if not open_mine:
            return "nothing to report: the build passed and no issue is open"
        target = open_mine[0]
        api_fn(f"/repos/{repo}/issues/{target['number']}/comments", "POST", {"body": body})
        api_fn(f"/repos/{repo}/issues/{target['number']}", "PATCH", {"state": "closed"})
        return f"closed #{target['number']}"

    if mine:
        target = mine[0]
        api_fn(f"/repos/{repo}/issues/{target['number']}/comments", "POST", {"body": body})
        if target["state"] != "open":
            api_fn(f"/repos/{repo}/issues/{target['number']}", "PATCH", {"state": "open"})
            return f"reopened #{target['number']}"
        return f"commented on #{target['number']}"

    created = api_fn(f"/repos/{repo}/issues", "POST", {
        "title": OWN_TITLE,
        "body": f"{OWN_MARKER}\n\n{body}",
    })
    return f"opened #{created.get('number')}"


def self_test():
    failures = 0

    class Fake:
        def __init__(self, issues):
            self.issues = issues
            self.calls = []

        def __call__(self, path, method="GET", payload=None):
            self.calls.append((method, path, payload))
            if path.startswith("/repos/o/r/issues?state=all"):
                return self.issues
            if method == "POST" and path.endswith("/issues"):
                return {"number": 900}
            return {}

        def posts(self):
            return [c for c in self.calls if c[0] == "POST"]

        def patches(self):
            return [c for c in self.calls if c[0] == "PATCH"]

    def case(name, issues, conclusion, want_posts, want_patches, want_text):
        nonlocal failures
        fake = Fake(issues)
        got = report("o/r", conclusion, "a" * 40, "https://example/run", api_fn=fake)
        ok = (len(fake.posts()) == want_posts and len(fake.patches()) == want_patches
              and want_text in got)
        if ok:
            print(f"  self-test ok: {name}")
        else:
            failures += 1
            print(f"  SELF-TEST FAIL {name}: {got!r}, posts {len(fake.posts())}, "
                  f"patches {len(fake.patches())}")

    sweep_tracker = {"number": 12, "state": "open", "body": f"{SWEEP_MARKER}\nrows"}
    own_open = {"number": 40, "state": "open", "body": f"{OWN_MARKER}\nbody"}
    own_closed = {"number": 41, "state": "closed", "body": f"{OWN_MARKER}\nbody"}

    case("a failure goes to the sweep tracker when there is one", [sweep_tracker],
         "failure", 1, 0, "sweep tracker #12")
    case("a pass also goes there, so the tracker shows the night ran", [sweep_tracker],
         "success", 1, 0, "sweep tracker #12")
    case("a failure with no tracker opens its own issue", [], "failure", 1, 0, "opened #900")
    case("a pass with nothing open says so instead of opening an issue", [],
         "success", 0, 0, "nothing to report")
    case("a pass closes the open issue it reported into before", [own_open],
         "success", 1, 1, "closed #40")
    case("a failure reopens a closed issue rather than opening a second", [own_closed],
         "failure", 1, 1, "reopened #41")
    case("a failure comments on the open issue", [own_open], "failure", 1, 0, "commented on #40")

    print(f"report_nightly_build self-test: {7 - failures} of 7 cases behaved as intended")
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
