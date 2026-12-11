#!/usr/bin/env python3
"""A workflow that cancels in progress must not publish a required context.

A cancelled required check blocks a pull request - that is what held #1630 for a day, a
`PR verdict` run that cancelled instead of concluding. So `cancel-in-progress: true` is only
safe where the workflow publishes no required context, and this is the check that keeps it that
way: move a required job into one of those workflows and this fails instead of quietly making a
required context cancellable.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASELINE = os.path.join(ROOT, "tool", "required_contexts_baseline.txt")
WF = os.path.join(ROOT, ".github", "workflows")


def required_contexts(path=BASELINE):
    out = []
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.split("#", 1)[0].strip()
            if line:
                out.append(line)
    return out


def job_names(text):
    """Job-level `name:` values, plus the job keys themselves."""
    names = set()
    for m in re.finditer(r"(?m)^\s{2,6}name:\s*(.+?)\s*$", text):
        names.add(m.group(1).strip().strip("'\""))
    for m in re.finditer(r"(?m)^  ([A-Za-z0-9_-]+):\s*$", text):
        names.add(m.group(1))
    return names


def cancels(text):
    """-> (cancels at all, cancels unconditionally).

    Cancelling a superseded pull_request head is safe even for a required context, because the new
    head re-runs the same contexts. What is not safe is an unconditional cancel: it can take a
    required check away with nothing replacing it, which is what held #1630 for a day.
    """
    m = re.search(r"(?m)^\s*cancel-in-progress:\s*(.+?)\s*$", text)
    if not m:
        return False, False
    value = m.group(1).strip()
    return True, value == "true"


def scan(directory=WF, required=None):
    required = required_contexts() if required is None else required
    problems = []
    checked = 0
    for name in sorted(os.listdir(directory)):
        if not name.endswith((".yml", ".yaml")):
            continue
        path = os.path.join(directory, name)
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        cancelling, unconditional = cancels(text)
        if not cancelling:
            continue
        checked += 1
        if not unconditional:
            continue
        for req in required:
            if req in job_names(text):
                problems.append(
                    "%s cancels unconditionally and publishes the required context %r; a cancelled "
                    "required check blocks the pull request" % (name, req)
                )
    return checked, problems


def self_test():
    import tempfile
    failures = []
    with tempfile.TemporaryDirectory() as root:
        # One directory per case: a single directory would have each fixture seeing the others.
        tmp = os.path.join(root, "bad"); os.makedirs(tmp)
        # A cancelling workflow that publishes a required context must be a problem.
        with open(os.path.join(tmp, "bad.yml"), "w", encoding="utf-8") as fh:
            fh.write("on:\n  pull_request:\nconcurrency:\n  cancel-in-progress: true\n"
                     "jobs:\n  x:\n    name: verdict-lanes\n")
        n, p = scan(tmp, ["verdict-lanes"])
        if n != 1 or len(p) != 1:
            failures.append("a cancelling workflow publishing verdict-lanes was not flagged: %r" % (p,))
        # A cancelling workflow with no required context must pass.
        tmp = os.path.join(root, "ok"); os.makedirs(tmp)
        with open(os.path.join(tmp, "ok.yml"), "w", encoding="utf-8") as fh:
            fh.write("on:\n  pull_request:\nconcurrency:\n  cancel-in-progress: true\n"
                     "jobs:\n  x:\n    name: Workflow lint\n")
        n, p = scan(tmp, ["verdict-lanes"])
        if p:
            failures.append("a cancelling workflow with no required context was flagged: %r" % (p,))
        # A required context cancelled only for a superseded pull_request head is fine: the new head
        # re-runs it. That is how ci.yml and adr-convention.yml are written today.
        tmp = os.path.join(root, "pronly"); os.makedirs(tmp)
        with open(os.path.join(tmp, "pronly.yml"), "w", encoding="utf-8") as fh:
            fh.write("on:\n  pull_request:\nconcurrency:\n  cancel-in-progress: "
                     "${{ github.event_name == 'pull_request' }}\njobs:\n  x:\n"
                     "    name: verdict-lanes\n")
        n, p = scan(tmp, ["verdict-lanes"])
        if p:
            failures.append("a pull_request-conditioned cancel of a required context was flagged: %r" % (p,))
        # A workflow that does not cancel is never a problem, even with a required context.
        tmp = os.path.join(root, "nocancel"); os.makedirs(tmp)
        with open(os.path.join(tmp, "nocancel.yml"), "w", encoding="utf-8") as fh:
            fh.write("on:\n  pull_request:\njobs:\n  x:\n    name: verdict-lanes\n")
        n, p = scan(tmp, ["verdict-lanes"])
        if p:
            failures.append("a non-cancelling workflow was flagged: %r" % (p,))
    return failures


def main():
    if "--self-test" in sys.argv:
        failures = self_test()
        for f in failures:
            print("check_cancellable_workflows: FAIL %s" % f)
        print("check_cancellable_workflows --self-test: %d failure(s)" % len(failures))
        return 1 if failures else 0
    checked, problems = scan()
    for p in problems:
        print("check_cancellable_workflows: %s" % p)
    print("check_cancellable_workflows: %d workflow(s) cancel in progress, %d problem(s)"
          % (checked, len(problems)))
    print("check_cancellable_workflows: this reads job names and cancel-in-progress only; it does "
          "not know which contexts branch protection requires today, only the baseline file.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
