#!/usr/bin/env python3
"""Refuse a pull request whose current head carries no verdict naming it.

The failure this exists for: three pull requests reached master with no verdict
at all - #1169 at aa862e573, #1249 at 84b3aa268, #1283 at b06ccacee, merged
2026-12-07/08. Branch protection on master requires five status checks and
zero approving reviews. GitHub counts only formal APPROVED reviews, and every
pull request in this repository is authored by the same account, so the review
count cannot be raised without deadlocking the repository. A comment verdict is
the only verdict shape this account model can produce, and no branch-protection
setting can require one. The guard that did exist was a script in a workspace
directory that nothing compelled anyone to run, and on those three nobody ran it.

So this reads the comments and fails when the head is not named by a verdict
that approves it. The failure sentence names the head it looked for and, when it
found a verdict at a different head, names that head too, because "red" without
"red about what" is the shape of finding that costs an hour to chase.

What this proves: a non-bot comment on the pull request carries a VERDICT line
that names the current head in a HEAD field and says GO, with an APPROVED BY
line. A sha mentioned in the prose is not a named head: a GO that never named one
must not pass on a token it happened to mention.
What it does not prove: that the verdict is right. It cannot tell a reviewer who
read the diff from one who read a summary of it - both write the same sentence.
It also cannot stop the account that writes the workflow from editing it, so it
names and blocks rather than prevents. Both limits are printed on every run
rather than left for a reader to assume.

Modes:
  (no arguments)  check the pull request of the pull_request event GitHub Actions
                  sets, using GITHUB_EVENT_PATH and GITHUB_REPOSITORY
  --pr N          check pull request N (workflow_dispatch runs, and a human
                  checking one by hand)
  --post-check    after evaluating, publish the result as a check run named
                  "PR verdict" on the pull request's head. A verdict is a
                  comment, and a comment does not trigger a pull_request run, so
                  without this the gate would stay red after the verdict that
                  was supposed to clear it. Used by the issue_comment job.
  --self-test     prove every classification fires, without network

Exit codes:
  0  a verdict names this head and approves it
  1  it does not: no verdict, a verdict at another head, a HOLD, or a missing
     APPROVED BY
  3  could not run - no pull request number, no token, or the API did not answer
"""

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request

DEFAULT_API = 'https://api.github.com'
CHECK_NAME = 'PR verdict'

# A line that names a key. Tolerates markdown bold and a list bullet, because
# verdicts are written by people: "- **VERDICT:** GO" and "VERDICT: GO" are the
# same statement. Blockquotes and fenced code are skipped by the parser, so a
# verdict quoted inside a reply is not read as a new verdict.
KEY = re.compile(r'^(?:[-*+]\s+)?\**\s*(?P<key>VERDICT|HEAD|SCOPE|COVERS|APPROVED BY|PRODUCED BY)'
                 r'\s*\**\s*:\s*\**\s*(?P<value>.*?)\s*$', re.I)
SHA = re.compile(r'\b([0-9a-fA-F]{7,40})\b')


class CouldNotRun(Exception):
    """Raised when the check cannot reach the fact it is asked about."""


def is_bot(user):
    """A bot cannot approve: it does not read the diff, and it cannot be the lane."""
    if not user:
        return False
    if (user.get('type') or '').lower() == 'bot':
        return True
    return (user.get('login') or '').endswith('[bot]')


def parse_fields(body):
    """Return the key/value lines of one comment body, ignoring quotes and code."""
    fields = {}
    fence = False
    for raw in (body or '').splitlines():
        line = raw.rstrip()
        stripped = line.lstrip()
        if stripped.startswith('```') or stripped.startswith('~~~'):
            fence = not fence
            continue
        if fence or stripped.startswith('>'):
            continue
        m = KEY.match(stripped)
        if m:
            fields.setdefault(m.group('key').upper().replace('  ', ' '), m.group('value').strip())
    return fields


def names_head(claimed, head):
    """True when the sha a verdict names is this head, full or abbreviated."""
    claimed = (claimed or '').strip().strip('`*')
    if not claimed or not re.fullmatch(r'[0-9a-fA-F]{7,40}', claimed):
        return False
    return head.lower().startswith(claimed.lower())


def verdict_is_go(value):
    return bool(re.match(r'^GO\b', (value or '').strip(), re.I))


