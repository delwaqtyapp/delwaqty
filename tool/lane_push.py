#!/usr/bin/env python3
"""The lane push route: a patch becomes a branch, committed under the lane that wrote it.

Every lane used to reach the repository through one shared credential, which made one agent the
throat every other lane had to breathe through, and every commit it produced said "Delwaqty Agent".
The second half is the worse one: the merge gate decides who produced a change from a PRODUCED BY
line a human writes, so with one shared identity that line is a claim rather than a fact, and a pull
request that names no producer (like #1749, authored and committed as the generic agent) has nothing
to check it against.

This script is the part of the route that can be tested without a network: it takes a patch, refuses
it unless its author is a lane the registry lists, cuts a branch under that lane's own namespace, and
commits the patch under the lane's name and a lane-scoped address. The workflow
(.github/workflows/lane-push.yml) does the two things that need the network - pushing the branch and
opening the pull request - and it does nothing else, so the refusals below are the whole rule.

Usage:
  lane_push.py --lane "ci lane" --branch lane/ci-lane/verdict-reader \
               --patch-file /tmp/x.patch [--base master] [--title "..."] [--repo .]

Output on success, one key=value per line: branch, commit, subject, lane, author, patch_sha256.
Exit 0 accepted, 2 refused, 3 the repository is not in a state the route can work in.
"""

import argparse
import base64
import binascii
import hashlib
import os
import re
import subprocess
import sys

# The dispatch input is a string in a workflow_dispatch payload, and GitHub caps the whole inputs
# object. 60,000 base64 characters is 45 KB of patch, which covers every patch this repository has
# produced so far (the largest measured was 44 KB) and refuses the rest by name rather than by
# timing out halfway through a checkout.
MAX_B64 = 60000

LANE_ADDRESS_DOMAIN = "lanes.delwaqty.invalid"


def refuse(msg):
    print("REFUSED: " + msg)
    sys.exit(2)


def die(msg):
    print(msg, file=sys.stderr)
    sys.exit(3)


def run(cmd, cwd, check=True, input_text=None):
    p = subprocess.run(cmd, cwd=cwd, text=True, capture_output=True, input=input_text)
    if check and p.returncode != 0:
        die("%s failed (%d): %s" % (" ".join(cmd), p.returncode, (p.stderr or p.stdout).strip()))
    return p


def slug(lane):
    s = lane.strip().lower()
    s = re.sub(r"^delwaqty\s+", "", s)
    s = re.sub(r"[^a-z0-9]+", "-", s).strip("-")
    return s or "lane"


def registry_says_registered(repo, lane):
    """Ask the gate, which is the one reader of tool/lanes.txt.

    A route that parsed the registry itself would be the second reader of the file that decides who
    may produce a change - the defect this repository spent a day closing everywhere else.
    """
    gate = os.path.join(repo, "tool", "merge_gate.sh")
    if not os.path.isfile(gate):
        die("tool/merge_gate.sh is not in %s, so the route cannot ask the registry" % repo)
    p = run(["bash", gate, "--lane-registered", lane], cwd=repo, check=False)
    if p.returncode == 0 and p.stdout.strip() == "registered":
        return True
    if p.returncode == 1:
        return False
    die("the registry check did not answer: exit %d, %s" % (p.returncode, (p.stderr or p.stdout).strip()))


