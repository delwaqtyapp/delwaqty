#!/usr/bin/env python3
"""The production-invariants run must not report a pass when it asserted nothing.

Why this exists: on 2026-12-28 a manual dispatch of
`.github/workflows/production-invariants.yml` concluded success while asserting
zero invariants - its only declaration (1439) sat above production's registry
high-water (1434), so the job classified it as pending, ran nothing, and printed
"all 0 invariant assert(s) held on production". The workflow's own header says a
build that asserts nothing is not a build that passed; the empty-list case was
refused, and the zero-due case was not.

A pending installation is legitimate - between a merge and a deploy the tree is
ahead of production - so the run stays green. What it may not do is read as
coverage: the summary's first line has to say that nothing was asserted, and
every pending declaration has to be named in a warning.

What this proves: the shipped shell of the "Run every assert that is due" step,
taken out of the workflow file itself (not a copy), behaves correctly in the
shapes that matter - the list is refused, everything is pending, something is
due, and a due assert that raises. The last of those is not decoration: an
earlier cut of this fix printed "all 1 invariant assert(s) held on production"
before the failure exit, so a run where the assert raised ended with a sentence
claiming it held. A suite without that case would have shipped it.

The final case disables the zero-due branch and requires the all-pending case to
stop satisfying its expectations, so the fixture is shown to bite rather than
assumed to. It does not connect to a database: psql is replaced by a stub and
only its path is rewritten, never the logic around it.

Usage:
    python3 tool/test_production_invariants_workflow.py

Exit codes:
    0  every case behaved, and both guards went red under mutation
    1  a case did not behave, or the fixture failed to notice a removed guard
"""
import os
import shutil
import stat
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORKFLOW = os.path.join(ROOT, '.github', 'workflows', 'production-invariants.yml')
STEP = 'Run every assert that is due'
PSQL_LINE = 'PSQL=/usr/lib/postgresql/17/bin/psql'
GUARD = 'if [ "$ran" -eq 0 ]; then'
SUCCESS_GUARD = 'if [ "$ran" -gt 0 ]; then'


def extract_step(path, step):
    """Return the dedented `run:` shell of one step, read from the workflow."""
    with open(path, encoding='utf-8') as fh:
        lines = fh.read().split('\n')
    starts = [n for n, l in enumerate(lines) if l.strip() == '- name: ' + step]
    if len(starts) != 1:
        raise SystemExit('expected exactly one step named %r in %s, found %d'
                         % (step, path, len(starts)))
    run_at = None
    for n in range(starts[0] + 1, len(lines)):
        if lines[n].strip() == 'run: |':
            run_at = n
            break
    if run_at is None:
        raise SystemExit('step %r has no `run: |` block' % step)
    indent = len(lines[run_at]) - len(lines[run_at].lstrip()) + 2
    out = []
    for line in lines[run_at + 1:]:
        if line.strip() == '':
            out.append('')
            continue
        if len(line) - len(line.lstrip()) < indent:
            break
        out.append(line[indent:])
    return '\n'.join(out)


PSQL_STUB = '''#!/bin/sh
sql=""
prev=""
for a in "$@"; do
  if [ "$prev" = "-c" ]; then sql="$a"; fi
  prev="$a"
done
case "$sql" in
  *"regexp_match(version"*) echo "${FIXTURE_HW:-0}"; exit 0 ;;
esac
case "$sql" in
  *"SELECT "*"();"*)
    if [ "${FIXTURE_ASSERT_RC:-0}" != "0" ]; then
      echo "${FIXTURE_ASSERT_MSG:-the assert raised}"
      exit "${FIXTURE_ASSERT_RC}"
    fi
    exit 0 ;;
esac
exit 0
'''

PY_STUB = '''#!/bin/sh
case "$*" in
  *--print-invariants*)
    if [ "${FIXTURE_ENTRIES_RC:-0}" != "0" ]; then
      echo "${FIXTURE_ENTRIES_MSG:-the list was not read}"
      exit "${FIXTURE_ENTRIES_RC}"
    fi
    printf '%s\\n' "${FIXTURE_ENTRIES:-}"
    exit 0 ;;
esac
exit 0
'''


def write_exec(path, text):
    with open(path, 'w', encoding='utf-8') as fh:
        fh.write(text)
    os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)


