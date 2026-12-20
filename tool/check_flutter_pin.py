#!/usr/bin/env python3
"""One Flutter version, declared once, and every workflow reads it.

Why this exists: the version was written down five times, once per workflow, as
its own `env: FLUTTER_VERSION: '3.50.1'`. Five copies that agree by luck are not a
pin. The day one of them is edited, or a lane installs whatever its sandbox has,
the same commit is built by two toolchains - and the two things that notice are
the generated localizations and the golden images, both of which fail as if the
change under review were wrong.

What this proves: every workflow either installs Flutter from the pin or does not
install it at all; no workflow writes a version down; and the pin itself is a
single plain version.

What this does not prove, and does not claim:

  * It does not know which SDK a lane used. Nothing outside a run can: the
    sandbox is not this repository. What it removes is the repository's own
    second opinion about the version, so a lane that reads the pin and a runner
    that reads the pin cannot disagree.
  * It does not check that the pinned version exists, or that it is the newest,
    or that it is the one the app is tested against elsewhere. It checks that
    there is one.
  * It reads the workflow YAML as text. A version hidden in a composite action,
    a Dockerfile or a script invoked from a workflow is not seen here.

Usage:
    python3 tool/check_flutter_pin.py [--root DIR] [--self-test]

Exit codes:
    0  one pin, and every workflow that installs Flutter reads it
    1  a workflow writes a version down, installs Flutter without the pin, or
       reads the old env name
    2  there was nothing to read: no pin file, or no workflows. An empty input is
       not a pass.
"""
import argparse
import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

PIN_FILE = '.flutter-version'
PIN_SHAPE = re.compile(r'^\d+\.\d+\.\d+$')
# A version written into a workflow: either the action's own input or the env
# name the five copies used. Both are the defect this check exists to remove.
LITERAL = re.compile(r"(?:flutter-version|FLUTTER_VERSION)\s*:\s*['\"]?(\d+\.\d+\.\d+)")
# The name that no longer exists anywhere: after the pin moves to the file, a
# workflow that still reads env.FLUTTER_VERSION reads nothing and installs the
# action's default.
OLD_ENV = re.compile(r'env\.FLUTTER_VERSION')
INSTALLS = 'subosito/flutter-action'


def read_pin(root):
    """Return (version, problem)."""
    path = os.path.join(root, PIN_FILE)
    try:
        with open(path, encoding='utf-8') as fh:
            text = fh.read()
    except OSError as exc:
        return None, '%s could not be read: %s' % (PIN_FILE, exc)
    lines = [ln.strip() for ln in text.splitlines() if ln.strip()]
    if len(lines) != 1:
        return None, ('%s must hold exactly one line, and holds %d. Two versions in one file is '
                      'the same defect as two files with one version.' % (PIN_FILE, len(lines)))
    if not PIN_SHAPE.match(lines[0]):
        return None, ('%s holds %r, which is not a plain x.y.z version. A range, a channel or a '
                      'branch would let two runners install two SDKs and both call it the pin.'
                      % (PIN_FILE, lines[0]))
    return lines[0], None


def scan(root):
    """Return (workflows_read, pin, problems)."""
    pin, problem = read_pin(root)
    files = sorted(glob.glob(os.path.join(root, '.github', 'workflows', '*.yml')) +
                   glob.glob(os.path.join(root, '.github', 'workflows', '*.yaml')))
    if not files:
        return 0, pin, ['%s/.github/workflows has no workflow file, so nothing was read. An '
                        'empty input is not a pass.' % root]
    problems = [problem] if problem else []
    for path in files:
        rel = os.path.relpath(path, root)
        try:
            with open(path, encoding='utf-8') as fh:
                text = fh.read()
        except OSError as exc:
            problems.append('%s could not be read: %s' % (rel, exc))
            continue
        for m in LITERAL.finditer(text):
            problems.append(
                '%s:%d writes the Flutter version down as %s. %s is the one place it is declared; '
                'a workflow reads it instead of repeating it, or the copies drift and two runners '
                'build the same commit with two SDKs.' % (rel, text[:m.start()].count('\n') + 1,
                                                          m.group(1), PIN_FILE))
        if OLD_ENV.search(text):
            problems.append(
                '%s reads env.FLUTTER_VERSION, which no longer exists: the value now comes from '
                '%s, so this reference resolves to nothing and the action installs its own '
                'default.' % (rel, PIN_FILE))
        if INSTALLS in text and PIN_FILE not in text:
            problems.append(
                '%s installs Flutter but never reads %s. A workflow that installs the action\'s '
                'default is a toolchain nobody chose.' % (rel, PIN_FILE))
    return len(files), pin, problems