def classify(pr, comments, body=''):
    """Return (exit_code, lines). Pure: no network, so --self-test can drive it."""
    head = pr['head']['sha']
    number = pr.get('number')
    lines = []
    human = [c for c in comments if not is_bot(c.get('user'))]
    bot = len(comments) - len(human)
    verdicts = []
    for c in human:
        f = parse_fields(c.get('body'))
        if 'VERDICT' in f:
            verdicts.append((c, f))

    if not verdicts:
        lines.append('no verdict on head %s' % head)
        lines.append('  pull request #%s: %d comment(s) read, %d from a bot and ignored'
                     % (number, len(comments), bot))
        lines.append('  a verdict is a non-bot comment with a line "VERDICT: GO" and a line '
                     '"APPROVED BY: <lane>", and a line "HEAD: <sha>" naming %s' % head[:12])
        return 1, lines

    norm = lambda v: re.sub(r'\s+', ' ', (v or '').strip().strip('`*')).lower()

    def head_of(f):
        hf = f.get('HEAD', '')
        if not hf:
            return ''
        m = SHA.search(hf)
        return m.group(1) if m else ''

    # Every lane that posted a verdict on THIS head has to be GO. Taking only the last comment
    # made the colour depend on who posted last: on head 245d2b2c1 one run at 22:47:25Z read the
    # security lane's "APPROVE, not GO" and went red, and a second run 18 seconds later at
    # 22:47:43Z read the code lane's HOLD and went red for a different reason - the same two
    # verdicts in the other order would have been green. A check whose answer is a race is worse
    # than no check, because it looks like a gate.
    if os.environ.get('VERDICT_LAST_ONLY'):
        # The old rule, kept only so the self-test can put it back and watch the two order cases
        # disagree. It is never set in a workflow.
        last = [verdicts[-1]]
        on_head = [(c, f) for c, f in last if head_of(f) and names_head(head_of(f), head)]
    else:
        on_head = [(c, f) for c, f in verdicts if head_of(f) and names_head(head_of(f), head)]

    if not on_head:
        comment, f = verdicts[-1]
        where = 'comment %s by %s at %s' % (comment.get('id'),
                                           (comment.get('user') or {}).get('login'),
                                           comment.get('created_at'))
        claimed = head_of(f)
        if not claimed:
            lines.append('the latest verdict names no head sha, and head is %s' % head)
            lines.append('  %s' % where)
            lines.append('  a head is named by a HEAD line; a sha in the prose is not one, because a '
                         'GO that never named a head would otherwise pass on a token it happened to '
                         'mention')
            lines.append('  add "HEAD: %s" to the verdict' % head)
            return 1, lines
        lines.append('verdict names %s, head is %s' % (claimed, head))
        lines.append('  %s' % where)
        lines.append('  the verdict was written about a different tree; the head moved after it, '
                     'so it approves a change that is no longer this pull request')
        return 1, lines

    # The latest verdict from each lane governs that lane: a lane that re-posted at this head has
    # changed its mind, and the later comment is its answer.
    per_lane = {}
    for c, f in on_head:
        per_lane[norm(f.get('APPROVED BY')) or '(no APPROVED BY)'] = (c, f)

    holding = [(lane, c, f) for lane, (c, f) in per_lane.items()
               if not verdict_is_go(f.get('VERDICT', ''))]
    if holding:
        for lane, c, f in holding:
            lines.append('lane %s says %s at head %s, not GO' % (lane, (f.get('VERDICT') or '').strip() or '(empty)', head))
            lines.append('  comment %s at %s' % (c.get('id'), c.get('created_at')))
        if len(per_lane) > 1:
            lines.append('  %d lane(s) posted a verdict at this head: %s'
                         % (len(per_lane), ', '.join(sorted(per_lane))))
            lines.append("  every lane that posted at this head has to be GO; one GO does not answer "
                         "another lane's HOLD")
        return 1, lines

    for lane, (c, f) in per_lane.items():
        if lane == '(no APPROVED BY)':
            lines.append('a verdict at head %s names no APPROVED BY' % head)
            lines.append('  comment %s at %s' % (c.get('id'), c.get('created_at')))
            lines.append('  a GO with no approving lane cannot be told from a lane approving itself')
            return 1, lines

    produced = ''
    for c in human:
        pf = parse_fields(c.get('body'))
        if pf.get('PRODUCED BY'):
            produced = pf['PRODUCED BY'].strip()
    if not produced:
        produced = parse_fields(body).get('PRODUCED BY', '').strip()
    # The merge gate refuses a head whose GO verdicts do not state PRODUCED BY, so this check has
    # to refuse it too: two gates that disagree about the same rule means the red one gets worked
    # around. It used to warn here and pass, which is how a self-approval clause is skipped.
    if not produced:
        lines.append('no verdict or body at head %s states PRODUCED BY' % head)
        lines.append('  without it the self-approval clause cannot be evaluated, and the merge gate '
                     'refuses the same head for the same reason')
        lines.append('  add "PRODUCED BY: <lane>" to the verdict or to the pull request body')
        return 1, lines

    for lane, (c, f) in per_lane.items():
        if norm(produced) == lane:
            lines.append('self-approval on head %s: APPROVED BY and PRODUCED BY are both "%s"'
                         % (head, f.get('APPROVED BY', '').strip()))
            lines.append('  comment %s at %s' % (c.get('id'), c.get('created_at')))
            return 1, lines

    lanes = ', '.join('%s' % f.get('APPROVED BY', '').strip() for _c, f in
                      [per_lane[k] for k in sorted(per_lane)])
    lines.append('verdict on head %s: GO, approved by %s' % (head, lanes))
    for lane in sorted(per_lane):
        c, f = per_lane[lane]
        lines.append('  %s: comment %s by %s at %s' % (lane, c.get('id'),
                                                      (c.get('user') or {}).get('login'),
                                                      c.get('created_at')))
    lines.append('  produced by %s' % produced)
    if len(per_lane) > 1:
        lines.append('  %d lanes posted a verdict at this head and all of them are GO' % len(per_lane))
    return 0, lines


