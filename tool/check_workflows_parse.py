#!/usr/bin/env python3
"""Every workflow file parses, with no duplicate keys, and says so with a count.

This was an inline heredoc inside .github/workflows/workflow-lint.yml. It is a file now for one
reason: `tool/preflight.sh` has to run the same check before a push, and a second copy of a check is
how a preflight goes green while CI goes red. One file, two callers.

Duplicate keys are the failure this exists for. YAML lets a mapping repeat a key and keeps the last
one, so a workflow with `on:` twice, or a job with two `steps:`, loads on GitHub as whichever one came
second - silently, with no warning anywhere.

Usage:
    python3 tool/check_workflows_parse.py [dir]

Exit codes: 0 every file loads, 1 at least one does not, 2 pyyaml is not installed.
"""
import glob
import io
import os
import sys

try:
    import yaml
except ImportError:
    print('check_workflows_parse: pyyaml is not installed, so this check cannot answer '
          '(pip install pyyaml)', file=sys.stderr)
    sys.exit(2)


class Strict(yaml.SafeLoader):
    pass


def mapping(loader, node, deep=False):
    seen = set()
    out = {}
    for key_node, value_node in node.value:
        key = loader.construct_object(key_node, deep=deep)
        if key in seen:
            raise yaml.YAMLError('duplicate key %r at line %d'
                                 % (key, key_node.start_mark.line + 1))
        seen.add(key)
        out[key] = loader.construct_object(value_node, deep=deep)
    return out


Strict.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, mapping)


SELF_TEST_CASES = [
    # name, files, expected exit, phrase the output must contain, phrase it must not contain
    ('a good workflow parses', {'a.yml': 'on: push\njobs:\n  j:\n    steps:\n      - run: echo hi\n'},
     0, '1 workflow file(s) parse, 1 job(s)', ''),
    # The case this checker exists for: YAML keeps the LAST duplicate key, so a workflow with two
    # `on:` keys loads on GitHub as whichever came second, silently.
    ('a duplicate on: is refused',
     {'b.yml': 'on: push\non: pull_request\njobs:\n  j:\n    steps:\n      - run: echo hi\n'},
     1, 'duplicate key', ''),
    ('a job with no steps is refused',
     {'c.yml': 'on: push\njobs:\n  j:\n    runs-on: ubuntu-latest\n'}, 1, 'has no steps', ''),
    ('a file that is not a mapping is refused', {'d.yml': '- just\n- a list\n'}, 1, 'not a mapping', ''),
    ('a workflow with no on: is refused',
     {'e.yml': 'jobs:\n  j:\n    steps:\n      - run: echo hi\n'}, 1, 'missing top-level key(s): on', ''),
    ('an empty directory is refused rather than passed',
     {}, 1, 'no workflow files found', 'ok '),
]


def self_test():
    import tempfile
    failures = []
    for name, files, want_code, want_phrase, want_absent in SELF_TEST_CASES:
        with tempfile.TemporaryDirectory() as tmp:
            for fn, body in files.items():
                with open(os.path.join(tmp, fn), 'w', encoding='utf-8') as fh:
                    fh.write(body)
            buf = io.StringIO()
            saved = sys.stdout
            sys.stdout = buf
            try:
                code = main([tmp])
            finally:
                sys.stdout = saved
            text = buf.getvalue()
            ok = (code == want_code and want_phrase in text
                  and (not want_absent or want_absent not in text))
            print('%-4s %-52s exit=%d want=%d' % ('ok' if ok else 'FAIL', name, code, want_code))
            if not ok:
                failures.append('%s: exit %d (wanted %d), phrase %r %s\n%s'
                                % (name, code, want_code, want_phrase,
                                   'present' if want_phrase in text else 'absent', text))
    if failures:
        print('\nSELF-TEST FAILED - %d of %d cases did not fire as expected:\n%s'
              % (len(failures), len(SELF_TEST_CASES), '\n'.join(failures)))
        return 1
    print('\nself-test: %d case(s), every one fired as expected' % len(SELF_TEST_CASES))
    return 0


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    if '--self-test' in argv:
        return self_test()
    where = argv[0] if argv else '.github/workflows'
    files = sorted(glob.glob(os.path.join(where, '*.yml')) + glob.glob(os.path.join(where, '*.yaml')))
    if not files:
        print('::error::no workflow files found under %s' % where)
        return 1
    bad = 0
    jobs = 0
    for path in files:
        try:
            with open(path, encoding='utf-8') as fh:
                doc = yaml.load(fh, Loader=Strict)
        except Exception as exc:
            print('::error file=%s::%s' % (path, exc))
            bad += 1
            continue
        if not isinstance(doc, dict):
            print('::error file=%s::not a mapping' % path)
            bad += 1
            continue
        # PyYAML reads YAML 1.1, where the bare key `on` is the boolean True. Either spelling is the
        # same key to GitHub.
        triggers = 'on' in doc or True in doc
        missing = [k for k in ('jobs',) if k not in doc]
        if not triggers:
            missing.append('on')
        if missing:
            print('::error file=%s::missing top-level key(s): %s' % (path, ', '.join(missing)))
            bad += 1
            continue
        for name, job in (doc.get('jobs') or {}).items():
            jobs += 1
            if not isinstance(job, dict) or not job.get('steps'):
                print('::error file=%s::job %r has no steps' % (path, name))
                bad += 1
        print('ok %s (%d jobs)' % (path, len(doc.get('jobs') or {})))
    if bad:
        print('::error::%d workflow file(s) would not load on GitHub' % bad)
        return 1
    print('check_workflows_parse: %d workflow file(s) parse, %d job(s), no duplicate keys'
          % (len(files), jobs))
    return 0


if __name__ == '__main__':
    sys.exit(main())
