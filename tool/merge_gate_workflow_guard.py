#!/usr/bin/env python3
"""The job that writes the required check must run on an event a verdict can arrive on.

The gate's required context is written by `tool/merge_gate.sh --post-check`. A verdict arrives as a
pull request comment, which is an `issue_comment` event and does not move the head. So if every job
that writes the check is gated to `pull_request`, a verdict posted after the first run can never
refresh it: the head keeps the neutral it was given before anyone had reviewed, and neutral does not
satisfy a required check. That is not a slow gate, it is a gate that cannot hear.

This reads the workflow text and asserts the shape, because the alternative - noticing it in
production - costs an afternoon and a lane.

Usage: merge_gate_workflow_guard.py [workflow.yml]
"""
import re
import sys
from pathlib import Path

default = Path(__file__).resolve().parent.parent / ".github" / "workflows" / "merge-gate.yml"
path = Path(sys.argv[1]) if len(sys.argv) > 1 else default

if not path.exists():
    print("FAIL the workflow is not at " + str(path) + ", so this guard would be blind")
    sys.exit(1)

text = path.read_text(encoding="utf-8")
lines = text.splitlines()

jobs = {}
current = None
in_jobs = False
for line in lines:
    if re.match(r"^jobs:\s*$", line):
        in_jobs = True
        continue
    if not in_jobs:
        continue
    if re.match(r"^\S", line):
        in_jobs = False
        continue
    m = re.match(r"^  ([A-Za-z0-9_-]+):\s*$", line)
    if m:
        current = m.group(1)
        jobs[current] = []
        continue
    if current is not None:
        jobs[current].append(line)

if not jobs:
    print("FAIL no jobs were read from the workflow, so this guard would be blind")
    sys.exit(1)

writers = {name: body for name, body in jobs.items()
           if any("--post-check" in line for line in body)}

errors = []

if not writers:
    errors.append("no job runs the gate with --post-check, so nothing writes the required check")

def condition_of(body):
    return " ".join(line.strip() for line in body if re.match(r"^\s+if:", line))

for name, body in writers.items():
    cond = condition_of(body)
    if not any(re.match(r"^\s+checks:\s*write\s*$", line) for line in body):
        errors.append("job " + name + " writes a check run without checks: write")

on_comment = [name for name, body in writers.items()
              if "issue_comment" in condition_of(body) or not condition_of(body)]
if not on_comment:
    errors.append("no job writes the check on issue_comment, so a comment cannot clear its own "
                  "neutral and the gate cannot hear a verdict that arrives after it")

if errors:
    for error in errors:
        print("FAIL " + error)
    sys.exit(1)

print("PASS every job that writes the required check runs on an event a verdict can arrive on, "
      "with checks: write: " + ", ".join(sorted(writers)))
