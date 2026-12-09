#!/usr/bin/env python3
"""Scope gate: a GO covers paths, not a pull request.

Every other rule in the merge path asks whether a verdict exists. This one asks what the
verdict is about, which is the question that separates "a lane read this" from "a lane read
part of this".

A verdict is the reviewer's four-line marker:

    HEAD: <full 40-char sha>
    VERDICT: GO | HOLD
    SCOPE: full | delta | subset
    COVERS: all | <repo-relative paths or globs, comma-separated>

The merge is permitted when the union of COVERS across the GO verdicts covers every path in
the pull request's diff against the merge target.

  SCOPE full    contributes every path in the diff
  SCOPE delta   contributes the paths that changed between that verdict's HEAD and the merge head
  SCOPE subset  contributes the paths and globs its COVERS line names
  no COVERS     contributes nothing: a subset with an empty set, not a full one

A verdict replaces a lane's judgement; it never shrinks the set of files anyone has read at that
head. So the LAST marker at the merge head decides GO or HOLD - a HOLD followed by a GO at one sha
is a GO, and a GO followed by a HOLD at one sha is a HOLD - while the COVERS lines of every GO at
that head are unioned. A later GO naming a strict subset of an earlier one therefore adds nothing
and takes nothing away, and the paths it leaves out are printed as kept by the union rather than
silently dropped. This was a real refusal: the security lane posted a GO at a head where the code
lane's GO already carried SCOPE full, its COVERS line was prose rather than paths, and a gate that
read only the last marker reported 0 of 3 covered on a diff two lanes had read.

What this proves: every path in the diff is named by a GO that covers it.
What it does not prove: that the lane read the lines it covered. A COVERS line is the
reviewer's claim about its own work, and nothing here can check a claim.

Exit codes:
    0  every path in the diff is covered
    1  a path is not covered (the refusal)
    2  the inputs could not be read (no token, no pull request number, an unreadable answer)
    8  a HOLD verdict at the merge head
    9  a path is not covered, reported by the fixture mode's caller-facing path
   10  a prose GO on a diff wider than the bound

Usage:
    python3 tool/scope_gate.py --pr N --head SHA [--repo owner/name] [--login LOGIN]
    python3 tool/scope_gate.py --self-test
"""
import argparse
import json
import os
import re
import subprocess
import sys
import urllib.request

API = "https://api.github.com"
PROSE_BOUND = 10


def field(body, name):
    for line in body.split("\n"):
        s = line.strip().lstrip("*_ ").strip()
        if s.upper().startswith(name + ":"):
            v = s.split(":", 1)[1].strip()
            # Strip markdown emphasis only when it is on both ends. Stripping "*" on one
            # end would eat the glob in "COVERS: supabase/tests/*" and turn a covering
            # verdict into one that covers nothing.
            for m in ("**", "__", "*", "_"):
                if len(v) > 2 * len(m) and v.startswith(m) and v.endswith(m):
                    v = v[len(m):-len(m)].strip()
                    break
            return v
    return None


def glob_hit(names, paths):
    hit = set()
    for n in names:
        if n.endswith("*"):
            pre = n.rstrip("*").rstrip("/")
            hit |= {p for p in paths if p.startswith(pre)}
        else:
            hit |= {p for p in paths if p == n}
    return hit


