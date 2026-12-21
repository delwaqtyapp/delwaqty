#!/usr/bin/env python3
"""Refuse a customer read that is not bounded, in a repository impl.

Why this exists: the 20-second customer read timeout landed on eleven reads and
left the rest unbounded, so the product page, the reviews page and the cart could
still show a spinner that never stops on a stalled connection - the same defect
the founder had been told was fixed. #2038 fixed the twelve that remained and its
test asserts a property: with never-completing mocks, 19 seconds is no error and
21 seconds is the app's TimeoutException. A property test cannot see a thirteenth
unbounded read added tomorrow, because the new site is not in the tree the test
enumerates. This check enumerates the sites.

What it does. It globs every repository impl under `lib/` -
`lib/**/*_repository_impl.dart`, forty-three files - finds every `await` in them,
and requires the awaited chain to end `.withCustomerReadTimeout()` with no
`limit:` argument - or the site to be listed in tool/read_bounds_baseline.txt as
"path:method - why it is not a read". A site that joins the population fails. A
baseline line whose site is no longer unbounded also fails, so a listed method
that becomes bounded cannot stay listed.

The list can still grow, and saying otherwise would be the overclaim this
repository keeps finding: a new unbounded method fails with NEW UNBOUNDED at exit
1, and the same tree with one added baseline line passes at exit 0. What the
stale-line rule buys is that the list cannot lie about a site that no longer
needs it - not that it cannot be extended.

What it cannot do, stated so nobody reads more into a pass than is there:

* It reads text, not types. A read reached through a local variable
  (`final f = _dataSource.getThing(); await f;`) is flagged as a false positive
  rather than missed. Over-flagging is the safe direction; the fix is a baseline
  line, not a cleverer regex.
* It cannot prove the bound is short. It only rejects an explicit `limit:`
  argument, so `.withCustomerReadTimeout(limit: Duration(days: 1))` written
  without the named argument, or a bound applied by a helper with another name,
  is invisible here.
* It cannot see reads outside its glob. It reads `lib/**/*_repository_impl.dart`;
  a repository file not named `*_repository_impl.dart`, one outside `lib/`, or a
  read made straight from a widget is not in the population at all.
* It cannot see a bound whose TimeoutException is swallowed, or a bound applied
  and never awaited. That is #2038's property test, and the two guards are
  complementary: this one counts the sites, that one proves the behaviour. Neither
  implies the other.
* The key is `path:method`, so an unbounded read added inside a method already
  listed as a write is invisible to it. The list stops a new site appearing; it
  does not stop a new read joining an old site. That is the price of a key that
  does not move with every edit above it, and it is stated here, in the baseline's
  own header, and in the step that runs this check.

The structural fix that would end this: move the bound into the datasource, so
every read method returns `.withCustomerReadTimeout()` and an impl physically
cannot omit it. The checker would then shrink to "every read method in the
datasource files is bounded". That is a refactor over about nineteen datasource
files and their tests, not a guard, so this check is what holds until then.

Usage:
    python3 tool/check_read_bounds.py [--root DIR] [--baseline PATH]

Exit codes:
    0  every await is either bounded or at a site the baseline lists, and every
       baseline line still names a site that has an unbounded await. It does not
       mean every await is bounded: with a per-method key, a tree exits 0 with an
       unbounded await inside a method the baseline already lists.
    1  a site joined the population, a baseline line went stale, a chain passes an
       explicit limit, or there were no impl files to read at all
"""
import argparse
import glob
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

IMPL_GLOBS = (
    # The whole population, not the convenient half: a glob that read one tree and
    # called itself "the repository impl files" was false for 31 files excluded by
    # nothing but their path, including the reviews read this guard was written for.
    'lib/**/*_repository_impl.dart',
)
BASELINE = 'tool/read_bounds_baseline.txt'

BOUND = '.withCustomerReadTimeout'

# A method that returns a future or a stream, at class-member indent. The site key
# is the file and this name, so two unbounded awaits in one method share a line.
# Greedy `.*>` because a return type nests: Future<List<CatalogCategory>>. A
# signature that wraps puts the name on the next line, and a getter has no
# parentheses at all; both are matched so a site is never attributed to the file.
METHOD = re.compile(
    r'^  (?:@override\s*)?(?:Future|Stream)<.*>\s+(\w+)\s*\(')
METHOD_TYPE_ONLY = re.compile(r'^  (?:@override\s*)?(?:Future|Stream)<.*>\s*$')
METHOD_NEXT_NAME = re.compile(r'^\s+(\w+)\s*\(')
METHOD_GETTER = re.compile(
    r'^  (?:@override\s*)?(?:Future|Stream)<.*>\s+get\s+(\w+)')

