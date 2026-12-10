#!/usr/bin/env python3
"""Refuse a merge while the required contexts on the base branch differ from a recorded baseline.

Why this exists. On 2026-12-09 #1411 merged at 12:55:23Z with no verdict at all. It did not
walk past a neutral check: for that one merge the required-context list had `verdict-lanes`
removed from it and put back immediately afterwards, so the protection read before and after is
identical and the window leaves no trace in the repository. A check that reads the list at the
moment of merging is the only thing that can see such a window, and it costs one API call.

What it compares. The set of `required_status_checks.contexts` on the protected base branch
against tool/required_contexts_baseline.txt. A context missing from the live list is a refusal
(the gate is not being enforced). A context present live but absent from the baseline is also a
refusal, and deliberately so: a new required context changes what every open PR must satisfy,
and that should be a commit to the baseline rather than a setting someone flipped.

How to change the baseline. Run with --record, read the diff, and commit it with the reason.
The baseline is a record of a decision, not a cache of the current state.

Exit codes: 0 same, 1 different (with both lists printed), 2 could not read (no token, no
permission, malformed answer). 2 is a refusal too: a check that cannot tell "nothing to check"
from "the check did not run" must never pass.
"""

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

BASELINE = Path(__file__).with_name("required_contexts_baseline.txt")
GATE = Path(__file__).with_name("merge_gate.sh")
REPO = os.environ.get("GITHUB_REPOSITORY", "delwaqtyapp/delwaqty")
BRANCH = os.environ.get("BASE_BRANCH", "master")


def read_baseline(path):
    if not path.exists():
        return None
    lines = [l.strip() for l in path.read_text().splitlines()]
    return sorted({l for l in lines if l and not l.startswith("#")})


def compare(live, baseline):
    live_set, base_set = set(live), set(baseline)
    missing = sorted(base_set - live_set)
    added = sorted(live_set - base_set)
    return missing, added


def fetch_live(repo, branch):
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("TOKEN") or ""
    if not token:
        return None, "no GITHUB_TOKEN or TOKEN in the environment"
    url = "https://api.github.com/repos/%s/branches/%s/protection" % (repo, branch)
    proc = subprocess.run(
        ["curl", "-sS", "-w", "\n%{http_code}", "-H", "Authorization: Bearer " + token,
         "-H", "Accept: application/vnd.github+json", url],
        capture_output=True, text=True)
    body, _, code = proc.stdout.rpartition("\n")
    if code.strip() != "200":
        return None, "the API answered %s for %s" % (code.strip() or "nothing", url)
    try:
        data = json.loads(body)
    except ValueError:
        return None, "the API answer was not JSON"
    checks = (data.get("required_status_checks") or {})
    contexts = checks.get("contexts") or []
    if not contexts and isinstance(checks.get("checks"), list):
        contexts = [c.get("context") for c in checks["checks"] if c.get("context")]
    return sorted(contexts), None


def gate_contexts(path=GATE):
    """The contexts tool/merge_gate.sh requires on a head, read out of its own array.

    This is a DIFFERENT list from the baseline beside it, and the difference is deliberate: the
    baseline records what branch protection requires on the base branch, while the gate's array is
    what the gate itself checks on the head it judges. They agree on the first five and differ on
    the sixth - protection requires `verdict-lanes`, which the gate publishes, and the gate
    requires `Harness suites`, which protection does not. Nothing compares them; this function
    exists so a reader of a refusal can see both lists in one place and stop assuming one of them
    is wrong. Returns [] when the array cannot be read, and that is reported rather than hidden.
    """
    try:
        text = path.read_text()
    except OSError:
        return []
    import re
    for line in text.splitlines():
        if line.startswith("REQUIRED_CONTEXTS=("):
            inner = line.split("(", 1)[1].rsplit(")", 1)[0]
            # Quoted entries, because half of these names have a space or an ampersand in them and
            # splitting on whitespace turned "Analyze & Format" into three contexts.
            quoted = re.findall(r'"([^"]*)"', inner)
            return quoted if quoted else [p for p in inner.split() if p]
    return []


