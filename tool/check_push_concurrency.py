#!/usr/bin/env python3
"""Every push-triggered workflow cancels its superseded runs, and only where that is safe.

A superseded push run answers the same question about older code: five pushes on one sha queued five
full suites, because the workflows that trigger on push either had no concurrency group or had one
whose cancel-in-progress evaluated false on push. A group that exists and does nothing costs exactly
what no group costs, which is why the two false rows looked fine in the file and not in the queue.

The safety condition is the whole reason this is a checker rather than five one-line edits: cancelling
a superseded push run is safe ONLY where the workflow publishes no required context. Where it does,
the cancelled run can be the newest run of a required context at a head somebody is merging, and a
cancelled check is not a pass - a block that looks like the gate doing its job.

So: every push-triggered workflow must have a group AND cancel in progress; and any that publishes a
required context must not, until someone proves the push and pull_request runs cannot collide at one
sha. This checker refuses the second case rather than deciding it.
"""
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASELINE = os.path.join(ROOT, "tool", "required_contexts_baseline.txt")


def required(path=BASELINE):
    if not os.path.exists(path):
        return None
    out = []
    for line in open(path, encoding="utf-8"):
        line = line.strip()
        if line and not line.startswith("#"):
            out.append(line)
    return out


def triggers(text):
    """The event names under the top-level `on:` mapping, as text. No YAML parser: `on` is a key."""
    names = []
    m = re.search(r"(?ms)^on:\s*\n(.*?)(?=^[A-Za-z_][\w-]*:\s*$|\Z)", text)
    if not m:
        m2 = re.search(r"(?ms)^on:\s*\[(.*?)\]", text)
        return [x.strip().strip("'\"") for x in m2.group(1).split(",")] if m2 else names
    for line in m.group(1).split("\n"):
        mm = re.match(r"^  ([A-Za-z_][\w-]*):", line)
        if mm:
            names.append(mm.group(1))
    return names


def concurrency(text):
    """-> (has group, cancel-in-progress value or None)."""
    m = re.search(r"(?ms)^concurrency:\s*\n(.*?)(?=^[A-Za-z_][\w-]*:\s*$|\Z)", text)
    if not m:
        return False, None
    body = m.group(1)
    group = re.search(r"(?m)^\s+group:", body) is not None
    cip = re.search(r"(?m)^\s+cancel-in-progress:\s*(.+?)\s*$", body)
    return group, (cip.group(1).strip() if cip else None)


def job_names(text):
    m = re.search(r"(?ms)^jobs:\s*\n(.*?)(?=^[A-Za-z0-9_-]+:\s*$|\Z)", text)
    if not m:
        return set()
    names = set()
    for mm in re.finditer(r"(?m)^\s{2,6}name:\s*(.+?)\s*$", m.group(1)):
        names.add(mm.group(1).strip().strip("'\""))
    return names


def baseline(path):
    """Workflows allowed to keep their current shape, each with the reason it is not fixed here."""
    if not os.path.exists(path):
        return None
    out = {}
    for line in open(path, encoding="utf-8"):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        name, _, why = line.partition(" ")
        out[name] = why.strip()
    return out


def scan(directory, reqs, allowed=None):
    allowed = allowed or {}
    problems = []
    examined = 0
    for path in sorted(glob.glob(os.path.join(directory, "*.yml")) +
                       glob.glob(os.path.join(directory, "*.yaml"))):
        text = open(path, encoding="utf-8").read()
        name = os.path.basename(path)
        if "push" not in triggers(text):
            continue
        examined += 1
        if name in allowed:
            continue
        group, cip = concurrency(text)
        publishes = sorted(set(reqs) & job_names(text))
        # Only a literal true proves it cancels on push. An expression may or may not, and
        # `${{ github.event_name == 'pull_request' }}` is false on push - which is the row that
        # looked fine in the file and cost five suites in the queue. Unknown is treated as not
        # cancelling, because a group that might do nothing is the thing this exists to catch.
        cancels = cip is not None and cip.strip().lower() == "true"
        if not group:
            problems.append("%s triggers on push with no concurrency group: every push to the branch "
                            "queues another full suite" % name)
            continue
        if not cancels:
            problems.append("%s triggers on push and cancel-in-progress is %r: a group that exists and "
                            "does not cancel costs exactly what no group costs" % (name, cip))
            continue
        if publishes:
            problems.append("%s cancels superseded push runs and publishes the required context(s) %s: a "
                            "cancelled run can be the newest run of a required check at a head being "
                            "merged, and a cancelled check is not a pass"
                            % (name, ", ".join(repr(p) for p in publishes)))
    return examined, problems


