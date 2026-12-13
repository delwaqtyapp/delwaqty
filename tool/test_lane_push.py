#!/usr/bin/env python3
"""Tests for the lane push route (tool/lane_push.py). No network, no token, no GitHub.

The route's job is to refuse: a patch from a name nobody registered, a branch outside the lane's own
namespace, a patch that does not apply, a patch that is empty or too large to carry. Each refusal is
one case here, and each case is run against a throwaway repository built in a temp directory with the
real tool/merge_gate.sh and tool/lanes.txt copied in, so the registry check is the gate's own reader
and not a stub.

Run: python3 tool/test_lane_push.py
Exit 0 all cases as expected, 1 a case did not behave, 2 the test could not run.
"""

import base64
import json
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GATE = os.path.join(ROOT, "tool", "merge_gate.sh")
LANES = os.path.join(ROOT, "tool", "lanes.txt")
PUSH = os.path.join(ROOT, "tool", "lane_push.py")

passed = 0
failed = 0


def case(name, ok, detail=""):
    global passed, failed
    if ok:
        passed += 1
        print("PASS  %s" % name)
    else:
        failed += 1
        print("FAIL  %s%s" % (name, (": " + detail) if detail else ""))


def build_repo():
    d = tempfile.mkdtemp(prefix="lane-push-")
    os.makedirs(os.path.join(d, "tool"))
    shutil.copy(GATE, os.path.join(d, "tool", "merge_gate.sh"))
    shutil.copy(LANES, os.path.join(d, "tool", "lanes.txt"))
    os.makedirs(os.path.join(d, "docs"))
    with open(os.path.join(d, "docs", "base.txt"), "w") as f:
        f.write("base\n")
    env = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid",
               GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.invalid")
    for cmd in (["git", "init", "-q", "-b", "master", "."],
                ["git", "add", "-A"],
                ["git", "commit", "-q", "-m", "base"]):
        subprocess.run(cmd, cwd=d, check=True, capture_output=True, env=env)
    subprocess.run(["git", "update-ref", "refs/remotes/origin/master", "HEAD"], cwd=d, check=True)
    return d


def make_patch(repo, filename="docs/added.txt", content="added\n"):
    """A patch that applies to the base: written by git itself, not by hand."""
    env = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid",
               GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.invalid")
    path = os.path.join(repo, filename)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(content)
    subprocess.run(["git", "add", "-A"], cwd=repo, check=True, capture_output=True, env=env)
    p = subprocess.run(["git", "diff", "--cached"], cwd=repo, check=True, capture_output=True,
                       text=True, env=env)
    subprocess.run(["git", "reset", "-q"], cwd=repo, check=True, capture_output=True)
    os.remove(path)
    return p.stdout


def run_push(repo, *args):
    p = subprocess.run([sys.executable, PUSH, "--repo", repo, *args], cwd=repo,
                       capture_output=True, text=True)
    return p.returncode, p.stdout, p.stderr


def main():
    for need, label in ((GATE, "tool/merge_gate.sh"), (LANES, "tool/lanes.txt"),
                        (PUSH, "tool/lane_push.py")):
        if not os.path.isfile(need):
            print("cannot run: %s is missing" % label, file=sys.stderr)
            return 2

    repo = build_repo()
    try:
        good = make_patch(repo)
        b64 = base64.b64encode(good.encode()).decode()

        # 1. a registered lane, applied and committed under its own name.
        rc, out, err = run_push(repo, "--lane", "ci lane", "--branch", "lane/ci-lane/added",
                                "--patch-b64", b64, "--title", "docs: add a file")
        author = ""
        for line in out.splitlines():
            if line.startswith("author="):
                author = line.split("=", 1)[1]
        case("a registered lane is accepted", rc == 0, (err or out).strip()[-200:])
        case("the commit is authored by the lane, not by a generic agent",
             author == "ci lane <ci-lane@lanes.delwaqty.invalid>", author)
        p = subprocess.run(["git", "log", "-1", "--format=%an <%ae>|%s"], cwd=repo,
                           capture_output=True, text=True)
        case("the commit in the repository carries the lane identity",
             p.stdout.strip() == "ci lane <ci-lane@lanes.delwaqty.invalid>|docs: add a file",
             p.stdout.strip())
        p = subprocess.run(["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=repo,
                           capture_output=True, text=True)
        case("the work is on the lane branch", p.stdout.strip() == "lane/ci-lane/added",
             p.stdout.strip())

        # 2. a name the registry does not list.
        rc, out, err = run_push(repo, "--lane", "nobody at all", "--branch", "lane/nobody-at-all/x",
                                "--patch-b64", b64)
        case("an unregistered lane is refused", rc == 2 and "is not a lane in tool/lanes.txt" in out,
             out.strip()[:200])

        # 3. a branch outside the lane's namespace.
        rc, out, err = run_push(repo, "--lane", "ci lane", "--branch", "lane/db-lane/added",
                                "--patch-b64", b64)
        case("a branch under another lane's namespace is refused",
             rc == 2 and "must live under lane/ci-lane/" in out, out.strip()[:200])

        # 4. a patch that does not apply.
        # A patch whose context does not match the base. Written out rather than derived: a
        # mangled copy of a good patch can still apply, and a case that cannot fail proves nothing.
        bad = ("diff --git a/docs/base.txt b/docs/base.txt\n"
               "--- a/docs/base.txt\n"
               "+++ b/docs/base.txt\n"
               "@@ -1 +1 @@\n"
               "-not the base\n"
               "+something else\n")
        rc, out, err = run_push(repo, "--lane", "ci lane", "--branch", "lane/ci-lane/bad",
                                "--patch-file", _write(repo, "bad.patch", bad))
        case("a patch that does not apply is refused", rc == 2 and "does not apply" in out,
             out.strip()[:200])

        # 5. an empty patch.
        rc, out, err = run_push(repo, "--lane", "ci lane", "--branch", "lane/ci-lane/empty",
                                "--patch-b64", base64.b64encode(b"\n").decode())
        case("an empty patch is refused", rc == 2 and "empty" in out, out.strip()[:200])

        # 6. a patch over the size the dispatch input can carry.
        rc, out, err = run_push(repo, "--lane", "ci lane", "--branch", "lane/ci-lane/big",
                                "--patch-b64", "A" * 60001)
        case("an oversized patch is refused by size, not by timing out",
             rc == 2 and "over the 60000" in out, out.strip()[:200])

        # 7. no patch at all.
        rc, out, err = run_push(repo, "--lane", "ci lane", "--branch", "lane/ci-lane/none")
        case("no patch is refused", rc == 2 and "no patch was supplied" in out, out.strip()[:200])

        # 8. the registry answer is the gate's, not this script's: a lane the gate knows and this
        #    script does not hard-code is still accepted.
        rc, out, err = run_push(repo, "--lane", "code reviewer", "--branch",
                                "lane/code-reviewer/added", "--patch-b64", b64)
        case("a second registered lane is accepted through the gate's reader", rc == 0,
             (err or out).strip()[-200:])
    finally:
        shutil.rmtree(repo, ignore_errors=True)

    print("lane push route: %d passed, %d failed" % (passed, failed))
    return 0 if failed == 0 else 1


def _write(repo, name, text):
    path = os.path.join(repo, name)
    with open(path, "w") as f:
        f.write(text)
    return path


if __name__ == "__main__":
    sys.exit(main())
