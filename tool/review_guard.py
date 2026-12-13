#!/usr/bin/env python3
"""Review guard: skip files already reviewed at their current content.

  review_guard.py todo <path>...                         print paths that need reading
  review_guard.py mark <path> <status> <purpose> <issues> record a review (status: ok|fixed|needs-fix)
"""
import datetime
import hashlib
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
STATE = ROOT / ".review" / "state.json"
LOG = ROOT / "REVIEW_LOG.md"
STATUSES = {"ok", "fixed", "needs-fix"}


def sha(path):
    return hashlib.sha256((ROOT / path).read_bytes()).hexdigest()


def load():
    return json.loads(STATE.read_text()) if STATE.exists() else {"version": 1, "files": {}}


def main(argv):
    if len(argv) < 2 or argv[0] not in ("todo", "mark"):
        sys.exit(__doc__)
    state = load()
    if argv[0] == "todo":
        for p in argv[1:]:
            e = state["files"].get(p)
            if not e or e["status"] == "needs-fix" or not (ROOT / p).exists() or e["sha256"] != sha(p):
                print(p)
        return
    if len(argv) != 5 or argv[2] not in STATUSES:
        sys.exit(__doc__)
    path, status, purpose, issues = argv[1:]
    today = datetime.date.today().isoformat()
    state["files"][path] = {"sha256": sha(path), "status": status, "date": today}
    STATE.parent.mkdir(exist_ok=True)
    STATE.write_text(json.dumps(state, indent=1, sort_keys=True) + "\n")
    with LOG.open("a") as f:
        f.write(f"{today} | {path} | {purpose} | {issues} | {status}\n")


if __name__ == "__main__":
    main(sys.argv[1:])
