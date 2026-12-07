#!/usr/bin/env python3
"""Queue check: an item leaves the queue only when a check passes.

Reads docs/factory/QUEUE.md. For every item marked "تم" (done) it verifies:
  1) there is a "الدليل" (evidence) line pointing at a real artifact
     (a file path in the repo, a git branch, or a commit sha), and
  2) the named reviewer is not the producing team (producer != reviewer).

Exits 0 when every done item passes, 1 otherwise.
Run: python3 docs/factory/queue_check.py
Run from the repo root.
"""

import os
import re
import subprocess
import sys


def git_resolves(ref: str) -> bool:
    """True if ref is a branch, tag, or commit that exists in this repo."""
    r = subprocess.run(
        ["git", "rev-parse", "--verify", "--quiet", ref],
        capture_output=True, text=True,
    )
    return r.returncode == 0


def evidence_exists(evidence: str, repo_root: str) -> bool:
    """Evidence is a file path (relative to repo root), a git ref, or a sha."""
    ev = evidence.strip()
    if not ev or ev == "-":
        return False
    # file path in the repo
    if os.path.exists(os.path.join(repo_root, ev)):
        return True
    # git branch / tag / commit
    if git_resolves(ev):
        return True
    # a "path@sha" pair, e.g. docs/factory/QUEUE.md@a2e9f2f0
    if "@" in ev:
        path, _, ref = ev.partition("@")
        if path and ref and git_resolves(ref):
            return True
    return False


def parse_items(text: str):
    """Split QUEUE.md into items. Each item starts with '### N)'."""
    parts = re.split(r"^###\s+\d+\)", text, flags=re.MULTILINE)
    items = []
    for part in parts[1:]:
        fields = {}
        for line in part.splitlines():
            # field lines look like: - **Name:** value  (colon inside the bold)
            m = re.match(r"^\s*-\s*\*\*(.+?)\*\*\s*(.*)$", line)
            if m:
                name = m.group(1).strip().rstrip(":").strip()
                fields[name] = m.group(2).strip()
        # title is the first non-empty line
        title = ""
        for line in part.splitlines():
            if line.strip():
                title = line.strip()
                break
        items.append((title, fields))
    return items


def main() -> int:
    repo_root = os.getcwd()
    queue_path = os.path.join(repo_root, "docs", "factory", "QUEUE.md")
    if not os.path.exists(queue_path):
        print("FAIL: docs/factory/QUEUE.md not found")
        return 1
    with open(queue_path, encoding="utf-8") as f:
        text = f.read()

    items = parse_items(text)
    if not items:
        print("FAIL: no items found in QUEUE.md")
        return 1

    failures = []
    done_count = 0
    for title, fields in items:
        status = fields.get("الحالة", "")
        reviewer = fields.get("المراجع", "")
        team = fields.get("الفريق", "")
        evidence = fields.get("الدليل", "")
        dod = fields.get("Definition of done", "")

        if not dod:
            failures.append(f"{title}: no Definition of done")
        if not reviewer:
            failures.append(f"{title}: no named reviewer")
        if status not in ("مفتوح", "تم"):
            failures.append(f"{title}: status must be 'مفتوح' or 'تم', got '{status}'")
            continue
        if status != "تم":
            continue
        done_count += 1
        # 1) evidence must exist
        if not evidence_exists(evidence, repo_root):
            failures.append(
                f"{title}: marked done but evidence '{evidence}' does not exist"
            )
        # 2) reviewer must not be the producing team
        team_names = [t.strip() for t in team.split("+") if t.strip()]
        for name in team_names:
            if name and name in reviewer:
                failures.append(
                    f"{title}: reviewer '{reviewer}' is the producing team '{name}'"
                )

    if failures:
        print(f"FAIL: {len(failures)} problem(s), {done_count} item(s) marked done")
        for f in failures:
            print(f"  - {f}")
        return 1
    print(f"PASS: {len(items)} item(s), {done_count} done, all checks green")
    return 0


if __name__ == "__main__":
    sys.exit(main())