# A comment is a note to a reader. A commented-out await is not a site.
LINE_COMMENT = re.compile(r'(?<!:)//.*$')


def strip_comment(line):
    """Drop a `//` comment, keeping a `://` inside a string or a URL."""
    return LINE_COMMENT.sub('', line)


def load_baseline(path):
    """Return (entries, problems) for `path:method - reason` lines."""
    entries = {}
    problems = []
    if not os.path.exists(path):
        return entries, problems
    with open(path, encoding='utf-8') as handle:
        for number, raw in enumerate(handle, 1):
            line = raw.rstrip('\n')
            if not line.strip() or line.lstrip().startswith('#'):
                continue
            if ' - ' not in line:
                problems.append(
                    '%s:%d: a baseline line needs "path:method - why it is not a read"'
                    % (path, number))
                continue
            key, reason = line.split(' - ', 1)
            key = key.strip()
            if ':' not in key or not reason.strip():
                problems.append(
                    '%s:%d: a baseline line needs "path:method - why it is not a read"'
                    % (path, number))
                continue
            entries[key] = reason.strip()
    return entries, problems


def statement_at(lines, index, column):
    """The awaited statement starting at lines[index][column], joined to its `;`."""
    text = lines[index][column:]
    row = index
    while ';' not in text and row + 1 < len(lines) and row - index < 40:
        row += 1
        text += ' ' + strip_comment(lines[row]).strip()
    return ' '.join(text.split())


def scan_file(path, rel):
    """Return (bounded, unbounded, problems) for one impl file."""
    bounded = []
    unbounded = []
    problems = []
    with open(path, encoding='utf-8') as handle:
        lines = [strip_comment(line) for line in handle.read().splitlines()]
    method = '<top level>'
    for index, line in enumerate(lines):
        found = METHOD.match(line) or METHOD_GETTER.match(line)
        if found:
            method = found.group(1)
        elif METHOD_TYPE_ONLY.match(line):
            for follow in lines[index + 1:index + 3]:
                wrapped = METHOD_NEXT_NAME.match(follow)
                if wrapped:
                    method = wrapped.group(1)
                    break
        column = line.find('await ')
        if column < 0:
            continue
        site = '%s:%s' % (rel, method)
        statement = statement_at(lines, index, column)
        at = statement.find(BOUND)
        if at < 0:
            unbounded.append((site, statement))
            continue
        tail = statement[at + len(BOUND):]
        args = tail[:tail.find(')')] if ')' in tail else tail
        if 'limit' in args:
            problems.append(
                '%s passes an explicit limit: %s' % (site, statement[:160]))
            continue
        bounded.append(site)
    return bounded, unbounded, problems


def scan(root, baseline_path):
    """Return (summary lines, problems)."""
    impls = sorted({path for pattern in IMPL_GLOBS
                    for path in glob.glob(os.path.join(root, pattern),
                                          recursive=True)})
    if not impls:
        return [], ['no %s under %s, so nothing was checked'
                    % (' or '.join(IMPL_GLOBS), root)]
    entries, problems = load_baseline(baseline_path)
    bounded = []
    unbounded = []
    for path in impls:
        rel = os.path.relpath(path, root).replace(os.sep, '/')
        found_bounded, found_unbounded, found_problems = scan_file(path, rel)
        bounded.extend(found_bounded)
        unbounded.extend(found_unbounded)
        problems.extend(found_problems)

    sites = sorted({site for site, _ in unbounded})
    for site, statement in sorted(unbounded):
        if site not in entries:
            problems.append(
                'NEW UNBOUNDED: %s - %s' % (site, statement[:160]))
    for key in sorted(entries):
        if key not in sites:
            problems.append(
                '%s is in the baseline and no await there is unbounded: delete '
                'the line' % key)

    baselined_awaits = len([1 for site, _ in unbounded if site in entries])
    new_awaits = len(unbounded) - baselined_awaits
    summary = [
        'READ BOUNDS: %d await occurrences in %d repository impl files'
        % (len(bounded) + len(unbounded), len(impls)),
        'BOUND: %d await occurrences' % len(bounded),
        'BASELINED: %d await occurrences at %d sites'
        % (baselined_awaits, len([s for s in sites if s in entries])),
        'UNBOUNDED: %d await occurrences at %d sites'
        % (new_awaits, len([s for s in sites if s not in entries])),
    ]
    for site in sorted(set(bounded)):
        summary.append('BOUND     %s' % site)
    for site in sites:
        summary.append('BASELINED %s - %s' % (site, entries.get(site, '')))
    return summary, problems