def run_case(script_text, workdir, entries='', entries_rc='0', entries_msg='',
             hw='0', assert_rc='0', assert_msg=''):
    stubs = os.path.join(workdir, 'bin')
    os.makedirs(stubs, exist_ok=True)
    psql = os.path.join(stubs, 'psql')
    write_exec(psql, PSQL_STUB)
    write_exec(os.path.join(stubs, 'python3'), PY_STUB)

    if PSQL_LINE not in script_text:
        raise SystemExit('the step no longer sets %r, so this test cannot stub it'
                         % PSQL_LINE)
    body = script_text.replace(PSQL_LINE, 'PSQL=' + psql)
    script = os.path.join(workdir, 'assert-step.sh')
    with open(script, 'w', encoding='utf-8') as fh:
        fh.write(body)

    summary = os.path.join(workdir, 'summary.md')
    open(summary, 'w').close()
    env = dict(os.environ)
    env.update({
        'PATH': stubs + os.pathsep + env.get('PATH', ''),
        'GITHUB_STEP_SUMMARY': summary,
        'FIXTURE_ENTRIES': entries,
        'FIXTURE_ENTRIES_RC': entries_rc,
        'FIXTURE_ENTRIES_MSG': entries_msg,
        'FIXTURE_HW': hw,
        'FIXTURE_ASSERT_RC': assert_rc,
        'FIXTURE_ASSERT_MSG': assert_msg,
    })
    proc = subprocess.run(['bash', '-e', script], cwd=workdir, env=env,
                          capture_output=True, text=True)
    with open(summary, encoding='utf-8') as fh:
        summary_text = fh.read()
    return proc, summary_text


def first_summary_line(summary_text):
    for line in summary_text.split('\n'):
        if line.strip():
            return line.strip()
    return ''


def case_empty_list(script, workdir):
    proc, summary = run_case(script, workdir, entries_rc='1',
                             entries_msg='refusing an empty list: it is a lost list')
    problems = []
    if proc.returncode == 0:
        problems.append('an unreadable/empty list concluded success; it must refuse')
    if '::error file=' not in (proc.stdout + proc.stderr):
        problems.append('the refusal did not carry a ::error file= annotation')
    if 'asserted' in summary:
        problems.append('a refused list still wrote a summary that reads like a run')
    return problems


def case_all_pending(script, workdir):
    proc, summary = run_case(script, workdir,
                             entries='1439 public._1439_acl_residue_invariant',
                             hw='1434')
    line = first_summary_line(summary)
    problems = []
    if proc.returncode != 0:
        problems.append('a pending installation must not fail the run (exit %d)'
                        % proc.returncode)
    if 'PROVED NOTHING' not in line:
        problems.append('the summary first line does not say the run proved nothing: %r'
                        % line)
    if '::warning file=' not in proc.stdout:
        problems.append('no ::warning:: naming what is pending')
    if 'public._1439_acl_residue_invariant' not in proc.stdout:
        problems.append('the warning does not name the pending declaration')
    if ',title=1439 pending installation::' not in proc.stdout:
        problems.append('the warning does not carry the declaration number as its title')
    if 'asserting ' in proc.stdout:
        problems.append('a pending declaration was asserted anyway')
    # AND THE SENTENCE THE ROW EXISTS TO REMOVE. "all N invariant assert(s) held" is a claim about
    # coverage; with nothing due it is the exact lie this step was fixed to stop telling, and it was
    # reachable by a mutation nothing here could see: with the guard around it removed, the step exits
    # 0 having written "THIS RUN PROVED NOTHING - 0 asserts were due" to the summary and "all 0
    # invariant assert(s) held on production" to stdout, and this case passed. A summary line and a
    # log line that disagree are worse than either alone, because the reader who trusts one is told
    # the opposite of the other.
    if 'invariant assert(s) held' in proc.stdout:
        problems.append('the run says the asserts held when none were due: %r'
                        % [l for l in proc.stdout.splitlines()
                           if 'invariant assert(s) held' in l][:1])
    return problems


