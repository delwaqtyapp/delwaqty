#!/usr/bin/env python3
"""Fail a full-history secret sweep on any finding that is not already known.

The pull request check is diff-scoped on purpose: a green "Secret scan" on a PR means
"nothing in this diff", which is the right signal for a PR and is what keeps it fast.
It has never claimed anything about the repository, and until this exists nothing else
did either - the only whole-history run was a manual dispatch, so the 45 findings it
produced were read on the day somebody remembered to look.

This is the comparator for the weekly sweep. It reads the JSON report gitleaks writes
over the whole history and compares it with a committed register of fingerprints:

  * a finding whose fingerprint is not in the register fails the run, named by rule,
    file, line and commit;
  * a register entry that no longer appears fails the run too - an entry that cannot be
    reproduced records what used to be true, and a register that only grows stops being
    a register;
  * a missing or empty register REFUSES. It does not pass, and it does not record
    itself: a sweep that seeds its own baseline has accepted whatever was in the
    repository on the day it first ran, which is the one thing a secret register must
    never do.

A FAILED SCAN IS NOT A CLEAN ONE, AND THAT IS MEASURED, NOT IMAGINED. gitleaks 8.21.2,
run over this repository's full history on 2026-12-27, died with `git index-pack died of
signal 7` and then printed "no leaks found" and exited 0. The report it wrote was an empty
list. So the emptiness checks below are load-bearing and not defensive tidiness: an empty
report against a populated register makes every entry stale and the run red, which is the
only thing standing between a broken scan and a green sweep. Do not relax them, and do not
add a path where an empty report is read as "nothing to see".

Seeding the register is a deliberate act with the report in front of you:

    gitleaks detect --source . --redact --report-format=json --report-path=/tmp/h.json
    python3 tool/check_secret_history.py --report /tmp/h.json \
        --baseline .gitleaks-history-baseline.txt --record

and the file it writes is then reviewed like any other register.

Usage:
    python3 tool/check_secret_history.py --report R.json --baseline B.txt [--record]
    python3 tool/check_secret_history.py --self-test
Exit codes: 0 every finding is known and every entry reproduces; 1 a new or stale
finding; 2 the register is missing, empty, or the report cannot be read.
"""

import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gha  # noqa: E402

BASELINE_HEADER = """\
# .gitleaks-history-baseline.txt - the full-history findings this repository has read and
# accepted, one gitleaks fingerprint per line.
#
# A fingerprint is <commit>:<file>:<rule>:<line>. It identifies a finding without carrying the
# value: the sweep runs with --redact, so nothing in the report or in this file is a secret.
# `#` starts a comment; each entry carries its rule, file, line and commit so a reader can look
# at what it is without re-running the scan.
#
# WHAT AN ENTRY MEANS. Somebody read the finding and decided it is not a live credential: a
# historical key that has been rotated or revoked, a fixture, a public key that is public by
# design. The reason is on the entry. A rotation is the moment to delete the entry.
#
# IT IS A RATCHET. An entry that stops appearing in the report fails the run, so the list can
# only shrink without someone deliberately editing it in the same change that made the entry
# stale.
#
# PROVENANCE OF THIS LIST. 40 findings, from a `Secret scan` dispatch at master 97b5c380 on
# 2026-12-27, artifact gitleaks-results-97b5c380-52dc5eeb.sarif. That run reported 45; the five
# jwt findings are not registered because .gitleaks.toml excuses the staging anon key's value
# outright - the note below says why - so 40 is the number that is left to accept by name. The run
# was checked for the index-pack failure mode before its count was trusted: 45 findings, no
# "no leaks found" after a failed scan. Read and classified the same day; no value from the report
# is reproduced here.
#
# THE ONE ENTRY THAT IS NOT A PERMISSION SLIP. The R2 secret access key at
# lib/config/cloudflare_config_v2.dart was probed read-only against R2 on 2026-12-27 and returned
# HTTP 401 Unauthorized: the stored key grants no access. That is why it is accepted here rather
# than escalated. If that bucket is ever given a new key, this entry is not cover for it.
#
# THE FIVE jwt FINDINGS ARE NOT HERE. They are the staging project's publishable anon key, and
# .gitleaks.toml excuses that value outright, so the sweep no longer reports them - a register
# entry that stopped being reported would fail the ratchet, and excusing them in the allowlist is
# where that decision belongs because the value is public by design rather than historical.
"""


