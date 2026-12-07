#!/usr/bin/env python3
"""Migration number guard: no two files in supabase/migrations/ share a number,
and no two files in supabase/tests/ share one either.

The number is the leading digits of the filename before the first underscore,
plus any letters attached to them: 863_foo.sql is 863, 424a_foo.sql is 424a and
424b_foo.sql is 424b, and 0863_foo.sql is 863 again.

What this does NOT report: a migration numbered below the highest number on
master. That is not a duplicate, it is the merge-time rule working, and a guard
that fired on it would turn every open PR numbered under master's high-water
red for being correct.

What it does report: two files in the same tree that would both land in
supabase/migrations under one number. That collision the merge-time rule cannot
settle on its own - both files survive the merge and the chain applies two
migrations under one number in filename order.

What this does NOT check, and why: test filenames. This guard used to police
them too, against an allowlist of numbers that already collided. That rule cannot
tell the two cases apart. Two files claiming one migration number is a defect; a
migration with several suites is design, and supabase/tests/983 has seven by
intent - one per writer - while eleven other numbers collide the same way. The
rule fired on the second case and called it the first, on twelve numbers that
were all legitimate. A filename in supabase/tests/ is descriptive; the number in
supabase/migrations/ is ordering. One rule cannot police both.

If a test-number check ever comes back, it has to allow many suites per
migration number and catch only a genuine duplicate. tool/test_number_collisions.txt
is kept, emptied, with that note in it.
"""

import argparse
import json
import os
import re
import sys
import tempfile
import urllib.request
from pathlib import Path

NUMBER_RE = re.compile(r"^(\d+)([A-Za-z]*)_")

MERGE_RULE = """
Migration numbers are assigned at merge time, by whoever merges, in merge order:
the highest number on live master plus one, skipping numbers already claimed by
open PRs. Same rule as ADRs, for the same reason.

A PR body that says "this is 820" is telling you what the file is called today,
not what it will be called on master - the rename is part of the merge. Two open
PRs claiming one number is not a conflict to resolve; neither keeps it.

This guard fires only on two files that would both exist in supabase/migrations
after the merge. A file numbered below master's high-water mark is not a
duplicate and is not reported.
"""


def number_key(name):
    """Return a comparable key for a migration filename, or None if it has none."""
    m = NUMBER_RE.match(name)
    if not m:
        return None
    return (int(m.group(1)), m.group(2).lower())


def scan(directory):
    """Return (duplicates, skipped). duplicates maps key -> sorted filenames."""
    seen = {}
    skipped = []
    for path in sorted(Path(directory).iterdir()):
        if not path.is_file() or not path.name.endswith(".sql"):
            skipped.append(path.name)
            continue
        key = number_key(path.name)
        if key is None:
            skipped.append(path.name)
            continue
        seen.setdefault(key, []).append(path.name)
    duplicates = {k: v for k, v in seen.items() if len(v) > 1}
    return duplicates, skipped


def collisions(claims):
    """Numbers claimed by more than one open pull request.

    claims maps a number key to [(pr, filename)]. One PR claiming a number is not
    a collision, and a number that only exists on master is not either: a PR
    numbered below master's high-water is the merge-time rule working.
    """
    out = {}
    for key, owners in claims.items():
        if len({pr for pr, _name in owners}) > 1:
            out[key] = owners
    return out


def collisions_for(claims, self_pr):
    """Only the collisions this pull request is part of.

    A collision elsewhere is not this PR's failure, and failing every PR for it
    would make the check noise that people learn to ignore.
    """
    return {key: owners for key, owners in collisions(claims).items()
            if self_pr in {pr for pr, _name in owners}}


def _pages(url, token):
    """Every item of a paginated GitHub list endpoint."""
    while url:
        req = urllib.request.Request(url, headers={
            'Authorization': f'Bearer {token}',
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'delwaqty-migration-number-guard',
        })
        with urllib.request.urlopen(req, timeout=30) as resp:
            body = json.load(resp)
            link = resp.headers.get('Link') or ''
        for item in body:
            yield item
        url = None
        for part in link.split(','):
            if 'rel="next"' in part and '<' in part and '>' in part:
                url = part.split('<', 1)[1].split('>', 1)[0].strip()


# Pull requests that must never be merged, whatever they claim. Recorded by
# number rather than by pattern: a shape-based exception becomes a documented way
# around the rule, which is the opposite of what this check is for.
NEVER_MERGE = {
    935,                                    # diagnostic only: #924's content with 425's quarantine line removed
    892, 708, 896,
    694, 695, 696, 697, 699, 701, 702, 703, 513,
}

# Numbers two pull requests hold on purpose, by recorded instruction. Not a
# collision: nothing to renumber, and saying so is better than silence.
STACKED = {
    960: (922, 923),                        # #923 stacks on #922; the signature check makes apply order safe
}


