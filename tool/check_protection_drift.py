#!/usr/bin/env python3
"""Compare the live branch protection on master with the committed expectation.

Why this exists is written in tool/protection_expected.json, and it is the short version of a
real morning: the required-context list was edited twice to land two reviewed pull requests, and
the only evidence that it had been edited and restored was a handful of API reads taken by hand.
A protection edit is a legitimate act when it is deliberate and documented - and it is invisible
afterwards unless something compares the configuration to what it is supposed to be.

This check reads /branches/<branch>/protection/required_status_checks and reports any difference
from the file: a context added, a context removed, a context renamed, or strict turned off. It
does not judge whether the change was right. It says the configuration is not what the repository
says it is, which is the one thing a reviewer cannot see for themselves.

Exit 0 on a match, 1 on any difference, 2 on a read that could not be made - an unreadable
configuration is not a passing one.
"""

import json
import os
import sys
import urllib.error
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EXPECTED = os.path.join(ROOT, "tool", "protection_expected.json")


def read_expected():
    with open(EXPECTED, encoding="utf-8") as fh:
        return json.load(fh)


def read_live(repo, branch, token):
    url = "https://api.github.com/repos/%s/branches/%s/protection/required_status_checks" % (repo, branch)
    req = urllib.request.Request(url, headers={
        "Authorization": "Bearer %s" % token,
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    })
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            return json.loads(resp.read().decode("utf-8")), None
    except urllib.error.HTTPError as exc:
        return None, "HTTP %s: %s" % (exc.code, exc.read().decode("utf-8", "replace")[:400])
    except Exception as exc:  # transport, DNS, timeout
        return None, "read failed: %s" % exc


def main(argv):
    repo = os.environ.get("GITHUB_REPOSITORY") or (argv[1] if len(argv) > 1 else "")
    token = os.environ.get("GITHUB_TOKEN", "")
    if not repo:
        print("::error::no repository: set GITHUB_REPOSITORY or pass it as the first argument")
        return 2
    if not token:
        print("::error::no token: set GITHUB_TOKEN")
        return 2

    expected = read_expected()
    live, error = read_live(repo, expected["branch"], token)
    if error:
        print("::error::could not read the protection on %s: %s" % (expected["branch"], error))
        return 2

    problems = []
    want_ctx = list(expected["contexts"])
    got_ctx = list(live.get("contexts") or [])
    missing = [c for c in want_ctx if c not in got_ctx]
    extra = [c for c in got_ctx if c not in want_ctx]
    if missing:
        problems.append("required context(s) missing from the live protection: %s" % ", ".join(missing))
    if extra:
        problems.append("required context(s) in the live protection that the repository does not expect: %s" % ", ".join(extra))
    if bool(live.get("strict")) != bool(expected["strict"]):
        problems.append("strict is %s live and %s in tool/protection_expected.json"
                        % (bool(live.get("strict")), bool(expected["strict"])))

    print("expected: strict=%s contexts=%s" % (expected["strict"], sorted(want_ctx)))
    print("live:     strict=%s contexts=%s" % (bool(live.get("strict")), sorted(got_ctx)))
    if not problems:
        print("PASS  the protection on %s is what tool/protection_expected.json says it is" % expected["branch"])
        return 0
    for problem in problems:
        print("::error::%s" % problem)
    print("FAIL  the protection on %s is not what the repository says it is. If the change was "
          "deliberate, change tool/protection_expected.json in the same pull request and say why; "
          "if it was not, this is the alarm." % expected["branch"])
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