def patch_bytes(args):
    if args.patch_file:
        with open(args.patch_file, "rb") as f:
            raw = f.read()
    else:
        b64 = args.patch_b64.strip()
        if len(b64) > MAX_B64:
            refuse("the patch is %d base64 characters, over the %d a dispatch input can carry. "
                   "Split the change into a smaller patch, or push it from a lane that holds a "
                   "branch credential." % (len(b64), MAX_B64))
        try:
            raw = base64.b64decode(b64, validate=True)
        except (binascii.Error, ValueError):
            refuse("the patch is not valid base64, so nothing can be applied from it")
    if len(raw) > MAX_B64:
        refuse("the patch is %d bytes, over the %d this route accepts in one dispatch. Split it."
               % (len(raw), MAX_B64))
    if not raw.strip():
        refuse("the patch is empty. An empty patch would produce a branch with no change in it, "
               "which reads downstream as a pull request that was pushed and then did nothing")
    return raw


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--lane", required=True)
    ap.add_argument("--branch", required=True)
    ap.add_argument("--base", default="master")
    ap.add_argument("--title", default="")
    ap.add_argument("--patch-file", default="")
    ap.add_argument("--patch-b64", default="")
    ap.add_argument("--repo", default=".")
    args = ap.parse_args()

    if not args.patch_file and not args.patch_b64:
        refuse("no patch was supplied (--patch-file or --patch-b64)")
    repo = os.path.abspath(args.repo)

    lane = args.lane.strip()
    if not lane:
        refuse("no lane was named. A patch with no producing lane is the thing this route exists "
               "to stop producing")
    if not registry_says_registered(repo, lane):
        refuse("'%s' is not a lane in tool/lanes.txt. This route commits under the lane's own name, "
               "so a patch from a name the registry does not list would arrive looking authored and "
               "be unaccountable. Add the lane to the registry first, or name the lane that produced "
               "the change." % lane)

    want_prefix = "lane/%s/" % slug(lane)
    if not args.branch.startswith(want_prefix) or args.branch.startswith("lane/master"):
        refuse("the branch must live under %s so that one lane's route cannot rewrite another "
               "lane's branch, and so that nothing this route pushes can be a name the gate treats "
               "as a protected branch. Got '%s'." % (want_prefix, args.branch))
    if not re.match(r"^lane/[a-z0-9][a-z0-9._/-]*$", args.branch):
        refuse("the branch name '%s' is not a lower-case lane path" % args.branch)

    raw = patch_bytes(args)
    digest = hashlib.sha256(raw).hexdigest()

    # The tree the patch is applied to is the base branch as fetched, never the branch it will land
    # on: a patch that applies on top of another lane's unmerged work is not a patch against master.
    run(["git", "fetch", "-q", "origin", args.base], cwd=repo, check=False)
    base_sha = run(["git", "rev-parse", "origin/%s" % args.base], cwd=repo).stdout.strip()
    run(["git", "checkout", "-q", "-B", args.branch, base_sha], cwd=repo)

    apply_ = run(["git", "apply", "--index", "--whitespace=nowarn", "-"], cwd=repo,
                 check=False, input_text=raw.decode("utf-8", "replace"))
    if apply_.returncode != 0:
        refuse("the patch does not apply to %s at %s: %s"
               % (args.base, base_sha[:12], (apply_.stderr or apply_.stdout).strip().splitlines()[:4]))

    staged = run(["git", "diff", "--cached", "--name-only"], cwd=repo).stdout.strip()
    if not staged:
        refuse("the patch applied but staged no change, so the branch would be identical to %s"
               % args.base)

    subject = args.title.strip()
    if not subject:
        for line in raw.decode("utf-8", "replace").splitlines():
            if line.lower().startswith("subject:"):
                subject = line.split(":", 1)[1].strip()
                break
    if not subject:
        subject = "lane push: %s" % lane

    author_name = lane
    author_email = "%s@%s" % (slug(lane), LANE_ADDRESS_DOMAIN)
    message = "%s\n\nLane: %s\nPatch-SHA256: %s\n" % (subject, lane, digest)
    run_id = os.environ.get("GITHUB_RUN_ID", "")
    if run_id:
        message += "Route-Run: %s\n" % run_id

    env = dict(os.environ,
               GIT_AUTHOR_NAME=author_name, GIT_AUTHOR_EMAIL=author_email,
               GIT_COMMITTER_NAME=author_name, GIT_COMMITTER_EMAIL=author_email)
    c = subprocess.run(["git", "commit", "-q", "-F", "-"], cwd=repo, text=True,
                       capture_output=True, input=message, env=env)
    if c.returncode != 0:
        die("the commit failed: %s" % (c.stderr or c.stdout).strip())
    sha = run(["git", "rev-parse", "HEAD"], cwd=repo).stdout.strip()

    print("branch=%s" % args.branch)
    print("commit=%s" % sha)
    print("subject=%s" % subject)
    print("lane=%s" % lane)
    print("author=%s <%s>" % (author_name, author_email))
    print("patch_sha256=%s" % digest)
    return 0


if __name__ == "__main__":
    sys.exit(main())