def open_pr_claims(repo, token, api='https://api.github.com', log=sys.stderr):
    """Every migration number claimed by an open pull request, and by whom.

    Returns (claims, prs): claims maps a number key to [(pr_number, filename)],
    prs maps a pull request number to the fields that decide who owns a number.
    """
    prs = list(_pages(f'{api}/repos/{repo}/pulls?state=open&per_page=100', token))
    print(f'migration number guard: reading {len(prs)} open pull request(s)', file=log)
    meta = {pr['number']: pr for pr in prs}
    claims = {}
    for pr in prs:
        for f in _pages(f'{api}/repos/{repo}/pulls/{pr["number"]}/files?per_page=100', token):
            name = f.get('filename', '')
            if not name.startswith('supabase/migrations/') or f.get('status') == 'removed':
                continue
            key = number_key(Path(name).name)
            if key:
                claims.setdefault(key, []).append((pr['number'], name))
    return claims, meta


def owner_of(owners, meta):
    """The claimant that owns the number: earliest created_at among the eligible.

    Eligible means alive - open, not a draft, not on the never-merge list. An
    abandoned or superseded pull request that opened first must not hold a number
    forever and block the branch that is actually going to land.
    """
    eligible = [n for n in owners
                if n not in NEVER_MERGE and not meta.get(n, {}).get('draft', False)]
    if not eligible:
        return None, 'no eligible claimant: every one is a draft or on the never-merge list'
    winner = min(eligible, key=lambda n: (meta.get(n, {}).get('created_at', ''), n))
    return winner, 'earliest created_at among open, non-draft pull requests not on the never-merge list'


def check_open_prs(repo, token, api='https://api.github.com', out=sys.stdout,
                   self_pr=None):
    """Name the owner of each contested number, and who has to renumber.

    The half the tree check cannot do: a number that is free on master is
    invisible in every other branch, so every lane numbering against the tree it
    can see will collide with a lane that numbered first. Only a query over the
    open pull requests sees it.

    A number is claimed by the first branch to open a pull request; every other
    branch holding it renumbers before it can merge. Reporting a duplicate without
    saying who owns it leaves two lanes to argue, so this names the owner, the
    rule that produced the owner, and the branches that must move.
    """
    try:
        claims, meta = open_pr_claims(repo, token, api=api)
    except Exception as exc:                                  # noqa: BLE001
        print('migration number guard: cannot read the open pull requests '
              f'({exc.__class__.__name__}: {exc}), so this check did not run and '
              'cannot report a pass', file=out)
        return 1
    found = collisions(claims)
    if not found:
        print('migration number guard: ok, no two open pull requests claim one '
              'migration number', file=out)
        return 0
    if self_pr is None:
        print('migration number guard: this run was not told which pull request '
              "it is, so it cannot say whether this PR owns its number and cannot "
              'report a pass', file=out)
        print(MERGE_RULE, file=out)
        return 1

    blocked = []
    for key in sorted(found):
        owners = sorted({pr for pr, _name in found[key]})
        if STACKED.get(key) == tuple(owners):
            detail = ', '.join(f'#{pr} {name}' for pr, name in sorted(found[key]))
            print(f'migration number guard: number {render(key)} is held by a '
                  f'recorded stack, not a collision: {detail}', file=out)
            continue
        winner, why = owner_of(owners, meta)
        detail = ', '.join(f'#{pr} {name}' for pr, name in sorted(found[key]))
        print(f'migration number guard: {len(owners)} open pull requests claim '
              f'number {render(key)}: {detail}', file=out)
        if winner is None:
            print(f'  {why}', file=out)
            continue
        renumber = [n for n in owners if n != winner]
        print(f'  owner: #{winner} ({why})', file=out)
        if renumber:
            print('  must renumber: ' + ', '.join(f'#{n}' for n in renumber), file=out)
        if self_pr == winner:
            continue
        if self_pr in renumber:
            blocked.append(key)

    if not blocked:
        print(f'migration number guard: ok for #{self_pr} - it owns every number '
              'it claims, or the numbers it shares are stacked by design', file=out)
        return 0
    print('migration number guard: #%s must renumber %s before it can merge'
          % (self_pr, ', '.join(render(k) for k in blocked)), file=out)
    print(MERGE_RULE, file=out)
    return 1


def render(key):
    number, letters = key
    return f"{number}{letters}" if letters else str(number)


def check(directory, out=sys.stdout):
    duplicates, skipped = scan(directory)
    if skipped:
        print(
            "migration number guard: %d file(s) carry no number and were not checked: %s"
            % (len(skipped), ", ".join(skipped)),
            file=out,
        )
    if not duplicates:
        print("migration number guard: ok, no two migrations share a number", file=out)
        return 0
    for key in sorted(duplicates):
        names = duplicates[key]
        print(
            "migration number guard: %d files claim number %s: %s"
            % (len(names), render(key), ", ".join(names)),
            file=out,
        )
    print(MERGE_RULE, file=out)
    return 1