def case_something_due(script, workdir):
    proc, summary = run_case(script, workdir, entries='1434 public._1434_something',
                             hw='1434')
    line = first_summary_line(summary)
    problems = []
    if proc.returncode != 0:
        problems.append('a passing assert exited %d' % proc.returncode)
    if 'asserting public._1434_something' not in proc.stdout:
        problems.append('the due declaration was not asserted')
    if '1 asserted, 0 failed, 0 pending installation' not in line:
        problems.append('the summary first line does not report the count: %r' % line)
    if 'PROVED NOTHING' in line:
        problems.append('a run that asserted something claims it proved nothing')
    return problems


def case_assert_that_fails(script, workdir):
    """A raising assert must exit non-zero and must never say it held."""
    proc, summary = run_case(script, workdir, entries='1434 public._1434_something',
                             hw='1434', assert_rc='1',
                             assert_msg='1434: the invariant was violated')
    line = first_summary_line(summary)
    problems = []
    if proc.returncode == 0:
        problems.append('an assert that raised concluded success')
    if '::error file=' not in proc.stdout:
        problems.append('the failure did not carry a ::error file= annotation')
    if '1434: the invariant was violated' not in proc.stdout:
        problems.append("the assert's own message was not printed")
    if 'invariant assert(s) held' in proc.stdout:
        problems.append('a run with a failed assert still said an assert held: %r'
                        % proc.stdout.strip().split('\n')[-1])
    if '1 asserted, 1 failed' not in line:
        problems.append('the summary first line does not report the failure: %r' % line)
    return problems


def case_list_prints_nothing(script, workdir):
    """A parser that succeeds and prints nothing must be refused, not skipped."""
    proc, summary = run_case(script, workdir, entries='', entries_rc='0')
    problems = []
    if proc.returncode == 0:
        problems.append('a list that printed nothing concluded success')
    if '::error file=' not in (proc.stdout + proc.stderr):
        problems.append('the refusal did not carry a ::error file= annotation')
    if 'asserted' in summary:
        problems.append('a refused list still wrote a summary that reads like a run')
    return problems


def case_zero_due_watched_red(script, workdir):
    """Remove the zero-due branch; the all-pending case must stop passing."""
    if GUARD not in script:
        raise SystemExit('the zero-due guard %r is not in the step any more, so this '
                         'test cannot prove it is load-bearing' % GUARD)
    mutated = script.replace(GUARD, 'if false; then')
    problems = case_all_pending(mutated, workdir)
    if not problems:
        return ['with the zero-due branch disabled the all-pending case still passed: '
                'the fixture does not bite']
    return []


def case_success_sentence_watched_red(script, workdir):
    """Remove the guard around the success sentence; the all-pending case must stop passing."""
    if SUCCESS_GUARD not in script:
        raise SystemExit('the success-sentence guard %r is not in the step any more, so this test '
                         'cannot prove it is load-bearing' % SUCCESS_GUARD)
    mutated = script.replace(SUCCESS_GUARD, 'if true; then')
    problems = case_all_pending(mutated, workdir)
    if not problems:
        return ['with the guard around the success sentence removed the all-pending case still '
                'passed: the fixture does not bite on that half']
    return []


def main():
    script = extract_step(WORKFLOW, STEP)
    if not script.strip():
        raise SystemExit('the step %r is empty' % STEP)
    cases = [
        ('an empty or unreadable list is refused', case_empty_list),
        ('everything pending is not a pass', case_all_pending),
        ('a due assert runs and is counted', case_something_due),
        ('an assert that raises fails the run and is never said to have held',
         case_assert_that_fails),
        ('a list that prints nothing is refused', case_list_prints_nothing),
        ('the zero-due case goes red when its branch is removed',
         case_zero_due_watched_red),
        ('the all-pending case goes red when the success sentence is unguarded',
         case_success_sentence_watched_red),
    ]
    failures = 0
    for name, fn in cases:
        workdir = tempfile.mkdtemp(prefix='piw-')
        try:
            problems = fn(script, workdir)
        finally:
            shutil.rmtree(workdir, ignore_errors=True)
        if problems:
            failures += 1
            print('FAIL %s' % name)
            for p in problems:
                print('     %s' % p)
        else:
            print('ok   %s' % name)
    if failures:
        print('\n%d of %d cases failed' % (failures, len(cases)))
        return 1
    print('\nall %d cases behaved, and both guards were watched red under mutation'
          % len(cases))
    return 0


if __name__ == '__main__':
    sys.exit(main())