def decide(paths, comments, head, login, changed_between=None):
    """Pure decision. comments: [{login, body, url, created_at}]. Returns (code, lines)."""
    out = []
    paths = list(paths)
    mine = [c for c in comments
            if not c["login"].endswith("[bot]")
            and c["login"] == login
            and (field(c["body"], "HEAD") or "").lower() == head.lower()
            and field(c["body"], "VERDICT")]
    mine.sort(key=lambda c: c["created_at"])
    # A marker later at the same head supersedes an earlier one, so a HOLD answered by a GO at
    # one sha is a GO. Only the LAST marker decides HOLD; the COVERS lines of every GO at this
    # head are unioned, because two lanes covering different halves of a diff is a covered diff.
    # Every marker is visited: GOs at this head union their COVERS, and a HOLD that a later
    # marker answered is printed and contributes nothing.
    keep = list(comments)
    if mine:
        out.append("LAST VERDICT at this head: %s (%s, %s)"
                   % (mine[-1]["url"], field(mine[-1]["body"], "VERDICT"), mine[-1]["created_at"]))
        for c in mine[:-1]:
            out.append("SUPERSEDED at this head: %s (%s, %s)"
                       % (c["url"], field(c["body"], "VERDICT"), c["created_at"]))
        if (field(mine[-1]["body"], "VERDICT") or "").upper().startswith("HOLD"):
            out.append("SCOPE GATE: HOLD verdict at this head: %s" % mine[-1]["url"])
            return 8, out

    covered, saw_marker, prose = set(), False, []
    latest_hit = None
    for c in keep:
        if c["login"].endswith("[bot]"):
            continue
        body, url = c["body"], c["url"]
        if c["login"] != login:
            out.append("%s: verdict-form comment from %s, not an accepted verdict author - ignored"
                       % (url, c["login"]))
            continue
        vhead, verdict = field(body, "HEAD"), field(body, "VERDICT")
        if vhead and verdict and vhead.lower() == head.lower():
            saw_marker = True
            if verdict.upper().startswith("HOLD"):
                out.append("%s: HOLD at this head, superseded by a later marker" % url)
                continue
            scope = (field(body, "SCOPE") or "").lower()
            covers = field(body, "COVERS")
            if not covers:
                out.append("%s: GO with no COVERS line - covers nothing (subset, empty set)" % url)
                continue
            if covers.strip().lower() == "all" or scope == "full":
                hit = set(paths)
                out.append("%s: SCOPE %s COVERS all - covers every path" % (url, scope or "unstated"))
            elif scope == "delta":
                d = set(changed_between(vhead, head) if changed_between else [])
                hit = d & set(paths)
                out.append("%s: delta verdict - covers %d path(s) changed since %s" % (url, len(hit), vhead[:9]))
            else:
                names = [x.strip().strip("`").strip() for x in covers.split(",") if x.strip()]
                hit = glob_hit(names, paths)
                out.append("%s: subset verdict - names %d, covers %d path(s) in this diff" % (url, len(names), len(hit)))
            covered |= hit
            if mine and url == mine[-1]["url"]:
                latest_hit = set(hit)
        elif vhead and verdict:
            if verdict.upper().startswith("GO") and (field(body, "SCOPE") or "").lower() == "delta":
                d = set(changed_between(vhead, head) if changed_between else [])
                covered |= d & set(paths)
                out.append("%s: delta verdict at %s - contributes %d path(s)" % (url, vhead[:9], len(d & set(paths))))
            else:
                out.append("%s: verdict at %s (not this head) - contributes nothing; a verdict covers the head it names"
                           % (url, vhead[:9]))

    if not saw_marker:
        for c in comments:
            if c["login"].endswith("[bot]") or c["login"] != login:
                continue
            if head in c["body"] and re.search(r"(?mi)^\s*(VERDICT\s*:?\s*)?GO\b", c["body"]):
                prose.append(c["url"])
        if prose:
            if len(paths) > PROSE_BOUND:
                out.append("PROSE FALLBACK: %s - would cover all, but the PR diff is %d paths (bound is %d)"
                           % (prose[-1], len(paths), PROSE_BOUND))
                out.append("  REFUSED: a prose GO is not accepted on a diff wider than ten paths - ask Main")
                return 10, out
            covered |= set(paths)
            out.append("PROSE FALLBACK: %s - treated as SCOPE full, COVERS all (%d path(s), at or below the bound)"
                       % (prose[-1], len(paths)))

    if latest_hit is not None:
        kept = sorted(set(paths) & covered - latest_hit)
        if kept:
            out.append("  KEPT BY THE UNION: %s - covered by an earlier GO at this head and not named "
                       "by the latest, because a verdict replaces a lane's judgement and never shrinks "
                       "the set of files anyone has read" % ", ".join(kept[:20]))
    uncovered = sorted(set(paths) - covered)
    out.append("SCOPE GATE: PR diff has %d path(s); covered %d; uncovered %d"
               % (len(paths), len(covered), len(uncovered)))
    for n in out[:0]:
        pass
    if uncovered:
        out.append("  UNCOVERED: " + ", ".join(uncovered[:20]) + (" ..." if len(uncovered) > 20 else ""))
        out.append("SCOPE GATE: the verdict does not cover the diff - abort")
        return 1, out
    out.append("SCOPE GATE: every path in the diff is covered")
    return 0, out


# ---------------------------------------------------------------- live mode
def http(url, token):
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + token,
                                               "Accept": "application/vnd.github+json"})
    with urllib.request.urlopen(req) as r:
        return json.load(r)


def paged(url, token):
    out, page = [], 1
    while True:
        chunk = http(url + ("&" if "?" in url else "?") + "per_page=100&page=%d" % page, token)
        if not chunk:
            return out
        out += chunk
        if len(chunk) < 100:
            return out
        page += 1


def live(args):
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("TOKEN") or ""
    if not token:
        print("REFUSED: no GITHUB_TOKEN or TOKEN in the environment, so the verdicts and the diff cannot be read")
        return 2
    if not args.pr or not args.head:
        print("REFUSED: --pr and --head are both required")
        return 2
    repo = args.repo or os.environ.get("GITHUB_REPOSITORY", "delwaqtyapp/delwaqty")
    api = "%s/repos/%s" % (API, repo)
    try:
        paths = [f["filename"] for f in paged(api + "/pulls/%s/files" % args.pr, token)]
        raw = paged(api + "/issues/%s/comments" % args.pr, token)
    except Exception as e:
        print("REFUSED: could not read the pull request from the API: %s" % str(e)[:200])
        return 2
    comments = [{"login": c["user"]["login"], "body": c.get("body") or "",
                 "url": c.get("html_url") or "", "created_at": c.get("created_at") or ""}
                for c in raw]

    def changed_between(a, b):
        try:
            return [f["filename"] for f in http("%s/compare/%s...%s" % (api, a, b), token).get("files", [])]
        except Exception:
            return []

    code, lines = decide(paths, comments, args.head, args.login, changed_between)
    for line in lines:
        print(line)
    return code