def fingerprints(report):
    """{fingerprint: finding} from a gitleaks JSON report.

    A finding without a Fingerprint field is keyed on the four fields it is built from, so
    a gitleaks version that stops emitting one does not silently compare everything as new.
    """
    out = {}
    for f in report:
        fp = f.get('Fingerprint') or f.get('fingerprint')
        if not fp:
            fp = '{}:{}:{}:{}'.format(f.get('Commit') or f.get('commit') or '',
                                      f.get('File') or f.get('file') or '',
                                      f.get('RuleID') or f.get('ruleID') or '',
                                      f.get('StartLine') or f.get('startLine') or '')
        out[fp] = {
            'rule': f.get('RuleID') or f.get('ruleID') or '',
            'file': f.get('File') or f.get('file') or '',
            'line': f.get('StartLine') or f.get('startLine') or '',
            'commit': (f.get('Commit') or f.get('commit') or '')[:12],
            'description': f.get('Description') or f.get('description') or '',
        }
    return out


def read_baseline(path):
    """The register's entries, and whether the file exists at all."""
    if not path or not os.path.exists(path):
        return set(), False
    entries = set()
    with open(path, encoding='utf-8') as fh:
        for line in fh:
            line = line.split('#', 1)[0].strip()
            if line:
                entries.add(line)
    return entries, True


PROVENANCE_MARKER = '# PROVENANCE OF THIS LIST.'


def provenance_problems(path):
    """The register's account of itself has to still be in the file.

    BASELINE_HEADER keeps a --record rewrite honest; it does nothing about a hand edit that drops
    the paragraph, and a property that is true today and asserted nowhere is exactly what this
    repository spent a night finding in other people's files.
    """
    try:
        with open(path, encoding='utf-8') as fh:
            text = fh.read()
    except OSError as err:
        return [f'the register could not be read: {err}']
    if PROVENANCE_MARKER not in text:
        return [f'{path} does not carry its PROVENANCE paragraph ({PROVENANCE_MARKER!r}), so the '
                f'count and the command behind it are no longer recorded where the register lives']
    return []


def write_baseline(path, entries):
    with open(path, 'w', encoding='utf-8') as fh:
        fh.write(BASELINE_HEADER)
        for fp in sorted(entries):
            fh.write(fp + '\n')