def self_test():
    import tempfile
    failures = []
    cases = [
        ("no group at all is a problem",
         "on:\n  push:\njobs:\n  x:\n    name: Test\n", 1),
        ("a group that does not cancel is a problem",
         "on:\n  push:\nconcurrency:\n  group: g\n  cancel-in-progress: false\njobs:\n  x:\n    name: Lint\n", 1),
        ("a cancelling push workflow with no required context passes",
         "on:\n  push:\nconcurrency:\n  group: g\n  cancel-in-progress: true\njobs:\n  x:\n    name: Lint\n", 0),
        ("a cancelling push workflow that publishes a required context is a problem",
         "on:\n  push:\nconcurrency:\n  group: g\n  cancel-in-progress: true\njobs:\n  x:\n    name: Test\n", 1),
        ("an expression that is false on push is a problem",
         "on:\n  push:\nconcurrency:\n  group: g\n  cancel-in-progress: ${{ github.event_name == 'pull_request' }}\njobs:\n  x:\n    name: Lint\n", 1),
        ("a workflow that does not trigger on push is out of scope",
         "on:\n  pull_request:\njobs:\n  x:\n    name: Test\n", 0),
    ]
    for label, body, want in cases:
        tmp = tempfile.mkdtemp(prefix="push-concurrency-")
        with open(os.path.join(tmp, "w.yml"), "w", encoding="utf-8") as fh:
            fh.write(body)
        _, problems = scan(tmp, ["Test"])
        if len(problems) != want:
            failures.append("%s: wanted %d problem(s), got %d: %s"
                            % (label, want, len(problems), "; ".join(problems)[:200]))
    if failures:
        for f in failures:
            print("check_push_concurrency --self-test: %s" % f)
        return 1
    print("check_push_concurrency --self-test: %d case(s), all as expected" % len(cases))
    return 0


def main(argv):
    if "--self-test" in argv:
        return self_test()
    root = ROOT
    for i, a in enumerate(argv):
        if a == "--root" and i + 1 < len(argv):
            root = argv[i + 1]
    allowed = baseline(os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                    "check_push_concurrency_baseline.txt"))
    if allowed is None:
        print("check_push_concurrency: REFUSED - the allowlist could not be read, so this cannot tell "
              "an accepted exception from a missing one")
        return 2
    reqs = required()
    if reqs is None:
        print("check_push_concurrency: REFUSED - the required-context baseline could not be read, so "
              "this cannot tell a workflow that may cancel from one that may not")
        return 2
    directory = os.path.join(root, ".github", "workflows")
    if not os.path.isdir(directory):
        print("check_push_concurrency: REFUSED - no .github/workflows under %s, so nothing was examined" % root)
        return 2
    examined, problems = scan(directory, reqs, allowed)
    if examined == 0:
        print("check_push_concurrency: REFUSED - no workflow triggers on push, so nothing was examined")
        return 2
    for p in problems:
        print("check_push_concurrency: %s" % p)
    print("check_push_concurrency: %d push-triggered workflow(s) examined, %d problem(s)" % (examined, len(problems)))
    print("check_push_concurrency: this reads the group and the cancel expression only; it cannot see "
          "whether a cancelled run was one somebody was waiting for, which is why the required-context "
          "half is refused rather than reasoned about.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
