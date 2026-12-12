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
    # What the verdict SAYS comes before which head it names. This used to be the other way round,
    # and it turned a HOLD into a signature: the head-mismatch branch was reached first and printed
    # "it approves a change that is no longer this pull request" about a comment whose VERDICT line
    # said HOLD, without ever reading that line. On 2026-12-09 the code reviewer posted a HOLD at
    # 450c849 and a head moved 44 seconds later; the check refused the stale verdict correctly and
    # then described a refusal as an approval, and a person was sent to withdraw a GO that did not
    # exist. A gate that misreports what a comment said costs more than one that says nothing.
    if not verdict_is_go(f.get('VERDICT', '')):
        said = (f.get('VERDICT') or '').strip() or '(no value)'
        if claimed and not names_head(claimed, head):
            lines.append('the latest verdict is a %s at %s, head is %s, not GO; a %s is a refusal and '
                         'stands' % (said, claimed, head, said))
            lines.append('  %s' % where)
            lines.append('  the head moved under it, which changes nothing: a %s does not become a '
                         'signature because the tree it refused is gone' % said)
            lines.append('  what clears it is a fresh "VERDICT: GO" naming %s; nothing else does, and '
                         'the old verdict is not carried forward by a new head' % head)
        else:
            lines.append('the latest verdict on head %s is %s, not GO' % (head, said))
            lines.append('  %s' % where)
            lines.append('  only a verdict whose line is "VERDICT: GO" can approve anything')
        return 1, lines
    if not names_head(claimed, head):
        lines.append('verdict names %s, head is %s' % (claimed, head))
        lines.append('  %s' % where)
        lines.append('  the GO was written about a different tree; the head moved after it, '
                     'so it approves a change that is no longer this pull request')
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
    # The case that would have caught 2026-12-09: a HOLD naming an OLDER head, which is what a head
    # moving under a live HOLD looks like. Both older HOLD cases named the current head, so they took
    # the "not GO" branch and this one - the branch a moved head reaches - was never driven by a test.
    # The last element is a phrase the output must NOT contain: "approves" is the word that made a
    # refusal read as a signature.
    ('HOLD at an older head is a refusal, not a signature', 1,
     [{'id': 13, 'created_at': '2026-12-09T16:05:00Z', 'user': {'login': 'delwaqtyapp', 'type': 'User'},
       'body': 'HEAD: %s\nVERDICT: HOLD\nSCOPE: full\nAPPROVED BY: code reviewer' % ('b' * 40)}],
     '', 1, 'is a refusal', 'approves'),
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
     '', 0, 'self-approval clause was not evaluated'),
]


def error_annotation(line):
    # GitHub decodes %XX in workflow-command data, so a literal %0A inside a parsed field would
    # render as a line break within the annotation text. Escaping % closes even that; the rest of
    # the sentence stays readable as written.
    # A parsed field can also carry a real newline, and a line that begins with :: is a workflow
    # command in its own right. Both are neutralised here rather than trusted not to occur: what
    # comes out is one line holding one command whatever the field held. %3A decodes to : in the
    # rendered text, so the sentence still reads as it was written.
    line = line.replace('%', '%25')
    line = line.replace('\r', ' ').replace('\n', ' ')
    return '::error::%s' % line.replace('::', '%3A%3A')


def self_test():
    # The failures list is read once, at the end, after every check has run. It used to be read
    # in the middle: the argument case was added below that return, so its failure was appended,
    # printed as a FAIL line, and then the function fell through to the summary and returned 0 -
    # a FAIL and a clean summary on the same screen, and CI green. That is the class this file
    # exists to catch, so the structure is now one exit and it is the last statement.
    head = 'a' * 40
    failures = []
    checks = 0
    for case in SELF_TEST_CASES:
        name, number, comments, body, want_code, want_phrase = case[:6]
        want_absent = case[6] if len(case) > 6 else ''
        pr = {'number': number, 'head': {'sha': head}, 'base': {'ref': 'master'}, 'draft': False}
        code, lines = classify(pr, comments, body)
        text = '\n'.join(lines)
        checks += 1
        ok = code == want_code and want_phrase in text and (not want_absent or want_absent not in text)
        print('%-4s %-46s exit=%d want=%d' % ('ok' if ok else 'FAIL', name, code, want_code))
        if not ok:
            why = []
            if code != want_code:
                why.append('exit %d, wanted %d' % (code, want_code))
            if want_phrase not in text:
                why.append('output did not contain %r' % want_phrase)
            if want_absent and want_absent in text:
                why.append('output contained %r, which it must not' % want_absent)
            failures.append('%s: %s\n%s' % (name, '; '.join(why), text))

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

    # The annotation case: a literal %0A in the sentence must reach GitHub escaped, or it renders
    # as a line break inside the annotation. This is the one assertion for the ::error:: line.
    checks += 1
    ok = error_annotation('no verdict %0A forged') == '::error::no verdict %250A forged'
    print('%-4s %-46s' % ('ok' if ok else 'FAIL', 'the annotation escapes a literal %'))
    if not ok:
        failures.append('the annotation did not escape a literal %%: %r'
                        % error_annotation('no verdict %0A forged'))

    # Two more fields a comment can carry: a real newline, and a :: sequence. A line that begins
    # with :: is a workflow command, so either one would let a parsed field speak as a second
    # command on its own line. Asserted as the rule - one line, one command, and it is the error
    # command - rather than as the absence of the symptom that happened to be seen first.
    # Each case carries one of the two and not the other, so reverting either rule reddens exactly
    # one case and the FAIL names the rule that went. The field that carries both at once, a
    # newline followed by ::error::, is the sum of the two and is covered by them together.
    prefix = '::error::'

    checks += 1
    ann = error_annotation('no verdict on\nforged command')
    ok = ann.startswith(prefix) and '\n' not in ann and '\r' not in ann
    print('%-4s %-46s' % ('ok' if ok else 'FAIL', 'the annotation survives a newline in the field'))
    if not ok:
        failures.append('a newline in the field produced %r, which is more than one line' % ann)

    checks += 1
    ann = error_annotation('no verdict on ::error::forged')
    ok = ann.startswith(prefix) and '::' not in ann[len(prefix):]
    print('%-4s %-46s' % ('ok' if ok else 'FAIL', 'the annotation survives a :: in the field'))
    if not ok:
        failures.append('a :: in the field produced %r, which carries a second command' % ann)

    if failures:
        print('\nSELF-TEST FAILED - %d of %d checks did not fire as expected:\n%s'
              % (len(failures), checks, '\n'.join(failures)))
        return 1

    print('\nself-test: %d table cases, %d red and %d green, plus the argument and '
          'annotation cases: '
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
    # A red with no reason on it is a red nobody can attribute. On the pull_request path Actions
    # gives this job's own check run no output of its own - so the sentence this check exists to
    # say ("no verdict on head <sha>") was only ever reaching the job log. (`PR verdict` is not a
    # required context; `verdict-lanes` is - the annotation is for the reader, not for branch
    # protection.) An annotation attaches to the job's check run, so the reason lands on the run
    # the reader is already looking at, and no second check run is created to disagree with it.
    if code != 0:
        print(error_annotation(lines[0]))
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