def compare(found, known):
    """(new, stale) - what the report has and the register does not, and the reverse."""
    return sorted(set(found) - known), sorted(known - set(found))


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--report')
    ap.add_argument('--baseline')
    ap.add_argument('--record', action='store_true',
                    help='write the report\'s fingerprints to the baseline (seeding it)')
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args(argv[1:])

    if args.self_test:
        return self_test()

    if not args.report or not args.baseline:
        print('--report and --baseline are both required: a sweep without a report checked '
              'nothing, and a sweep without a register cannot tell a known finding from a new '
              'one', file=sys.stderr)
        return 2
    try:
        with open(args.report, encoding='utf-8') as fh:
            report = json.load(fh)
    except (OSError, ValueError) as err:
        # An unreadable report is not an empty one. The difference between "gitleaks found
        # nothing" and "gitleaks did not run" is the whole point of the sweep.
        print(f'the gitleaks report {args.report} could not be read: {err}', file=sys.stderr)
        return 2
    if not isinstance(report, list):
        print(f'the gitleaks report {args.report} is not a list of findings', file=sys.stderr)
        return 2

    found = fingerprints(report)
    if not found:
        # Said out loud, because this line is the one a green sweep would otherwise hide behind:
        # a scan that failed writes an empty report, and "0 findings" is what both a clean history
        # and a broken scan look like from here. The register check below is what tells them apart.
        print('the sweep reported zero findings; if the run log shows a git or index-pack failure, '
              'that is a failed scan and not a clean history')

    if args.record:
        known, exists = read_baseline(args.baseline)
        if exists and known:
            print(f'{args.baseline} already lists {len(known)} finding(s). Recording over a '
                  f'register that has entries is how a new finding gets accepted without anyone '
                  f'reading it: edit the file, or delete it first if that is really the intent.',
                  file=sys.stderr)
            return 2
        write_baseline(args.baseline, set(found))
        print(f'recorded {len(found)} finding(s) into {args.baseline} - review the diff')
        return 0

    known, exists = read_baseline(args.baseline)
    if not exists:
        print(f'{args.baseline} does not exist, so this sweep has no register to compare with and '
              f'cannot tell a known finding from a new one. Seed it deliberately: run the sweep, '
              f'read the findings, and pass --record once.', file=sys.stderr)
        return 2
    if not known:
        print(f'{args.baseline} lists no findings. An empty register is not a clean history - it '
              f'is a register nobody has filled, and every finding in it would read as new.', file=sys.stderr)
        return 2

    prov = provenance_problems(args.baseline)
    if prov:
        for p in prov:
            print(p, file=sys.stderr)
        return 2

    new, stale = compare(found, known)
    # The annotations keep their file=/line= form, which the summary cannot express, so they are
    # printed as before and the full list is written beside them: the cap truncates the
    # annotations, never the summary.
    gha.write_summary(
        ["NEW secret finding (%s) in %s:%s at commit %s - not in the register"
         % (found[fp]["rule"], found[fp]["file"], found[fp]["line"], found[fp]["commit"]) for fp in new]
        + ["register entry %s no longer appears in the sweep - delete it; an entry that cannot be "
           "reproduced records what used to be true" % fp for fp in stale],
        heading="secret history sweep")
    # The file=/line= form only an annotation can carry, so these are printed here rather than
    # through gha.report - and the cap and the withheld line are taken from that module by hand,
    # because a page showing ten of forty and saying nothing is the defect, not the format.
    annotations = [('file=%s,line=%s::NEW secret finding (%s) in %s:%s at commit %s - not in the register'
                    % (found[fp]["file"], found[fp]["line"], found[fp]["rule"],
                       found[fp]["file"], found[fp]["line"], found[fp]["commit"])) for fp in new]
    annotations += ['::register entry %s no longer appears in the sweep - delete it; an entry that '
                    'cannot be reproduced records what used to be true' % fp for fp in stale]
    _emit_annotations(annotations)
    print(f'secret history sweep: {len(found)} finding(s), {len(known)} in the register, '
          f'{len(new)} new, {len(stale)} stale')
    return 1 if (new or stale) else 0


def _emit_annotations(annotations, stream=None):
    """Print at most the cap, then the withheld line. Returns the number of lines printed.

    EVERY finding is in `annotations`, new and stale alike, and this is the only place they are
    printed: the stale loop that used to sit below the cap printed each stale entry a second time,
    uncapped, so a sweep with forty stale fingerprints printed forty annotations under a line
    saying nine were annotated. A function that can be counted is what lets the self-test assert
    the bound instead of trusting the order of two loops.
    """
    out = stream if stream is not None else sys.stdout
    if not os.environ.get("GITHUB_STEP_SUMMARY"):
        # Same rule as gha.report: with no summary to point at, nothing is withheld.
        for text in annotations:
            print(('::error' + text) if text.startswith('::') else ('::error ' + text), file=out)
        return len(annotations)
    truncated = len(annotations) > gha.ANNOTATION_CAP
    shown = annotations[:gha.ANNOTATION_CAP - 1] if truncated else annotations
    for text in shown:
        if text.startswith('::'):
            print('::error' + text, file=out)        # already carries its own '::...' payload
        else:
            print('::error ' + text, file=out)       # 'file=...,line=...::...'
    if truncated:
        print('::error::%d finding(s) reported, %d annotated: the annotation cap is %d. The full '
              'list is in this step\'s summary, and the annotations are not the population.'
              % (len(annotations), gha.ANNOTATION_CAP - 1, gha.ANNOTATION_CAP), file=out)
    return len(shown) + (1 if truncated else 0)


