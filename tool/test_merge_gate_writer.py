#!/usr/bin/env python3
"""The one write that decides whether a pull request may merge, exercised.

`.github/workflows/merge-gate.yml` writes the required check `verdict-lanes` from two jobs: the
pull_request gate and the comment job that clears it when a verdict arrives. Both jobs check out the
BASE branch and run `tool/merge_gate.sh` from there, which is why the write itself lives in the
workflow: a checkout of the base cannot run a helper that only the head has, and a PR that cannot
write its own check can never merge. The cost of that choice is one copy per job, so this file makes
the copy safe rather than pretending it is not there:

  * the two copies must be byte-identical, or this fails. Drift between them is the failure mode.
  * each copy is executed against a stub API for the four outcomes that matter: a confirmed update,
    a refused update, a confirmed post, a refused post. A write that reports success without one is
    the defect this whole line of work is about, so it is the one thing tested here.

No token, no network: `curl` is a stub on PATH, and everything else in the block is real.
"""

import json
import os
import re
import subprocess
import sys
import tempfile

WORKFLOW = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                        '.github', 'workflows', 'merge-gate.yml')
BEGIN = '# BEGIN check write'
END = '# END check write'

STUB_CURL = r'''#!/usr/bin/env bash
# Stands in for curl: records the request, answers with the case's status and body.
printf '%s\n' "$*" >> "$CASE_DIR/requests.log"
out=""; fmt=""; method=GET; url=""; data=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out=$2; shift 2 ;;
    -w) fmt=$2; shift 2 ;;
    -X) method=$2; shift 2 ;;
    -d) data=$2; shift 2 ;;
    -H) shift 2 ;;
    http*) url=$1; shift ;;
    *) shift ;;
  esac
done
printf '%s %s\n' "$method" "$url" >> "$CASE_DIR/methods.log"
if [ -n "$data" ]; then cp "${data#@}" "$CASE_DIR/body.json"; fi
if [ -n "$out" ]; then
  printf '%s' "${CASE_BODY:-{\}}" > "$out"
  [ -n "$fmt" ] && printf '%s' "${CASE_CODE:-200}"
else
  printf '%s' "${CASE_BODY:-{\}}"
fi
'''

CASES = [
    # id,  code, expected exit, must contain, must not contain
    ('42', '200', 0, 'updated to success', 'NOT updated'),
    ('42', '500', 1, 'NOT updated', 'updated to success'),
    ('',   '201', 0, 'posted as success', 'NOT posted'),
    ('',   '422', 1, 'NOT posted', 'posted as success'),
]


def blocks(text):
    found = []
    for m in re.finditer(r'( *)' + re.escape(BEGIN) + r'.*?\n(.*?)\1' + re.escape(END) + r'\n',
                         text, re.S):
        found.append(m.group(2))
    return found


def run_case(block, run_id, code, tmp):
    stub_dir = os.path.join(tmp, 'bin')
    os.makedirs(stub_dir, exist_ok=True)
    curl = os.path.join(stub_dir, 'curl')
    with open(curl, 'w') as fh:
        fh.write(STUB_CURL)
    os.chmod(curl, 0o755)
    script = '\n'.join([
        'set -u',
        'api="https://api.github.com/repos/o/r"',
        'GITHUB_TOKEN="stub"',
        'head="' + 'a' * 40 + '"',
        'concl="success"',
        'summary="summary line"',
        'id="%s"' % run_id,
        block,
    ])
    path = os.path.join(tmp, 'case.sh')
    with open(path, 'w') as fh:
        fh.write(script)
    env = dict(os.environ)
    env['PATH'] = stub_dir + os.pathsep + env.get('PATH', '')
    env['CASE_DIR'] = tmp
    env['CASE_CODE'] = code
    env['CASE_BODY'] = '{"id":9}'
    proc = subprocess.run(['bash', path], capture_output=True, text=True, env=env)
    return proc.returncode, proc.stdout + proc.stderr


def main():
    text = open(WORKFLOW, encoding='utf-8').read()
    found = blocks(text)
    failures = 0
    if len(found) < 2:
        print('FAIL  expected the check write in both jobs, found %d marked block(s)' % len(found))
        return 1
    if len({b for b in found}) != 1:
        print('FAIL  the %d copies of the check write are not byte-identical; a fix to one is not a '
              'fix to the other' % len(found))
        return 1
    print('PASS  %d copies of the check write are byte-identical (%d bytes each)'
          % (len(found), len(found[0])))

    for index, block in enumerate(found):
        for run_id, code, want_rc, want, forbidden in CASES:
            tmp = tempfile.mkdtemp(prefix='gate-writer-')
            rc, out = run_case(block, run_id, code, tmp)
            label = 'copy %d, %s HTTP %s' % (index + 1, 'patch run %s' % run_id if run_id
                                             else 'post', code)
            if rc != want_rc:
                print('FAIL  %s: exit %d, wanted %d\n%s' % (label, rc, want_rc, out))
                failures += 1
                continue
            if want not in out or forbidden in out:
                print('FAIL  %s: output did not say "%s" or said "%s"\n%s'
                      % (label, want, forbidden, out))
                failures += 1
                continue
            body_path = os.path.join(tmp, 'body.json')
            body = open(body_path).read() if os.path.exists(body_path) else ''
            try:
                parsed = json.loads(body) if body else {}
            except ValueError:
                parsed = {}
            if parsed.get('status') != 'completed':
                print('FAIL  %s: the request body has no status: completed, so the API refuses the '
                      'conclusion: %s' % (label, body[:200]))
                failures += 1
                continue
            print('PASS  %s: exit %d, "%s", status: completed in the body' % (label, rc, want))

    print('check-writer test: %d failure(s)' % failures)
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
