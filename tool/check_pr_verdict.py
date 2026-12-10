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
  --patch-only    publish only by updating a check run that already exists at the
                  head, never by creating one. Used by the comment path: a check
                  run created by an issue_comment run may not count, because GitHub
                  evaluates checks only from push, pull_request, pull_request_review,
                  pull_request_target, deployment and deployment_status runs, while
                  an in-place update keeps the run in the suite it was born in.
  --self-test     prove every classification fires, without network

Publication, which is what the workflow depends on: a head no verdict names gets
NO check run at all. A required status check is satisfied by success, skipped or
neutral, so the only state that blocks is absence - "Expected - waiting for status
to be reported". Publishing nothing is therefore the honest state for an unsigned
head, and it is the state that keeps it unmergeable.

Exit codes:
  0  a verdict names this head and approves it, or no verdict names it yet and
     nothing was published (an unsigned head is not a refusal)
  1  it does not approve: a verdict at another head, a HOLD, a missing APPROVED
     BY, self-approval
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
        return 4, lines

    comment, f = verdicts[-1]
    where = 'comment %s by %s at %s' % (comment.get('id'), (comment.get('user') or {}).get('login'),
                                        comment.get('created_at'))
    # A head is named by the HEAD field or not at all. This used to fall back to the first
    # 7-40 character hex token anywhere in the comment, which meant a GO that never named a
    # head passed on a sha it happened to mention in prose - the exact shape this gate exists
    # to refuse, arrived at from inside the gate. The self-test's no-head case had no hex token
    # in it, so the fallback was never reached by a test: a case that cannot reach the branch it
    # is meant to cover.
    claimed = ''
    head_field = f.get('HEAD', '')
    if head_field:
        m = SHA.search(head_field)
        claimed = m.group(1) if m else ''
    if not claimed:
        lines.append('the latest verdict names no head sha, and head is %s' % head)
        lines.append('  %s' % where)
        lines.append('  a head is named by a HEAD line; a sha in the prose is not one, because a GO '
                     'that never named a head would otherwise pass on a token it happened to mention')
        lines.append('  add "HEAD: %s" to the verdict' % head)
        return 1, lines
    if not names_head(claimed, head):
        lines.append('verdict names %s, head is %s' % (claimed, head))
        lines.append('  %s' % where)
        lines.append('  the verdict was written about a different tree; the head moved after it, '
                     'so it approves a change that is no longer this pull request')
        return 1, lines
    if not verdict_is_go(f.get('VERDICT', '')):
        lines.append('the latest verdict on head %s is %s, not GO' % (head, f.get('VERDICT')))
        lines.append('  %s' % where)
        return 1, lines
    approved = f.get('APPROVED BY', '').strip()
    if not approved:
        lines.append('the verdict on head %s names no APPROVED BY' % head)
        lines.append('  %s' % where)
        lines.append('  a GO with no approving lane cannot be told from a lane approving itself')
        return 1, lines

    produced = ''
    for c in human:
        pf = parse_fields(c.get('body'))
        if pf.get('PRODUCED BY'):
            produced = pf['PRODUCED BY'].strip()
    if not produced:
        pb = parse_fields(body).get('PRODUCED BY', '').strip()
        produced = pb
    norm = lambda s: re.sub(r'\s+', ' ', s.strip().strip('`*')).lower()
    if produced and norm(produced) == norm(approved):
        lines.append('self-approval on head %s: APPROVED BY and PRODUCED BY are both "%s"'
                     % (head, approved))
        lines.append('  %s' % where)
        return 1, lines

    lines.append('verdict on head %s: GO, approved by %s' % (head, approved))
    lines.append('  %s' % where)
    if produced:
        lines.append('  produced by %s' % produced)
    else:
        lines.append('  produced-by is stated nowhere on this pull request, so the self-approval '
                     'clause was not evaluated; the merge note names it')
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


def head_moved(before, after):
    """True when the head to publish about is not the head that was judged. Pure."""
    return (before or '') != (after or '')


def publication_for(code, existing_id, patch_only):
    """(action, conclusion) for a classify() code. Pure, so --self-test drives it.

    action is 'create', 'patch' or 'none'. Code 4 means no verdict names this head
    yet, and it publishes NOTHING: a required check is satisfied by success, skipped
    or neutral, so a conclusion here would satisfy it and let an unsigned head merge.
    Absence reads "Expected" and blocks. A refusal (1) and could-not-judge (3) publish
    failure - a refusal is a judgement, and a run that could not read the verdicts
    must not leave an earlier success standing.

    patch_only is the comment path. It may update a run that already exists at the
    head but may not create one: a check run created by an issue_comment run may not
    count toward the pull request, while an in-place update keeps the run in the
    suite it was born in. When there is nothing to patch it publishes nothing and the
    job's exit code is what carries the outcome.
    """
    if code == 4:
        return 'none', None
    conclusion = 'success' if code == 0 else 'failure'
    if existing_id:
        return 'patch', conclusion
    if patch_only:
        return 'none', conclusion
    return 'create', conclusion