def self_test():
    failures = 0

    def case(label, live, baseline, want_missing, want_added):
        nonlocal failures
        missing, added = compare(live, baseline)
        if missing == want_missing and added == want_added:
            print("self-test ok: " + label)
        else:
            failures += 1
            print("self-test FAIL: %s (missing %s wanted %s, added %s wanted %s)"
                  % (label, missing, want_missing, added, want_added))

    base = ["Analyze & Format", "Test", "verdict-lanes"]
    case("an identical list passes", base, base, [], [])
    case("a removed context is reported", ["Analyze & Format", "Test"], base,
         ["verdict-lanes"], [])
    case("an added context is reported", base + ["New check"], base, [], ["New check"])
    case("order does not matter", ["verdict-lanes", "Test", "Analyze & Format"], base, [], [])
    case("an empty live list reports every baseline context as missing", [], base, base, [])
    case("a duplicate in the live list is not a difference", base + ["Test"], base, [], [])

    # The window this exists for: verdict-lanes absent for one merge and back afterwards. The
    # check is run inside the window, so the live list is what it is at that moment.
    case("the #1411 window is a refusal", ["Analyze & Format", "Test"], base, ["verdict-lanes"], [])

    # The gate's own array is read, not guessed. If merge_gate.sh loses the line this returns []
    # and main() says so, rather than printing an empty requirement as if it were none.
    got = gate_contexts()
    if got and "Harness suites" in got and "verdict-lanes" not in got:
        print("self-test ok: the gate's array is read from merge_gate.sh and is not the protection list")
    else:
        failures += 1
        print("self-test FAIL: gate_contexts read %r" % (got,))
    if gate_contexts(Path("/nonexistent/merge_gate.sh")) == []:
        print("self-test ok: an unreadable merge_gate.sh reads as [] and is reported")
    else:
        failures += 1
        print("self-test FAIL: an unreadable merge_gate.sh did not read as []")

    # A baseline that is missing or empty must not pass silently.
    with tempfile.TemporaryDirectory() as tmp:
        empty = Path(tmp) / "required_contexts_baseline.txt"
        empty.write_text("# nothing recorded\n")
        got = read_baseline(empty)
        # An empty baseline reads as [], and main() refuses on it rather than comparing against
        # nothing: `not baseline` is the refusal, not an empty comparison.
        if got == []:
            print("self-test ok: a comment-only baseline reads as [] and main() refuses on it")
        else:
            failures += 1
            print("self-test FAIL: a comment-only baseline read as %r, wanted []" % (got,))
        absent = read_baseline(Path(tmp) / "does_not_exist.txt")
        if absent is None:
            print("self-test ok: a missing baseline file is None, not an empty list")
        else:
            failures += 1
            print("self-test FAIL: a missing baseline file read as %r" % (absent,))

    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    print("self-test: %d case(s) ok" % 10)
    return 0


def main(argv):
    if "--self-test" in argv:
        return self_test()
    record = "--record" in argv
    # --baseline exists so this checker can be pointed at a path that is not
    # there. Every other checker in tool/ takes its input as a path for exactly
    # that reason: tool/check_zero_input_refusal.py has to show that each one
    # refuses an empty input, and without this flag the only empty input this
    # one had was "no token", which is a different claim.
    baseline_path = BASELINE
    rest = [a for a in argv if a != "--record"]
    if rest:
        if rest[0] == "--baseline" and len(rest) == 2:
            baseline_path = Path(rest[1])
        elif rest[0].startswith("--baseline=") and len(rest) == 1:
            baseline_path = Path(rest[0].split("=", 1)[1])
        else:
            print("REFUSED: unrecognised argument(s) %r" % (rest,))
            return 2
    baseline = read_baseline(baseline_path)
    if baseline is None:
        print("REFUSED: %s is missing, so there is nothing to compare against" % baseline_path)
        return 2
    if not baseline:
        print("REFUSED: %s records no contexts, so every live list would differ" % baseline_path)
        return 2
    live, err = fetch_live(REPO, BRANCH)
    if live is None:
        print("REFUSED: could not read the required contexts of %s on %s: %s" % (BRANCH, REPO, err))
        return 2
    if record:
        print("\n".join(live))
        return 0
    missing, added = compare(live, baseline)
    # Printed on every run, pass or refusal, so nobody has to discover the second list from a
    # refusal: merge_pr.sh consults this check (protection against the baseline) and never reads
    # merge_gate.sh's array, which is what judges a head. Two lists, two questions.
    gate = gate_contexts()
    if gate:
        print("  gate requires on a head (tool/merge_gate.sh, not this comparison): " + ", ".join(gate))
    else:
        print("  gate requires on a head: could not read REQUIRED_CONTEXTS from tool/merge_gate.sh")
    if not missing and not added:
        print("required contexts on %s: %d, identical to the baseline" % (BRANCH, len(live)))
        return 0
    print("REFUSED: the required contexts on %s do not match the baseline" % BRANCH)
    if missing:
        print("  missing live (a required check is not being enforced): " + ", ".join(missing))
    if added:
        print("  not in the baseline (record the decision if this is intended): " + ", ".join(added))
    print("  live:     " + ", ".join(live))
    print("  baseline: " + ", ".join(baseline))
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