def api(path, token, method='GET', body=None):
    url = (os.environ.get('GITHUB_API_URL') or DEFAULT_API).rstrip('/') + path
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header('Authorization', 'Bearer %s' % token)
    req.add_header('Accept', 'application/vnd.github+json')
    req.add_header('X-GitHub-Api-Version', '2022-11-28')
    if data is not None:
        req.add_header('Content-Type', 'application/json')
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.loads(r.read().decode())
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors='replace')[:300]
        raise CouldNotRun('%s %s returned HTTP %d: %s' % (method, path, e.code, detail))
    except urllib.error.URLError as e:
        raise CouldNotRun('%s %s did not answer: %s' % (method, path, e.reason))


def gather(number, token, repo):
    pr = api('/repos/%s/pulls/%d' % (repo, number), token)
    comments = []
    page = 1
    while page <= 5:
        batch = api('/repos/%s/issues/%d/comments?per_page=100&page=%d' % (repo, number, page),
                    token)
        comments.extend(batch)
        if len(batch) < 100:
            break
        page += 1
    return pr, comments


def post_check(pr, token, repo, code, lines):
    conclusion = 'success' if code == 0 else 'failure'
    summary = '\n'.join(lines)
    if code == 3:
        conclusion = 'failure'
    api('/repos/%s/check-runs' % repo, token, 'POST', {
        'name': CHECK_NAME,
        'head_sha': pr['head']['sha'],
        'status': 'completed',
        'conclusion': conclusion,
        'output': {'title': lines[0][:255], 'summary': summary[:65000]},
    })