def self_test():
    """Fixtures: the shapes this check must fail on, and the one it must pass."""
    failures = []

    def build(files, baseline=None):
        base = tempfile.mkdtemp(prefix='read-bounds-')
        impl_dir = os.path.join(base, 'lib', 'data', 'repositories')
        os.makedirs(impl_dir)
        for name, text in files.items():
            with open(os.path.join(impl_dir, name), 'w', encoding='utf-8') as handle:
                handle.write(text)
        path = os.path.join(base, 'baseline.txt')
        with open(path, 'w', encoding='utf-8') as handle:
            handle.write(baseline or '')
        return base, path

    bounded_read = (
        'class A {\n'
        '  @override\n'
        '  Future<int> readIt() async {\n'
        '    return await _dataSource.getIt().withCustomerReadTimeout();\n'
        '  }\n'
        '}\n')
    unbounded_read = (
        'class A {\n'
        '  @override\n'
        '  Future<int> readIt() async {\n'
        '    return await _dataSource.getIt();\n'
        '  }\n'
        '}\n')
    explicit_limit = (
        'class A {\n'
        '  Future<int> readIt() async {\n'
        '    return await _dataSource.getIt()\n'
        '        .withCustomerReadTimeout(limit: Duration(minutes: 5));\n'
        '  }\n'
        '}\n')

    # A bounded read passes.
    base, path = build({'a_repository_impl.dart': bounded_read})
    _, problems = scan(base, path)
    if problems:
        failures.append('a bounded read should pass, got: %s' % '; '.join(problems)[:200])

    # An unbounded read that nobody baselined fails.
    base, path = build({'a_repository_impl.dart': unbounded_read})
    _, problems = scan(base, path)
    if not any('NEW UNBOUNDED' in p for p in problems):
        failures.append('an unbounded read should fail, got: %s'
                        % ('; '.join(problems) or 'no problem'))

    # The same site, baselined, passes.
    base, path = build({'a_repository_impl.dart': unbounded_read},
                       'lib/data/repositories/a_repository_impl.dart:readIt - a write, not a read\n')
    _, problems = scan(base, path)
    if problems:
        failures.append('a baselined site should pass, got: %s' % '; '.join(problems)[:200])

    # A baseline line whose site became bounded fails, so the list only shrinks.
    base, path = build({'a_repository_impl.dart': bounded_read},
                       'lib/data/repositories/a_repository_impl.dart:readIt - a write, not a read\n')
    _, problems = scan(base, path)
    if not any('delete the line' in p for p in problems):
        failures.append('a stale baseline line should fail, got: %s'
                        % ('; '.join(problems) or 'no problem'))

    # An explicit limit is refused even though the chain is bounded.
    base, path = build({'a_repository_impl.dart': explicit_limit})
    _, problems = scan(base, path)
    if not any('explicit limit' in p for p in problems):
        failures.append('an explicit limit should fail, got: %s'
                        % ('; '.join(problems) or 'no problem'))

    # Nothing to read is a failure, not a pass.
    base = tempfile.mkdtemp(prefix='read-bounds-empty-')
    _, problems = scan(base, os.path.join(base, 'baseline.txt'))
    if not any('nothing was checked' in p for p in problems):
        failures.append('an empty tree should fail, got: %s'
                        % ('; '.join(problems) or 'no problem'))

    if failures:
        print('SELF-TEST FAILED')
        for failure in failures:
            print('  %s' % failure)
        return 1
    print('SELF-TEST PASSED: 6 fixtures (bounded, unbounded, baselined, stale, '
          'explicit limit, empty tree)')
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', default=ROOT)
    parser.add_argument('--baseline',
                        default=os.path.join(ROOT, BASELINE))
    parser.add_argument('--self-test', action='store_true')
    args = parser.parse_args(argv)

    if args.self_test:
        return self_test()

    baseline_path = args.baseline
    if not os.path.isabs(baseline_path):
        baseline_path = os.path.join(args.root, baseline_path)
    summary, problems = scan(args.root, baseline_path)
    for line in summary:
        print(line)
    if problems:
        print('')
        print('READ BOUNDS REFUSED:')
        for problem in problems:
            print('  %s' % problem)
        return 1
    print('')
    print('every await site is bounded, and every baseline line still names one '
          'that is not')
    print('this reads text, not types: a read through a local variable is flagged '
          'rather than missed, an explicit limit is the only thing it rejects, and '
          'reads outside %s are not in the population'
          % ' or '.join(IMPL_GLOBS))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