def post_check(pr, token, repo, code, lines, patch_only=False):
    head = pr['head']['sha']
    found = api('/repos/%s/commits/%s/check-runs?check_name=%s&filter=all&per_page=100'
                % (repo, head, CHECK_NAME.replace(' ', '+')), token)
    mine = [c for c in (found.get('check_runs') or [])
            if c.get('name') == CHECK_NAME
            and ((c.get('app') or {}).get('slug') == 'github-actions')]
    mine.sort(key=lambda c: c.get('started_at') or '')
    existing_id = mine[-1]['id'] if mine else None

    action, conclusion = publication_for(code, existing_id, patch_only)
    summary = '\n'.join(lines)
    if action == 'none':
        if code == 4:
            print('no verdict names %s yet: publishing no check run, so the required context '
                  'stays Expected and the merge stays blocked' % head)
        else:
            print('nothing is published at %s to update and this path may not create one; the '
                  'gate-rerun label or a new push is what publishes a conclusion here' % head)
        return
    body = {'conclusion': conclusion,
            'output': {'title': lines[0][:255], 'summary': summary[:65000]}}
    if action == 'patch':
        api('/repos/%s/check-runs/%s' % (repo, existing_id), token, 'PATCH', body)
        print('check run %s at %s updated to %s' % (existing_id, head, conclusion))
    else:
        body.update({'name': CHECK_NAME, 'head_sha': head, 'status': 'completed'})
        api('/repos/%s/check-runs' % repo, token, 'POST', body)
        print('check run published as %s at %s' % (conclusion, head))


SELF_TEST_CASES = [
    # name, pr, comments, body, expected exit, phrase the output must contain
    ('no comments at all', 1, [], '', 4, 'no verdict on head'),
    ('only a bot verdict', 1,
     [{'id': 1, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'coderabbitai[bot]', 'type': 'Bot'},
       'body': 'HEAD: %s\nVERDICT: GO\nAPPROVED BY: bot' % ('a' * 40)}], '', 4, 'no verdict on head'),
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
     '', 4, 'no verdict on head'),
    ('GO with the sha in the prose and no HEAD field', 1,
     [{'id': 12, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'VERDICT: GO\nAPPROVED BY: code reviewer\n\nThe tree I read is %s and it is fine.'
               % ('a' * 40)}], '', 1, 'names no head sha'),
    ('abbreviated head, no produced-by stated', 1,
     [{'id': 11, 'created_at': '2026-12-08T00:00:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': '- **VERDICT:** GO\n  **HEAD:** %s\n  **APPROVED BY:** code reviewer' % ('a' * 12)}],
     '', 0, 'self-approval clause was not evaluated'),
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

    # The publication decision, which is what keeps an unsigned head unmergeable: no
    # verdict names the head means no check run at all, and the comment path may never
    # create one.
    pub = [
        (0, None, False, 'create', 'success'),
        (0, 123, False, 'patch', 'success'),
        (4, None, False, 'none', None),
        (4, 123, False, 'none', None),
        (1, None, False, 'create', 'failure'),
        (1, 123, False, 'patch', 'failure'),
        (1, None, True, 'none', 'failure'),
        (3, 123, True, 'patch', 'failure'),
    ]
    for code, existing, patch_only, want_action, want_concl in pub:
        action, concl = publication_for(code, existing, patch_only)
        checks += 1
        ok = action == want_action and concl == want_concl
        print('%-4s %-46s %s/%s want=%s/%s' % ('ok' if ok else 'FAIL',
              'publication code %d existing=%s patch_only=%s' % (code, existing, patch_only),
              action, concl, want_action, want_concl))
        if not ok:
            failures.append('publication_for(%d, %s, %s) said %s/%s, wanted %s/%s'
                            % (code, existing, patch_only, action, concl, want_action, want_concl))

    # The re-read: a head that moved between reading and publishing is re-judged, a head that did
    # not move is published as read.
    for before, after, want in [('a' * 40, 'a' * 40, False), ('a' * 40, 'b' * 40, True),
                                ('', 'b' * 40, True), ('a' * 40, '', True)]:
        checks += 1
        got = head_moved(before, after)
        ok = got == want
        print('%-4s %-46s %s want=%s' % ('ok' if ok else 'FAIL',
              'head_moved %s->%s' % ((before or '-')[:4], (after or '-')[:4]), got, want))
        if not ok:
            failures.append('head_moved(%r, %r) said %s, wanted %s' % (before, after, got, want))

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
    p.add_argument('--patch-only', action='store_true',
                   help='publish only by updating an existing check run at the head, never by creating one')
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
        # Re-read the head at the moment of publishing. A run that classifies one snapshot and then
        # publishes can stamp a head it never read - the stale-verdict problem through the other
        # door, and the comment path is the one that can race a push. The fresh snapshot is what
        # gets judged and published.
        try:
            fresh_pr, fresh_comments = gather(number, token, repo)
        except CouldNotRun as e:
            print('could not re-read pull request #%d before publishing: %s' % (number, e))
            return 3
        if head_moved(pr['head']['sha'], fresh_pr['head']['sha']):
            print('the head moved from %s to %s while this run was reading it; judging the head that '
                  'is there now' % (pr['head']['sha'][:12], fresh_pr['head']['sha'][:12]))
            pr, comments = fresh_pr, fresh_comments
            code, lines = classify(pr, comments)
            for line in lines:
                print(line)
        try:
            post_check(pr, token, repo, code, lines, args.patch_only)
        except CouldNotRun as e:
            print('could not publish the check run: %s' % e)
            return 3
    return 0 if code == 4 else code


if __name__ == '__main__':
    sys.exit(main())