SELF_TEST_CASES = [
    # name, pr, comments, body, expected exit, phrase the output must contain
    ('no comments at all', 1, [], '', 1, 'no verdict on head'),
    ('only a bot verdict', 1,
     [{'id': 1, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'coderabbitai[bot]', 'type': 'Bot'},
       'body': 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: bot' % ('a' * 40)}], '', 1, 'no verdict on head'),
    ('GO at this head', 1,
     [{'id': 2, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: GO\nSCOPE: full\nAPPROVED BY: code reviewer' % ('a' * 40)}],
     'PRODUCED BY: the lane', 0, 'GO, approved by code reviewer'),
    ('GO at an older head', 1,
     [{'id': 3, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: code reviewer' % ('b' * 40)}],
     '', 1, 'verdict names %s, head is %s' % ('b' * 40, 'a' * 40)),
    ('HOLD at this head', 1,
     [{'id': 4, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: HOLD\nAPPROVED BY: code reviewer' % ('a' * 40)}], '', 1, 'not GO'),
    ('verdict names no head', 1,
     [{'id': 5, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'VERDICT: GO\nAPPROVED BY: code reviewer'}], '', 1, 'names no head sha'),
    ('self-approval', 1,
     [{'id': 6, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: pos lane' % ('a' * 40)},
      {'id': 7, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'PRODUCED BY: POS Lane'}], '', 1, 'self-approval on head'),
    ('GO then a later HOLD', 1,
     [{'id': 8, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: code reviewer' % ('a' * 40)},
      {'id': 9, 'created_at': '2026-12-08T01:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: HOLD\nAPPROVED BY: code reviewer' % ('a' * 40)}], '', 1, 'not GO'),
    ('a quoted old verdict is not a verdict', 1,
     [{'id': 10, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'Re-posting what was said:\n> VERDICT: GO\n> APPROVED BY: code reviewer'}],
     '', 1, 'no verdict on head'),
    ('GO with the sha in the prose and no HEAD field', 1,
     [{'id': 12, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'VERDICT: GO\nAPPROVED BY: code reviewer\n\nThe tree I read is %s and it is fine.'
               % ('a' * 40)}], '', 1, 'names no head sha'),
    ('abbreviated head, no produced-by stated', 1,
     [{'id': 11, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': '- **VERDICT:** GO\n  **HEAD:** %s\n  **APPROVED BY:** code reviewer' % ('a' * 12)}],
     '', 1, 'states PRODUCED BY'),
    ('security GO and code HOLD, GO posted first', 1,
     [{'id': 20, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: security reviewer' % ('a' * 40)},
      {'id': 21, 'created_at': '2026-12-08T00:01:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: HOLD\nAPPROVED BY: code reviewer' % ('a' * 40)}],
     'PRODUCED BY: the lane', 1, 'lane code reviewer says HOLD'),
    ('security GO and code HOLD, HOLD posted first', 1,
     [{'id': 22, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: HOLD\nAPPROVED BY: code reviewer' % ('a' * 40)},
      {'id': 23, 'created_at': '2026-12-08T00:01:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: security reviewer' % ('a' * 40)}],
     'PRODUCED BY: the lane', 1, 'lane code reviewer says HOLD'),
    ('two lanes both GO at this head', 1,
     [{'id': 24, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: security reviewer' % ('a' * 40)},
      {'id': 25, 'created_at': '2026-12-08T00:01:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: code reviewer' % ('a' * 40)}],
     'PRODUCED BY: the lane', 0, '2 lanes posted a verdict at this head and all of them are GO'),
]


def self_test():
    # The failures list is read once, at the end, after every check has run. It used to be read
    # in the middle: the argument case was added below that return, so its failure was appended,
    # printed as a FAIL line, and then the function fell through to the summary and returned 0 -
    # a FAIL and a clean summary on the same screen, and CI green. That is the class this file
    # exists to catch, so the structure is now one exit and it is the last statement.
    head = 'a' * 40
    failures = []
    checks = 0
    for name, number, comments, body, want_code, want_phrase in SELF_TEST_CASES:
        pr = {'number': number, 'head': {'sha': head}, 'base': {'ref': 'master'}, 'draft': False}
        code, lines = classify(pr, comments, body)
        text = '\n'.join(lines)
        checks += 1
        ok = code == want_code and want_phrase in text
        print('%-4s %-46s exit=%d want=%d' % ('ok' if ok else 'FAIL', name, code, want_code))
        if not ok:
            failures.append('%s: exit %d (wanted %d), output did not contain %r\n%s'
                            % (name, code, want_code, want_phrase, text))

    # The argument path, which is where the gate failed on every comment: an empty --pr must
    # reach the exit-3 sentence rather than argparse's usage error. GITHUB_EVENT_PATH is cleared
    # so the case is the same on a developer machine and inside a pull_request run.
    saved = os.environ.pop('GITHUB_EVENT_PATH', None)
    try:
        code = main(['--pr', ''])
    finally:
        if saved is not None:
            os.environ['GITHUB_EVENT_PATH'] = saved
    checks += 1
    ok = code == 3
    print('%-4s %-46s exit=%d want=3' % ('ok' if ok else 'FAIL', 'an empty --pr refuses with a sentence', code))
    if not ok:
        failures.append('an empty --pr returned %d, wanted 3' % code)

    # The mutant: with the old last-comment-only rule put back, the same two verdicts in the other
    # order have to come out GREEN. That is the defect - the colour followed whoever posted last -
    # and this is the check that fails if the aggregation is ever removed.
    order_case = [c for c in SELF_TEST_CASES if c[0].startswith('security GO and code HOLD, HOLD')][0]
    _n, _num, _comments, _body, _want, _phrase = order_case
    _pr = {'number': 1, 'head': {'sha': head}, 'base': {'ref': 'master'}, 'draft': False}
    os.environ['VERDICT_LAST_ONLY'] = '1'
    try:
        mutant_code, mutant_lines = classify(_pr, _comments, _body)
    finally:
        os.environ.pop('VERDICT_LAST_ONLY', None)
    checks += 1
    ok = mutant_code == 0
    print('%-4s %-46s exit=%d want=0' % ('ok' if ok else 'FAIL',
                                         'mutant: last-comment-only passes the HOLD', mutant_code))
    if not ok:
        failures.append('with the last-comment-only rule put back the HOLD-then-GO case returned %d, '
                        'wanted 0 - the aggregation is not what makes it red\n%s'
                        % (mutant_code, '\n'.join(mutant_lines)))

    if failures:
        print('\nSELF-TEST FAILED - %d of %d checks did not fire as expected:\n%s'
              % (len(failures), checks, '\n'.join(failures)))
        return 1

    print('\nself-test: %d table cases, %d red and %d green, plus the argument case: '
          '%d checks, every one fired as expected'
          % (len(SELF_TEST_CASES),
             sum(1 for c in SELF_TEST_CASES if c[4] != 0),
             sum(1 for c in SELF_TEST_CASES if c[4] == 0),
             checks))
    return 0


def main(argv=None):
    p = argparse.ArgumentParser(description='Refuse a pull request head no verdict names.')
    # Taken as text and parsed here, not by argparse as an int: an empty value must reach the
    # sentence below rather than argparse's usage error and exit 2. That is how the job went red
    # on every comment - an issue_comment run passed --pr "" and died in argument parsing, so
    # the exit-3 sentences this file is careful about never ran.
    p.add_argument('--pr', default='0', help='pull request number')
    p.add_argument('--repo', default=os.environ.get('GITHUB_REPOSITORY', ''),
                   help='owner/name; defaults to GITHUB_REPOSITORY')
    p.add_argument('--post-check', action='store_true',
                   help='also publish the result as a check run on the head')
    p.add_argument('--self-test', action='store_true')
    args = p.parse_args(argv)

    if args.self_test:
        return self_test()

    raw = str(args.pr).strip()
    if raw and not raw.isdigit():
        print('--pr was given %r, which is not a pull request number. An unreadable input is not '
              'a pass.' % raw)
        return 3
    number = int(raw) if raw else 0
    if not number:
        event_path = os.environ.get('GITHUB_EVENT_PATH', '')
        if event_path and os.path.exists(event_path):
            with open(event_path, encoding='utf-8') as fh:
                event = json.load(fh)
            number = ((event.get('pull_request') or {}).get('number')
                      or (event.get('issue') or {}).get('number') or 0)
    if not number:
        print('no pull request number was given: pass --pr N, or run this from a pull_request '
              'event with GITHUB_EVENT_PATH set. An empty input is not a pass.')
        return 3

    repo = args.repo
    if not repo:
        print('no repository was given: pass --repo owner/name or set GITHUB_REPOSITORY. '
              'An empty input is not a pass.')
        return 3
    token = os.environ.get('GITHUB_TOKEN') or os.environ.get('GH_TOKEN') or ''
    if not token:
        print('no token was given: set GITHUB_TOKEN or GH_TOKEN. Without it the comments cannot '
              'be read, and an unread comment list is not an absent verdict.')
        return 3

    try:
        pr, comments = gather(number, token, repo)
    except CouldNotRun as e:
        print('could not read pull request #%d: %s' % (number, e))
        return 3

    if pr.get('draft'):
        print('pull request #%d is a draft: a draft cannot be merged, so no verdict is required '
              'yet. This check re-runs when the draft is marked ready.' % number)
        return 0

    code, lines = classify(pr, comments)
    print('pull request #%d at head %s' % (number, pr['head']['sha']))
    for line in lines:
        print(line)
    print('  what this does not prove: that the verdict is right, or that the workflow was not '
          'edited by the account it guards')

    if args.post_check:
        try:
            post_check(pr, token, repo, code, lines)
        except CouldNotRun as e:
            print('could not publish the check run: %s' % e)
            return 3
    return code


if __name__ == '__main__':
    sys.exit(main())