def self_test():
    """Each case is a fixture, and each case fails on its own rule."""
    import tempfile
    cases = [
        # label, pin file body or None, {workflow name: body}, expected problem count
        ('a workflow that reads the pin is clean', '3.50.1\n',
         {'ci.yml': '      - uses: subosito/flutter-action@v2\n        with:\n'
                    '          flutter-version: ${{ steps.pin.outputs.version }}\n'
                    '      - run: echo "version=$(cat .flutter-version)" >> "$GITHUB_OUTPUT"\n'}, 0),
        # The fixture reads the pin as well, so the only thing wrong with it is the
        # literal: a case that trips two rules at once cannot say which one fired.
        ('a literal version in a workflow is refused', '3.50.1\n',
         {'ci.yml': '      - uses: subosito/flutter-action@v2\n        with:\n'
                    '          flutter-version: \'3.47.9\'\n'
                    '      - run: echo $(cat .flutter-version)\n'}, 1),
        ('a literal that agrees with the pin is still refused', '3.50.1\n',
         {'ci.yml': '      - uses: subosito/flutter-action@v2\n        with:\n'
                    '          flutter-version: \'3.50.1\'\n'
                    '      - run: echo $(cat .flutter-version)\n'}, 1),
        ('installing Flutter without reading the pin is refused', '3.50.1\n',
         {'ci.yml': '      - uses: subosito/flutter-action@v2\n'}, 1),
        ('reading the old env name is refused', '3.50.1\n',
         {'ci.yml': '      - uses: subosito/flutter-action@v2\n        with:\n'
                    '          flutter-version: ${{ env.FLUTTER_VERSION }}\n'
                    '      - run: echo $(cat .flutter-version)\n'}, 1),
        ('a missing pin is refused', None,
         {'ci.yml': '      - uses: subosito/flutter-action@v2\n'
                    '      - run: echo $(cat .flutter-version)\n'}, 1),
        ('a pin with two lines is refused', '3.50.1\n3.47.9\n',
         {'ci.yml': '      - uses: subosito/flutter-action@v2\n'
                    '      - run: echo $(cat .flutter-version)\n'}, 1),
        ('a pin that is a channel is refused', 'stable\n',
         {'ci.yml': '      - uses: subosito/flutter-action@v2\n'
                    '      - run: echo $(cat .flutter-version)\n'}, 1),
    ]
    failures = []
    for label, pin, workflows, want in cases:
        root = tempfile.mkdtemp(prefix='flutter-pin-selftest-')
        os.makedirs(os.path.join(root, '.github', 'workflows'))
        if pin is not None:
            with open(os.path.join(root, PIN_FILE), 'w', encoding='utf-8') as fh:
                fh.write(pin)
        for name, body in workflows.items():
            with open(os.path.join(root, '.github', 'workflows', name), 'w', encoding='utf-8') as fh:
                fh.write(body)
        _, _, problems = scan(root)
        if len(problems) != want:
            failures.append('%s: expected %d problem(s), got %d: %s'
                            % (label, want, len(problems), '; '.join(problems)[:200]))

    # Nothing to read is a refusal, not a pass.
    empty = tempfile.mkdtemp(prefix='flutter-pin-empty-')
    with open(os.path.join(empty, PIN_FILE), 'w', encoding='utf-8') as fh:
        fh.write('3.50.1\n')
    read, _, problems = scan(empty)
    if read or not problems:
        failures.append('a tree with no workflows should refuse, got %d read, %d problem(s)'
                        % (read, len(problems)))

    # The exit status is part of the contract and lives in main, so run the command.
    import subprocess
    script = os.path.abspath(__file__)
    bare = tempfile.mkdtemp(prefix='flutter-pin-exit-')
    r = subprocess.run([sys.executable, script, '--root', bare], capture_output=True, text=True)
    if r.returncode != 2:
        failures.append('an empty input should exit 2, got rc=%d' % r.returncode)
    good = tempfile.mkdtemp(prefix='flutter-pin-exit-')
    os.makedirs(os.path.join(good, '.github', 'workflows'))
    with open(os.path.join(good, PIN_FILE), 'w', encoding='utf-8') as fh:
        fh.write('3.50.1\n')
    with open(os.path.join(good, '.github', 'workflows', 'a.yml'), 'w', encoding='utf-8') as fh:
        fh.write('      - uses: subosito/flutter-action@v2\n'
                 '      - run: echo $(cat .flutter-version)\n')
    r = subprocess.run([sys.executable, script, '--root', good], capture_output=True, text=True)
    if r.returncode != 0:
        failures.append('a clean tree should exit 0, got rc=%d out=%r' % (r.returncode, r.stdout[-200:]))

    if failures:
        for f in failures:
            sys.stderr.write('check_flutter_pin --self-test: %s\n' % f)
        return 1
    print('check_flutter_pin --self-test: %d case(s), all as expected' % (len(cases) + 3))
    return 0


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument('--self-test', action='store_true')
    ap.add_argument('--root', default=None)
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    root = args.root or ROOT
    read, pin, problems = scan(root)
    for p in problems:
        print('flutter_pin: %s' % p)
    print('flutter_pin: %d workflow file(s) read, pin %s, %d problem(s)'
          % (read, pin or '(none)', len(problems)))
    if read == 0:
        print('flutter_pin: REFUSED - there was nothing to read, so a clean result would be a '
              'claim about nothing (exit 2)')
        return 2
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