# ---------------------------------------------------------------- self-test
def self_test():
    H = "a" * 40
    cases = []

    def v(verdict, scope, covers, head=H, login="delwaqtyapp", url="u", at="1"):
        body = "HEAD: %s\nVERDICT: %s\nSCOPE: %s\nCOVERS: %s" % (head, verdict, scope, covers)
        return {"login": login, "body": body, "url": url, "created_at": at}

    three = ["a.sql", "b.sql", "c.sql"]
    cases.append(("a GO naming a narrower scope than the diff is refused", three,
                  [v("GO", "subset", "a.sql")], 1, "UNCOVERED"))
    cases.append(("two GOs whose union covers the diff pass", three,
                  [v("GO", "subset", "a.sql, b.sql", url="u1", at="1"),
                   v("GO", "subset", "c.sql", url="u2", at="2")], 0, "every path in the diff is covered"))
    cases.append(("a GO with no COVERS line covers nothing", three,
                  [v("GO", "subset", "")], 1, "no COVERS line"))
    cases.append(("COVERS all on a full scope passes", three, [v("GO", "full", "all")], 0, "covers every path"))
    cases.append(("a HOLD at the merge head refuses", three, [v("HOLD", "full", "all")], 8, "HOLD verdict"))
    cases.append(("a HOLD then a GO at the same head is a GO", three,
                  [v("HOLD", "full", "all", url="u1", at="1"),
                   v("GO", "full", "all", url="u2", at="2")], 0, "SUPERSEDED"))
    cases.append(("a GO then a HOLD at the same head is a HOLD", three,
                  [v("GO", "full", "all", url="u1", at="1"),
                   v("HOLD", "full", "all", url="u2", at="2")], 8, "HOLD verdict"))
    cases.append(("a glob covers the paths under it", ["supabase/tests/x.sql"],
                  [v("GO", "subset", "supabase/tests/*")], 0, "covers 1 path"))
    cases.append(("a GO at another head contributes nothing", three,
                  [v("GO", "full", "all", head="b" * 40)], 1, "not this head"))
    cases.append(("a verdict from another login is ignored", three,
                  [v("GO", "full", "all", login="someone-else")], 1, "not an accepted verdict author"))
    # A verdict replaces a lane's judgement, never the set of files read at that head. The
    # security lane posted a GO whose COVERS was prose after the code lane's SCOPE full, and a
    # gate that let the later marker decide reported 0 of 3 covered on a diff both lanes had read.
    cases.append(("a later GO naming a strict subset does not shrink the coverage", three,
                  [v("GO", "full", "all", url="u1", at="1"),
                   v("GO", "subset", "a.sql", url="u2", at="2")], 0, "KEPT BY THE UNION: b.sql, c.sql"))
    # The control: with nothing behind it, the same subset verdict is the ordinary refusal, and
    # the refusal names the paths nobody covered. A full GO at another head does not stand in.
    cases.append(("a subset GO with no covering verdict behind it names the uncovered paths", three,
                  [v("GO", "full", "all", head="b" * 40, url="u1", at="1"),
                   v("GO", "subset", "a.sql", url="u2", at="2")], 1, "UNCOVERED: b.sql, c.sql"))
    cases.append(("a prose GO is full on a small diff", three,
                  [{"login": "delwaqtyapp", "body": "GO at %s" % H, "url": "u", "created_at": "1"}],
                  0, "PROSE FALLBACK"))
    wide = ["f%02d.sql" % i for i in range(11)]
    cases.append(("a prose GO is refused on a diff wider than ten", wide,
                  [{"login": "delwaqtyapp", "body": "GO at %s" % H, "url": "u", "created_at": "1"}],
                  10, "wider than ten"))

    fails = 0
    for name, paths, comments, want, want_text in cases:
        code, lines = decide(paths, comments, H, "delwaqtyapp")
        text = "\n".join(lines)
        ok = code == want and want_text in text
        print("%s  %s (exit %d, wanted %d)" % ("PASS" if ok else "FAIL", name, code, want))
        if not ok:
            fails += 1
            print("      wanted to find: %s" % want_text)
            print("      got: %s" % text.replace("\n", " | ")[:400])
    print("self-test: %d case(s), %d wrong" % (len(cases), fails))
    return 0 if fails == 0 else 1


def main(argv):
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("--pr")
    ap.add_argument("--head")
    ap.add_argument("--repo")
    ap.add_argument("--login", default=os.environ.get("VERDICT_LOGIN", "delwaqtyapp"))
    ap.add_argument("--self-test", action="store_true")
    a = ap.parse_args(argv)
    if a.self_test:
        return self_test()
    return live(a)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
