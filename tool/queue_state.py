#!/usr/bin/env python3
"""Print the state of every open pull request against master, as of one instant.

Why this exists: numbers about the queue were being assembled from reads taken at
different moments and presented as if they were simultaneous. A pull request was
reported as "32 commits behind master" while it was already closed. Every figure in
this output comes from one run, master's sha is read once and every "behind" figure
is measured against that one commit, and the read instant is printed at the top.

The discipline that matters more than the shape of the output: a field that could
not be read prints as UNREAD with the reason. It never prints as empty, zero or
false, because "0 behind" from a failed API call is the defect this is meant to
remove, not a cosmetic wart.

Usage:  GITHUB_TOKEN=... python3 tool/queue_state.py
        REPO=owner/name GITHUB_TOKEN=... python3 tool/queue_state.py

Exit codes:
  0  every open pull request the API says exists was read, and every field in the
     report was read
  1  the number of pull requests read disagrees with the number the API says exist
     (a truncated or failed page cannot look complete)
  2  some field could not be read; the report is printed and names each one
  3  could not run at all: no token, or master could not be read
"""
import concurrent.futures
import datetime
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

REPO = os.environ.get('REPO', 'delwaqtyapp/delwaqty')
# How many pull requests this run will read. A run that reads everything and times
# out produces nothing; a capped run that says exactly what it skipped is an honest
# artifact. Set CAP=0 to read every one.
CAP = int(os.environ.get('CAP', '40'))
API = 'https://api.github.com'
TOKEN = os.environ.get('GITHUB_TOKEN', '')


class Unread(object):
    """A field that could not be read. Renders as UNREAD plus the reason."""

    def __init__(self, reason):
        self.reason = reason

    def __str__(self):
        return 'UNREAD (%s)' % self.reason


def now():
    return datetime.datetime.now().astimezone()


def iso(ts):
    return ts.isoformat(timespec='seconds')


class ApiError(Exception):
    pass


def api(path, token, want_headers=False):
    """GET a path. Raises ApiError with the API's own words on any failure."""
    url = path if path.startswith('http') else API + path
    req = urllib.request.Request(url)
    req.add_header('Accept', 'application/vnd.github+json')
    req.add_header('X-GitHub-Api-Version', '2022-11-28')
    if token:
        req.add_header('Authorization', 'Bearer ' + token)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            body = json.loads(r.read().decode('utf-8'))
            return (body, r.headers) if want_headers else body
    except urllib.error.HTTPError as e:
        detail = ''
        try:
            detail = json.loads(e.read().decode('utf-8')).get('message', '')
        except Exception:
            pass
        raise ApiError('HTTP %s %s%s' % (e.code, path, (': ' + detail) if detail else ''))
    except urllib.error.URLError as e:
        raise ApiError('%s %s' % (getattr(e, 'reason', e), path))


def paged(path, token):
    """Every item of a list endpoint, following pages until one comes back short.

    Returns (items, complete, reason). complete is False when a page failed, so a
    truncated read can never be presented as a whole list.
    """
    items, page = [], 1
    while True:
        sep = '&' if '?' in path else '?'
        try:
            chunk = api('%s%sper_page=100&page=%d' % (path, sep, page), token)
        except ApiError as e:
            return items, False, str(e)
        if not isinstance(chunk, list):
            return items, False, 'endpoint did not return a list'
        items.extend(chunk)
        if len(chunk) < 100:
            return items, True, ''
        page += 1


VERDICT_GO = re.compile(r'^VERDICT:\s*GO\s*$', re.M)
HEAD_LINE = re.compile(r'^HEAD:\s*([0-9a-f]{7,40})\s*$', re.M)
APPROVED_BY = re.compile(r'^APPROVED BY:\s*(.+?)\s*$', re.M)
RUN_ID = re.compile(r'/actions/runs/(\d+)')