def self_test():
    """The decision path, with reports and registers written by hand."""
    import tempfile

    failures = 0
    cases = 0

    def report_case(name, ok, detail=''):
        nonlocal failures, cases
        cases += 1
        if ok:
            print(f'  self-test ok: {name}')
        else:
            failures += 1
            print(f'  SELF-TEST FAIL {name}: {detail}')

    def run(args):
        import io
        import contextlib
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            rc = main(['check_secret_history.py'] + args)
        return rc, out.getvalue() + err.getvalue()

    # THE ANNOTATION BOUND, counted rather than trusted. The first cut of the withheld line left
    # the old stale loop in place below the cap, so every stale entry printed twice and the second
    # print was uncapped: forty stale fingerprints printed forty annotations under a sentence
    # saying nine were annotated. A case that asserts the count is what makes that impossible to
    # reintroduce quietly.
    import io
    many = ['file=f%d,line=1::NEW secret finding (r) in f%d:1 at commit c' % (i, i) for i in range(30)]
    many += ['::register entry stale-%d no longer appears in the sweep' % i for i in range(10)]
    # WITH a summary path the cap applies; without one nothing is withheld, because a local run
    # has no summary to fall back on and dropping findings there is worse than the CI truncation.
    sumpath = os.path.join(tempfile.mkdtemp(), 'summary.md')
    previous = os.environ.get('GITHUB_STEP_SUMMARY')
    os.environ['GITHUB_STEP_SUMMARY'] = sumpath
    try:
        buf = io.StringIO()
        printed = _emit_annotations(many, stream=buf)
        lines = [l for l in buf.getvalue().splitlines() if l]
        nobuf = io.StringIO()
        noprinted = None
        os.environ.pop('GITHUB_STEP_SUMMARY', None)
        noprinted = _emit_annotations(many, stream=nobuf)
        nolines = [l for l in nobuf.getvalue().splitlines() if l]
    finally:
        if previous is None:
            os.environ.pop('GITHUB_STEP_SUMMARY', None)
        else:
            os.environ['GITHUB_STEP_SUMMARY'] = previous
    report_case('with no summary path every finding is printed, not capped',
                noprinted == len(many) and len(nolines) == len(many),
                'printed=%s lines=%d of %d' % (noprinted, len(nolines), len(many)))
    report_case('the printed annotation count is bounded by the cap',
                printed == gha.ANNOTATION_CAP and len(lines) == gha.ANNOTATION_CAP,
                'printed=%d lines=%d' % (printed, len(lines)))
    report_case('the withheld line says how many were annotated',
                any(('%d annotated' % (gha.ANNOTATION_CAP - 1)) in l for l in lines),
                str(lines[-1:]))
    # Under the cap, where a stale entry is actually printed: the defect was that it printed
    # twice, once from the list and once from the loop left below the cap.
    small = ['file=a,line=1::NEW secret finding (r) in a:1 at commit c',
             '::register entry stale-x no longer appears in the sweep']
    sbuf = io.StringIO()
    _emit_annotations(small, stream=sbuf)
    report_case('a stale entry is printed once, not twice',
                sbuf.getvalue().count('register entry stale-x') == 1,
                'stale-x appears %d times' % sbuf.getvalue().count('register entry stale-x'))

    tmp = tempfile.mkdtemp()
    reg = os.path.join(tmp, 'baseline.txt')
    rep = os.path.join(tmp, 'report.json')

    def write_report(items):
        with open(rep, 'w', encoding='utf-8') as fh:
            json.dump(items, fh)

    a = {'Fingerprint': 'c1:file1:gcp-api-key:10', 'RuleID': 'gcp-api-key', 'File': 'file1',
         'StartLine': 10, 'Commit': 'c1' * 20}
    b = {'Fingerprint': 'c2:file2:jwt:3', 'RuleID': 'jwt', 'File': 'file2', 'StartLine': 3,
         'Commit': 'c2' * 20}

    # No register at all: a refusal, not a pass. The report exists, so the refusal is about the
    # register and not about the sweep never having run.
    write_report([a, b])
    rc, out = run(['--report', rep, '--baseline', reg])
    report_case('a missing register refuses rather than passing', rc == 2 and 'does not exist' in out, out)

    # Seed it, then the same report is clean.
    write_report([a, b])
    rc, out = run(['--report', rep, '--baseline', reg, '--record'])
    report_case('recording seeds the register', rc == 0 and os.path.exists(reg), out)
    rc, out = run(['--report', rep, '--baseline', reg])
    report_case('the same findings are clean against the register',
                rc == 0 and '0 new, 0 stale' in out, out)

    # A new finding fails, and is named.
    write_report([a, b, {'Fingerprint': 'c3:file3:generic-api-key:7', 'RuleID': 'generic-api-key',
                         'File': 'file3', 'StartLine': 7, 'Commit': 'c3' * 20}])
    rc, out = run(['--report', rep, '--baseline', reg])
    report_case('a new finding fails the sweep and names the file and rule',
                rc == 1 and 'file3' in out and 'generic-api-key' in out and '1 new' in out, out)

    # A stale entry fails too: the register is a ratchet.
    write_report([a])
    rc, out = run(['--report', rep, '--baseline', reg])
    # ONCE, through main(): the withheld-line cut left the old stale loop in place below the cap,
    # so a stale entry printed twice and the second print ignored the cap entirely. Counting the
    # occurrences in the run's own output is the case that catches a loop re-added below a
    # function that already prints the same list.
    report_case('a register entry that stopped appearing fails, and is named once',
                rc == 1 and 'no longer appears' in out and '1 stale' in out
                and out.count('no longer appears') == 1,
                out)

    # Recording over a register that has entries is refused.
    write_report([a, b])
    rc, out = run(['--report', rep, '--baseline', reg, '--record'])
    report_case('recording over a populated register is refused', rc == 2 and 'already lists' in out, out)

    # An empty register is a refusal, not a clean history.
    with open(reg, 'w', encoding='utf-8') as fh:
        fh.write('# nothing here yet\n')
    write_report([a])
    rc, out = run(['--report', rep, '--baseline', reg])
    report_case('an empty register refuses rather than reading as clean',
                rc == 2 and 'lists no findings' in out, out)

    # The register has to still say where its numbers came from. Its own file, so this case cannot
    # disturb the register the cases above share.
    prov_reg = os.path.join(tmp, 'no-provenance.txt')
    with open(prov_reg, 'w', encoding='utf-8') as fh:
        fh.write('c1:file1:gcp-api-key:10\n')
    rc, out = run(['--report', rep, '--baseline', prov_reg])
    report_case('a register that lost its provenance paragraph refuses',
                rc == 2 and 'PROVENANCE' in out, out)

    # A missing or unreadable report is a refusal: gitleaks not running is not gitleaks finding nothing.
    rc, out = run(['--report', os.path.join(tmp, 'nope.json'), '--baseline', reg])
    report_case('an unreadable report refuses', rc == 2 and 'could not be read' in out, out)
    with open(rep, 'w', encoding='utf-8') as fh:
        fh.write('{not json')
    rc, out = run(['--report', rep, '--baseline', reg])
    report_case('a malformed report refuses', rc == 2 and 'could not be read' in out, out)

    # A finding with no Fingerprint field is still keyed on its own fields.
    write_report([{'RuleID': 'jwt', 'File': 'f', 'StartLine': 9, 'Commit': 'd' * 40}])
    rc, out = run(['--report', rep, '--baseline', reg, '--record'])
    report_case('a finding with no fingerprint field is keyed from its own fields',
                rc == 0 and 'dddddddddddd:f:jwt:9' in open(reg, encoding='utf-8').read(), out)

    print(f'check_secret_history self-test: {cases - failures} of {cases} cases behaved as intended')
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