def self_test():
    cases = [
        ("two files, one number", ["100_a.sql", "100_b.sql"], 1),
        ("leading zeros are the same number", ["0100_a.sql", "100_b.sql"], 1),
        ("distinct numbers", ["100_a.sql", "101_b.sql"], 0),
        ("letter suffixes are distinct numbers", ["424a_x.sql", "424b_y.sql"], 0),
        ("below master's high-water is not a duplicate", ["050_a.sql", "900_b.sql"], 0),
        ("non-sql files are skipped", ["SUPERSEDED.txt", "100_a.sql"], 0),
        ("a suffix after the number does not make it unique", ["100_a.sql", "100_a_v2.sql"], 1),
    ]
    failures = 0
    for label, names, expected in cases:
        with tempfile.TemporaryDirectory() as tmp:
            for name in names:
                (Path(tmp) / name).write_text("-- test\n", encoding="utf-8")
            got = check(tmp, out=open("/dev/null", "w"))
            status = "ok" if got == expected else "FAIL"
            if got != expected:
                failures += 1
            print("self-test %s: %s (expected %d, got %d)" % (status, label, expected, got))
    claim_cases = [
        ("one PR claiming a number is not a collision",
         {(961, ""): [(917, "a.sql")]}, 0),
        ("two PRs claiming one number is",
         {(961, ""): [(917, "a.sql"), (921, "b.sql")]}, 1),
        ("two files in one PR are not two claimants",
         {(961, ""): [(917, "a.sql"), (917, "b.sql")]}, 0),
        ("letter suffixes stay distinct",
         {(424, "a"): [(1, "x.sql")], (424, "b"): [(2, "y.sql")]}, 0),
    ]
    owner_cases = [
        ("earliest created_at owns the number",
         {1: {'created_at': '2026-12-06T10:00:00Z'}, 2: {'created_at': '2026-12-06T11:00:00Z'}},
         [1, 2], 1),
        ("a draft that opened first does not own it",
         {1: {'created_at': '2026-12-06T10:00:00Z', 'draft': True}, 2: {'created_at': '2026-12-06T11:00:00Z'}},
         [1, 2], 2),
        ("a never-merge PR that opened first does not own it",
         {935: {'created_at': '2026-12-06T09:00:00Z'}, 2: {'created_at': '2026-12-06T11:00:00Z'}},
         [935, 2], 2),
        ("nothing eligible means no owner rather than a made-up one",
         {935: {'created_at': '2026-12-06T09:00:00Z'}}, [935], None),
    ]
    for label, meta, owners, expected in owner_cases:
        got, _why = owner_of(owners, meta)
        status = "ok" if got == expected else "FAIL"
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %r, got %r)" % (status, label, expected, got))
    self_pr_cases = [
        ("a collision this PR is part of is counted against it",
         {(961, ""): [(917, "a.sql"), (921, "b.sql")]}, 917, 1),
        ("...and one it is not part of is not",
         {(961, ""): [(917, "a.sql"), (921, "b.sql")]}, 700, 0),
        ("a number only this PR claims is nobody's collision",
         {(966, ""): [(917, "a.sql")]}, 917, 0),
    ]
    for label, claims, self_pr, expected in self_pr_cases:
        got = len(collisions_for(claims, self_pr))
        status = "ok" if got == expected else "FAIL"
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)" % (status, label, expected, got))
    for label, claims, expected in claim_cases:
        got = len(collisions(claims))
        status = "ok" if got == expected else "FAIL"
        if got != expected:
            failures += 1
        print("self-test %s: %s (expected %d, got %d)" % (status, label, expected, got))
    if failures:
        print("self-test: %d case(s) wrong" % failures)
        return 1
    print("self-test: %d migration cases ok" % len(cases))
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dir", default="supabase/migrations")
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--open-prs", metavar="OWNER/REPO",
                        help="also fail when two open pull requests add one number")
    parser.add_argument("--self-pr", type=int, default=None,
                        help="the pull request this run belongs to; only a "
                             "collision it is part of fails the check")
    parser.add_argument("--token", default=os.environ.get("GITHUB_TOKEN", ""))
    parser.add_argument("--api", default="https://api.github.com")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    status = check(args.dir)
    if args.open_prs:
        if not args.token:
            print("migration number guard: --open-prs needs a token, so this "
                  "check did not run and cannot report a pass")
            return 1
        status = max(status, check_open_prs(args.open_prs, args.token, api=args.api,
                                            self_pr=args.self_pr))
    return status


if __name__ == "__main__":
    sys.exit(main())