def goes_for(head, comments):
    """GO verdicts in these comments that name this head.

    A verdict counts when one comment carries VERDICT: GO, a HEAD line whose sha is
    this head (full sha, or a prefix of at least 7 characters), and an APPROVED BY
    line. A GO at another head is not counted here and is reported as such.
    """
    naming, other = [], 0
    for c in comments:
        body = c.get('body') or ''
        if not VERDICT_GO.search(body):
            continue
        heads = HEAD_LINE.findall(body)
        lanes = APPROVED_BY.findall(body)
        if not heads:
            other += 1
            continue
        if any(head.startswith(h) or h.startswith(head) for h in heads):
            naming.append({'lane': lanes[-1] if lanes else Unread('GO with no APPROVED BY line'),
                           'user': (c.get('user') or {}).get('login', Unread('no user')),
                           'at': c.get('created_at', Unread('no created_at'))})
        else:
            other += 1
    return naming, other


def main():
    started = now()
    out = []
    w = out.append

    if not TOKEN:
        w('queue state - %s' % REPO)
        w('read at %s' % iso(started))
        w('UNREAD (no GITHUB_TOKEN in the environment) - nothing was read')
        print('\n'.join(out))
        return 3

    w('queue state - %s' % REPO)
    w('read at %s' % iso(started))

    # master, read once. Every "behind" below is measured against this commit.
    try:
        ref = api('/repos/%s/git/ref/heads/master' % REPO, TOKEN)
        master = ref['object']['sha']
        w('master %s (read at %s)' % (master, iso(now())))
    except (ApiError, KeyError) as e:
        w('master UNREAD (%s) - no behind/ahead figure can be trusted in this run' % e)
        print('\n'.join(out))
        return 3

    # Required contexts. A check that protection requires but nobody published is
    # reported as unread at the head, not as absent-and-fine.
    try:
        prot = api('/repos/%s/branches/master/protection' % REPO, TOKEN)
        required = list((prot.get('required_status_checks') or {}).get('contexts') or [])
        strict = (prot.get('required_status_checks') or {}).get('strict')
        w('required contexts (%d): %s' % (len(required), ', '.join(required) or 'none'))
        w('strict up-to-date: %s' % strict)
    except ApiError as e:
        required, strict = [], Unread(str(e))
        w('required contexts UNREAD (%s)' % e)

    # How many pull requests the API says exist, from a source independent of the
    # paginated list, so a truncated page cannot look complete.
    q = urllib.parse.quote('repo:%s is:pr is:open base:master' % REPO)
    try:
        said = api('/search/issues?q=%s&per_page=1' % q, TOKEN)['total_count']
    except (ApiError, KeyError) as e:
        said = Unread(str(e))

    prs, complete, why = paged('/repos/%s/pulls?state=open&base=master' % REPO, TOKEN)
    listed = len(prs)
    skipped = []
    if CAP and listed > CAP:
        skipped = [p['number'] for p in prs[CAP:]]
        prs = prs[:CAP]
    w('open pull requests against master: list endpoint returned %d, api says %s%s'
      % (listed, said, '' if complete else ' (list incomplete: %s)' % why))
    w('read %d of %s open pull requests; %d not read%s'
      % (len(prs), said,
         (said - len(prs)) if isinstance(said, int) else (listed - len(prs)),
         (' (cap %d; skipped: %s)' % (CAP, ', '.join('#%d' % n for n in skipped))) if skipped else ''))
    w('')

    unread_fields = 0

    def note(value):
        nonlocal unread_fields
        if isinstance(value, Unread):
            unread_fields += 1
        return value

    def read_one(pr):
        lines, unread = [], 0
        n = pr['number']
        head = (pr.get('head') or {}).get('sha') or ''
        lines.append('#%d  %s' % (n, (pr.get('title') or '').strip()))
        lines.append('  head %s' % (head or Unread('no head sha')))

        def note(value):
            nonlocal unread
            if isinstance(value, Unread):
                unread += 1
            return value

        # What it is actually based on, and how far it is from master right now.
        try:
            cmp_ = api('/repos/%s/compare/%s...%s' % (REPO, master, head), TOKEN)
            behind = cmp_.get('behind_by', Unread('compare returned no behind_by'))
            ahead = cmp_.get('ahead_by', Unread('compare returned no ahead_by'))
            status = cmp_.get('status', Unread('compare returned no status'))
            lines.append('  base master @ %s | behind %s, ahead %s (%s)'
                         % (master, note(behind), note(ahead), note(status)))
        except ApiError as e:
            lines.append('  base master @ %s | behind %s, ahead %s (%s)'
                         % (master, note(Unread(str(e))), note(Unread(str(e))), note(Unread(str(e)))))

        # mergeable is null while GitHub is still computing it - that is unknown,
        # not false, and it says so.
        m_state = pr.get('mergeable_state')
        m = pr.get('mergeable')
        if m_state in (None, 'unknown') or m is None:
            lines.append('  mergeable UNREAD (GitHub has not finished computing it; state=%s, mergeable=%s)'
                         % (m_state, m))
            unread += 1
        else:
            lines.append('  mergeable_state %s (mergeable %s)' % (m_state, m))

        # Every required context, with the run id and the head sha it ran against.
        try:
            runs = api('/repos/%s/commits/%s/check-runs?per_page=100&filter=latest'
                       % (REPO, head), TOKEN).get('check_runs') or []
        except ApiError as e:
            runs = []
            lines.append('  checks UNREAD (%s)' % e)
            unread += 1
        by_name = {}
        for r in runs:
            by_name.setdefault(r.get('name'), []).append(r)
        for ctx in required:
            got = by_name.get(ctx) or []
            if not got:
                lines.append('  check %-28s %s' % (ctx, note(Unread('no check run named %r at this head' % ctx))))
                continue
            r = sorted(got, key=lambda x: x.get('started_at') or '')[-1]
            m2 = RUN_ID.search(r.get('html_url') or '')
            lines.append('  check %-28s %-10s run %-12s at head %s'
                         % (ctx, (r.get('status') or '?') + '/' + (r.get('conclusion') or '-'),
                            m2.group(1) if m2 else note(Unread('no run id in the check run url')),
                            (r.get('head_sha') or '')[:8]))

        # GO verdicts that name this head, and the lane each came from.
        comments, ccomplete, cwhy = paged('/repos/%s/issues/%d/comments' % (REPO, n), TOKEN)
        if not ccomplete:
            lines.append('  GO verdicts UNREAD (%s)' % cwhy)
            unread += 1
        else:
            naming, other = goes_for(head, comments)
            lanes = ', '.join(str(g['lane']) for g in naming) or 'none'
            lines.append('  GO verdicts naming this head: %d (%s); GO at another head: %d'
                         % (len(naming), lanes, other))
        lines.append('')
        return lines, unread

    # Read the pull requests in parallel: each one needs three or four calls, and a
    # queue of forty read serially is slower than the patience of whoever asked.
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(read_one, prs))
    for lines, unread in results:
        out.extend(lines)
        unread_fields += unread

    finished = now()
    w('read instant %s (run took %.1fs)' % (iso(finished), (finished - started).total_seconds()))

    # A cap is a deliberate skip and says so; a list endpoint that returned fewer
    # items than it says exist is a truncation and is a refusal.
    counts_disagree = (not complete) or (not isinstance(said, Unread) and said != listed)

    if counts_disagree:
        w('REFUSED: the list endpoint returned %d pull requests, the API says %s exist - a truncated page cannot look complete'
          % (listed, said))
    if unread_fields:
        w('%d field(s) could not be read and are marked UNREAD above' % unread_fields)

    print('\n'.join(out))
    if counts_disagree:
        return 1
    if unread_fields:
        return 2
    return 0


if __name__ == '__main__':
    sys.exit(main())
