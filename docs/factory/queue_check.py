#!/usr/bin/env python3
"""Queue check: an item leaves the queue only when a check passes.

Reads docs/factory/QUEUE.md. For every item marked "تم" (done) it verifies:
  1) there is a "الدليل" (evidence) line pointing at real content inside the
     repo (a file path, or path@ref where the path exists ON that ref).
     A bare ref (branch name, commit sha) is NOT evidence.
  2) the named reviewer is not the producing team (name before any
     parenthesis: 'زيزو (كود)' is the producer 'زيزو').
  3) the team field is not empty (an empty team is a failure, not a skip).
  4) no open item disappeared: every item open in the base version of
     QUEUE.md must still be present (done items in the base may be removed).

It also verifies the file parses completely: the number of items read equals
the number of "###" headings, so an item in a different heading format cannot
disappear silently.

Usage: python3 docs/factory/queue_check.py [--base <sha-or-ref>]
  --base defaults to origin/master. The base is required: without it the
  disappearance check cannot run, and the check fails.
Run from the repo root. Exits 0 when all checks pass, 1 otherwise.
"""

import argparse
import os
import re
import subprocess
import sys


def run_git(args, check=True):
    r = subprocess.run(["git"] + args, capture_output=True, text=True)
    if check and r.returncode != 0:
        return None
    return r


def git_resolves(ref: str) -> bool:
    return run_git(["rev-parse", "--verify", "--quiet", ref]) is not None


def path_on_ref_exists(ref: str, path: str) -> bool:
    """True if <path> exists in the tree named by <ref>."""
    r = run_git(["cat-file", "-e", f"{ref}:{path}"], check=False)
    return r is not None and r.returncode == 0


def resolve_inside_repo(repo_root: str, path: str):
    """Return the real path if it stays inside the repo, else None."""
    real_root = os.path.realpath(repo_root)
    real = os.path.realpath(os.path.join(repo_root, path))
    if real != real_root and not real.startswith(real_root + os.sep):
        return None
    return real


def evidence_is_content(evidence: str, repo_root: str):
    """Evidence must be content, not a bare ref.

    Returns (True, "") when the evidence names a real file inside the repo,
    optionally pinned to a ref (path@ref) where the path exists on that ref.
    Returns (False, reason) otherwise.
    """
    ev = evidence.strip()
    if not ev or ev == "-":
        return False, "no evidence"
    if "@" in ev:
        path, _, ref = ev.partition("@")
        path, ref = path.strip(), ref.strip()
        if not path or not ref:
            return False, f"malformed path@ref '{ev}'"
        if resolve_inside_repo(repo_root, path) is None:
            return False, f"path '{path}' escapes the repo"
        if not git_resolves(ref):
            return False, f"ref '{ref}' does not exist"
        if not path_on_ref_exists(ref, path):
            return False, f"path '{path}' does not exist on ref '{ref}'"
        return True, ""
    # plain path: must be a file inside the repo
    real = resolve_inside_repo(repo_root, ev)
    if real is None:
        return False, f"path '{ev}' escapes the repo"
    if os.path.isfile(real):
        return True, ""
    # it is not a file. If it resolves as a git ref, it is a bare ref, not content.
    if git_resolves(ev):
        return False, f"'{ev}' is a bare ref, not content (a path on a sha is required)"
    return False, f"path '{ev}' does not exist"


def base_name(s: str) -> str:
    """Name before any parenthesis: 'زيزو (كود)' -> 'زيزو'.

    REGISTRY.md writes reviewers with a role in parentheses
    (e.g. 'زيزو (كود/أمن)'). An exact match on the full string would miss
    that the reviewer IS the producer, so compare the name before '('.
    """
    return s.split("(")[0].strip()


def parse_items(text: str):
    """Split QUEUE.md into items. Returns (items, heading_count, item_count).

    items: list of (title, fields). heading_count: all "###" headings.
    item_count: headings matching the "### N)" item pattern.
    """
    heading_count = len(re.findall(r"^###\s+", text, flags=re.MULTILINE))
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
        title = ""
        for line in part.splitlines():
            if line.strip():
                title = line.strip()
                break
        items.append((title, fields))
    return items, heading_count, len(items)


def read_base_queue(repo_root: str, base: str):
    """Read QUEUE.md as it was at <base>.

    Returns its text, "" when the file did not exist at the base (it is new
    in this change, so there is nothing that could have disappeared), or None
    on a real read error.
    """
    r = run_git(["show", f"{base}:docs/factory/QUEUE.md"], check=False)
    if r is None or r.returncode != 0:
        err = r.stderr or "" if r is not None else ""
        if "does not exist" in err or "but not in" in err:
            return ""
        return None
    return r.stdout


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", default="origin/master",
                    help="base ref/sha to compare against (default: origin/master)")
    args = ap.parse_args()

    repo_root = os.getcwd()
    queue_path = os.path.join(repo_root, "docs", "factory", "QUEUE.md")
    if not os.path.exists(queue_path):
        print("FAIL: docs/factory/QUEUE.md not found")
        return 1
    if not git_resolves(args.base):
        print(f"FAIL: base '{args.base}' does not exist on this runner; "
              "the workflow must fetch it (fetch-depth: 0) and pass it as --base")
        return 1
    with open(queue_path, encoding="utf-8") as f:
        text = f.read()

    items, heading_count, item_count = parse_items(text)
    failures = []
    if not items:
        failures.append("no items found in QUEUE.md")
    if heading_count != item_count:
        failures.append(
            f"parsed {item_count} item(s) but found {heading_count} '###' heading(s); "
            "an item in a different heading format disappeared silently"
        )

    done_count = 0
    current_titles = set()
    for title, fields in items:
        current_titles.add(title)
        status = fields.get("الحالة", "")
        reviewer = fields.get("المراجع", "")
        team = fields.get("الفريق", "")
        evidence = fields.get("الدليل", "")
        dod = fields.get("Definition of done", "")

        if not dod:
            failures.append(f"{title}: no Definition of done")
        if not reviewer:
            failures.append(f"{title}: no named reviewer")
        if not team:
            failures.append(f"{title}: empty team field (an empty team is a failure, not a skip)")
        if status not in ("مفتوح", "تم"):
            failures.append(f"{title}: status must be 'مفتوح' or 'تم', got '{status}'")
            continue
        if status != "تم":
            continue
        done_count += 1
        # 1) evidence must be content inside the repo
        ok, reason = evidence_is_content(evidence, repo_root)
        if not ok:
            failures.append(f"{title}: marked done but evidence fails: {reason}")
        # 2) reviewer must not be the producing team (name before any '(')
        team_tokens = [base_name(t) for t in team.split("+") if t.strip()]
        reviewer_tokens = [base_name(t) for t in reviewer.split("+") if t.strip()]
        for name in team_tokens:
            if name in reviewer_tokens:
                failures.append(
                    f"{title}: reviewer '{reviewer}' is the producing team '{name}'"
                )

    # 4) base comparison: an open item that disappeared is a failure
    base_text = read_base_queue(repo_root, args.base)
    if base_text is None:
        failures.append(
            f"cannot read docs/factory/QUEUE.md at base '{args.base}'; "
            "the disappearance check cannot run"
        )
    else:
        base_items, _, _ = parse_items(base_text)
        for btitle, bfields in base_items:
            if btitle in current_titles:
                continue
            if bfields.get("الحالة", "") == "تم":
                continue  # already done in the base; its removal is legitimate
            failures.append(
                f"'{btitle}': open in base '{args.base}' but missing now; "
                "a disappearing open item is a failure, not absence of work"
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
