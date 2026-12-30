#!/usr/bin/env python3
"""The two pieces of the merge queue that are pure logic: which pull request a queue ref names,
and which commit a verdict-lanes run is published at.

A merge queue run carries neither a pull request object nor an issue, so the gate's two inputs -
the number it judges and the head it publishes at - both come from the event rather than from the
usual `github.event.pull_request.*`. Both are decidable from strings, which is why they live here
instead of in the workflow's shell: a ref in and a number out, two shas in and one out, with cases
that run without a queue existing.

The ref GitHub builds for a queued pull request is
`gh-readonly-queue/<base>/pr-<number>-<sha>`, and the base can itself contain slashes, so the base
is matched greedily and the number and sha are anchored at the end.

The publish target never falls back. A merge queue reads its required checks at
`merge_group.head_sha`, which is not the pull request's head; publishing at the pull request head
would leave the queue waiting on a context that exists at a commit it is not looking at, which is
the failure this module exists to make impossible rather than unlikely.
"""

import argparse
import re
import sys

SHA40 = re.compile(r'^[0-9a-f]{40}$')
QUEUE_REF = re.compile(
    r'^gh-readonly-queue/(?P<base>.+)/pr-(?P<number>[0-9]+)-(?P<sha>[0-9a-f]{40})$')


def pr_number_from_ref(ref):
    """The pull request number a merge queue ref names, or None when it names none.

    None is a refusal at the call site, never a zero: a run that judged pull request 0 would read
    an empty comment list and publish "no verdict names this head yet" for a head nobody asked
    about.
    """
    match = QUEUE_REF.match((ref or '').strip())
    if not match:
        return None
    return int(match.group('number'))


def publish_target(event, pr_head='', merge_group_head=''):
    """The sha the verdict-lanes run is published at for this event.

    Raises ValueError rather than returning a fallback. The two events publish at different commits
    and the difference is the whole point of the change this lives in: a merge queue looks for its
    required contexts at merge_group.head_sha, so a run published at the pull request head is a run
    the queue never reads.
    """
    if event == 'merge_group':
        sha = (merge_group_head or '').strip()
        if not SHA40.match(sha):
            raise ValueError(
                'a merge_group run publishes at merge_group.head_sha and it is empty or not a sha '
                f'({sha or "empty"!r}); it is never the pull request head, because the queue does '
                'not read that commit')
        return sha
    sha = (pr_head or '').strip()
    if not SHA40.match(sha):
        raise ValueError(
            f'a {event or "unknown"} run publishes at the pull request head sha and it is empty or '
            f'not a sha ({sha or "empty"!r})')
    return sha


def self_test():
    failures = 0
    cases = 0

    def check(name, got, want):
        nonlocal failures, cases
        cases += 1
        if got == want:
            print(f'  self-test ok: {name}')
        else:
            failures += 1
            print(f'  SELF-TEST FAIL {name}: got {got!r}, wanted {want!r}')

    sha = 'a' * 40
    check('a queue ref names its pull request',
          pr_number_from_ref(f'gh-readonly-queue/master/pr-2285-{sha}'), 2285)
    check('a base branch with a slash in it still parses',
          pr_number_from_ref(f'gh-readonly-queue/release/1.2/pr-42-{sha}'), 42)
    check('a pull request merge ref is not a queue ref',
          pr_number_from_ref('refs/pull/2285/merge'), None)
    check('a queue ref with no number is not a queue ref',
          pr_number_from_ref('gh-readonly-queue/master/pr--' + sha), None)
    check('a queue ref whose sha is not a sha is not a queue ref',
          pr_number_from_ref('gh-readonly-queue/master/pr-2285-notasha'), None)
    check('an empty ref names no pull request', pr_number_from_ref(''), None)
    check('a missing ref names no pull request', pr_number_from_ref(None), None)
    check('a queue ref with anything after the sha is not a queue ref',
          pr_number_from_ref(f'gh-readonly-queue/master/pr-2285-{sha}/extra'), None)
    check('a queue ref is matched from the start, not anywhere in the string',
          pr_number_from_ref(f'xgh-readonly-queue/master/pr-2285-{sha}'), None)

    check('a merge_group run publishes at the queue head',
          publish_target('merge_group', 'b' * 40, sha), sha)
    check('a pull_request run publishes at the pull request head',
          publish_target('pull_request', 'b' * 40, sha), 'b' * 40)
    check('an issue_comment run publishes at the pull request head',
          publish_target('issue_comment', 'b' * 40, sha), 'b' * 40)
    # The fallback trap: a merge_group run with a pull request head available and no queue head
    # must refuse, because the pull request head is the commit the queue is not reading.
    for name, kwargs in (
            ('a merge_group run with no queue head refuses rather than using the pull request head',
             dict(event='merge_group', pr_head='b' * 40, merge_group_head='')),
            ('a merge_group run whose queue head is not a sha refuses',
             dict(event='merge_group', pr_head='b' * 40, merge_group_head='not-a-sha')),
            ('a pull_request run with no head refuses', dict(event='pull_request', pr_head='')),
            ('an unknown event with no head refuses', dict(event='', pr_head='')),
    ):
        cases += 1
        try:
            got = publish_target(**kwargs)
        except ValueError as err:
            got = 'refused'
            if not str(err):
                failures += 1
                print(f'  SELF-TEST FAIL {name}: refused with no message')
                continue
        if got == 'refused':
            print(f'  self-test ok: {name}')
        else:
            failures += 1
            print(f'  SELF-TEST FAIL {name}: returned {got!r} instead of refusing')

    print(f'merge_group_target self-test: {cases - failures} of {cases} cases behaved as intended')
    return failures


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--ref', help='github.event.merge_group.head_ref')
    ap.add_argument('--publish-target', action='store_true',
                    help='print the sha the verdict-lanes run is published at')
    ap.add_argument('--event', default='', help='github.event_name')
    ap.add_argument('--pr-head', default='', help="the pull request's head sha")
    ap.add_argument('--merge-group-head', default='', help='github.event.merge_group.head_sha')
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args(argv[1:])

    if args.self_test:
        return 1 if self_test() else 0
    if args.publish_target:
        try:
            print(publish_target(args.event, args.pr_head, args.merge_group_head))
        except ValueError as err:
            print(f'::error::{err}', file=sys.stderr)
            return 2
        return 0
    if args.ref is not None:
        number = pr_number_from_ref(args.ref)
        if number is None:
            print(f'::error::the merge queue ref {args.ref!r} does not name a pull request; the '
                  'shape is gh-readonly-queue/<base>/pr-<number>-<sha>', file=sys.stderr)
            return 2
        print(number)
        return 0
    print('nothing to do: pass --ref, --publish-target or --self-test', file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
