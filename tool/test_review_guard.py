#!/usr/bin/env python3
"""Tests for tool/review_guard.py, run against a scratch git repository.

Each test copies the guard into a fresh repository with its own .review/state.json
and REVIEW_LOG.md and runs it as a subprocess, so the real review memory is never
touched. No network, no database.

Three defects this keeps fixed (CodeRabbit findings on #1926):

  1. Lost update. Two `mark` runs that both loaded state.json before either saved
     it kept only the second one's records, and both reported success. `mark` now
     holds an exclusive lock from the load until state.json and REVIEW_LOG.md are
     both written. Proved two ways: a `mark` started while the lock is held does not
     write anything until it is released, and many concurrent `mark` runs keep every
     record and every journal entry.
  2. A file flagged assume-unchanged (or skip-worktree) that was edited does not
     appear in `git diff`, so the guard read its index blob and called the changed
     content `done`. The guard now hashes the working-tree file itself.
  3. `show ./x` and `show /abs/x` looked up the literal argument and said "never
     reviewed" for a file `mark` had stored as `x`. Both commands now normalise the
     same way, from the current directory, and refuse a path outside the repo.

Usage:
    python3 tool/test_review_guard.py
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
GUARD = os.path.join(HERE, 'review_guard.py')


def sh(cwd, *args, check=True):
    return subprocess.run(list(args), cwd=cwd, check=check, capture_output=True, text=True)


class Repo:
    def __init__(self):
        self.root = os.path.realpath(tempfile.mkdtemp(prefix='review_guard_test_'))
        os.makedirs(os.path.join(self.root, 'tool'))
        os.makedirs(os.path.join(self.root, '.review'))
        os.makedirs(os.path.join(self.root, 'sub'))
        shutil.copy(GUARD, os.path.join(self.root, 'tool', 'review_guard.py'))
        with open(os.path.join(self.root, '.review', 'state.json'), 'w', encoding='utf-8') as f:
            json.dump({'schema': 1, 'purpose': 'test', 'files': {}}, f)
        with open(os.path.join(self.root, 'REVIEW_LOG.md'), 'w', encoding='utf-8') as f:
            f.write('# Review log\n')
        for name in ('a.txt', 'b.txt', 'sub/c.txt'):
            self.write(name, name + '\n')
        for i in range(12):
            self.write(f'many/f{i}.txt', f'{i}\n')
        sh(self.root, 'git', 'init', '-q')
        sh(self.root, 'git', 'add', '-A')
        sh(self.root, 'git', '-c', 'user.email=t@example.invalid', '-c', 'user.name=t',
           'commit', '-qm', 'fixture')

    def write(self, name, text):
        path = os.path.join(self.root, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, 'w', encoding='utf-8') as f:
            f.write(text)

    def guard(self, *args, cwd=None):
        return subprocess.run(
            [sys.executable, os.path.join(self.root, 'tool', 'review_guard.py'), *args],
            cwd=cwd or self.root, capture_output=True, text=True)

    def state(self):
        with open(os.path.join(self.root, '.review', 'state.json'), encoding='utf-8') as f:
            return json.load(f)

    def log(self):
        with open(os.path.join(self.root, 'REVIEW_LOG.md'), encoding='utf-8') as f:
            return f.read()

    def close(self):
        shutil.rmtree(self.root, ignore_errors=True)


class ReviewGuardTest(unittest.TestCase):
    def setUp(self):
        self.repo = Repo()

    def tearDown(self):
        self.repo.close()

    def mark_ok(self, *paths, cwd=None):
        r = self.repo.guard('mark', 'ok', *paths, '--batch', 'test', cwd=cwd)
        self.assertEqual(r.returncode, 0, r.stderr)
        return r

    # --- the record format is unchanged ---------------------------------------
    def test_record_keeps_its_format_and_the_blob_is_the_git_blob(self):
        self.mark_ok('a.txt')
        rec = self.repo.state()['files']['a.txt']
        self.assertEqual(set(rec), {'blob', 'status', 'at', 'head'})
        self.assertEqual(rec['status'], 'ok')
        self.assertEqual(rec['blob'], sh(self.repo.root, 'git', 'rev-parse', 'HEAD:a.txt').stdout.strip())
        self.assertIn('### ', self.repo.log())
        self.assertIn('- `a.txt` — **ok**', self.repo.log())

    # --- 3. path normalisation ---------------------------------------------------
    def test_show_and_mark_normalise_the_same_way(self):
        self.mark_ok('./a.txt')
        self.assertEqual(list(self.repo.state()['files']), ['a.txt'])
        for arg in ('a.txt', './a.txt', os.path.join(self.repo.root, 'a.txt'), 'sub/../a.txt'):
            r = self.repo.guard('show', arg)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertTrue(r.stdout.startswith('a.txt: done;'), (arg, r.stdout))
        r = self.repo.guard('show', '../a.txt', cwd=os.path.join(self.repo.root, 'sub'))
        self.assertTrue(r.stdout.startswith('a.txt: done;'), r.stdout)

    def test_dotdot_through_a_symlinked_directory_follows_the_link(self):
        os.makedirs(os.path.join(self.repo.root, 'sub', 'deep'))
        self.repo.write('sub/a.txt', 'sub a\n')
        os.symlink(os.path.join('sub', 'deep'), os.path.join(self.repo.root, 'link'))
        sh(self.repo.root, 'git', 'add', 'sub/a.txt')
        self.mark_ok('a.txt')
        r = self.repo.guard('show', 'link/../a.txt')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(r.stdout.startswith('sub/a.txt: never reviewed'), r.stdout)

    def test_a_name_starting_with_a_quote_hashes_its_own_content(self):
        self.repo.write('"a.txt"', 'quoted\n')
        sh(self.repo.root, 'git', 'add', '--', '"a.txt"')
        self.mark_ok('"a.txt"')
        own = sh(self.repo.root, 'git', 'hash-object', '--', '"a.txt"').stdout.strip()
        self.assertEqual(self.repo.state()['files']['"a.txt"']['blob'], own)
        self.repo.write('"a.txt"', 'quoted, edited\n')
        r = self.repo.guard('show', '"a.txt"')
        self.assertIn('stale', r.stdout)

    def test_a_name_ending_in_a_carriage_return_hashes_its_own_content(self):
        name = 'a.txt\r'
        self.repo.write(name, 'with cr\n')
        sh(self.repo.root, 'git', 'add', '--', name)
        self.mark_ok(name)
        own = sh(self.repo.root, 'git', 'hash-object', '--', name).stdout.strip()
        self.assertEqual(self.repo.state()['files'][name]['blob'], own)

    def test_a_path_from_a_subdirectory_is_stored_repo_relative(self):
        self.mark_ok('c.txt', cwd=os.path.join(self.repo.root, 'sub'))
        self.assertIn('sub/c.txt', self.repo.state()['files'])
        r = self.repo.guard('show', 'sub/c.txt')
        self.assertTrue(r.stdout.startswith('sub/c.txt: done;'), r.stdout)

    def test_a_path_outside_the_repository_is_refused(self):
        outside = tempfile.mkdtemp(prefix='review_guard_outside_')
        try:
            target = os.path.join(outside, 'x.txt')
            with open(target, 'w', encoding='utf-8') as f:
                f.write('x\n')
            for cmd in ('mark', 'show'):
                args = ('mark', 'ok', target) if cmd == 'mark' else ('show', target)
                r = self.repo.guard(*args)
                self.assertEqual(r.returncode, 1, (cmd, r.stdout))
                self.assertIn('outside the repository', r.stderr)
            r = self.repo.guard('mark', 'ok', '../outside.txt')
            self.assertEqual(r.returncode, 1)
            self.assertIn('outside the repository', r.stderr)
            self.assertEqual(self.repo.state()['files'], {})
        finally:
            shutil.rmtree(outside, ignore_errors=True)

    # --- 2. content identity, whatever git's hints say -------------------------
    def assert_stale_everywhere(self, path):
        r = self.repo.guard('show', path)
        self.assertTrue(r.stdout.startswith(f'{path}: stale;'), r.stdout)
        r = self.repo.guard('stale')
        self.assertIn(f'stale  {path}', r.stdout)
        r = self.repo.guard('next', '-n', '100')
        self.assertIn(f'STALE  {path}', r.stdout)
        r = self.repo.guard('status')
        self.assertIn('stale    1', r.stdout)

    def test_assume_unchanged_edit_is_stale(self):
        self.mark_ok('a.txt')
        sh(self.repo.root, 'git', 'update-index', '--assume-unchanged', 'a.txt')
        self.repo.write('a.txt', 'changed after review\n')
        self.assertEqual(sh(self.repo.root, 'git', 'diff', '--name-only', '--', 'a.txt').stdout, '',
                         'fixture: git must hide the edit, or this test proves nothing')
        self.assert_stale_everywhere('a.txt')

    def test_skip_worktree_edit_is_stale(self):
        self.mark_ok('b.txt')
        sh(self.repo.root, 'git', 'update-index', '--skip-worktree', 'b.txt')
        self.repo.write('b.txt', 'changed after review\n')
        self.assertEqual(sh(self.repo.root, 'git', 'diff', '--name-only', '--', 'b.txt').stdout, '')
        self.assert_stale_everywhere('b.txt')

    def test_skip_worktree_file_absent_from_a_sparse_checkout_keeps_its_index_blob(self):
        self.mark_ok('b.txt')
        sh(self.repo.root, 'git', 'update-index', '--skip-worktree', 'b.txt')
        os.remove(os.path.join(self.repo.root, 'b.txt'))
        r = self.repo.guard('show', 'b.txt')
        self.assertTrue(r.stdout.startswith('b.txt: done;'), r.stdout)
        self.assertIn('no reviewed file has changed', self.repo.guard('stale').stdout)

    def test_unchanged_and_changed_files(self):
        self.mark_ok('a.txt', 'b.txt')
        r = self.repo.guard('status')
        self.assertIn('done     2', r.stdout)
        self.repo.write('a.txt', 'edited\n')
        self.assert_stale_everywhere('a.txt')
        os.remove(os.path.join(self.repo.root, 'b.txt'))
        self.assertIn('b.txt: gone;', self.repo.guard('show', 'b.txt').stdout)

    # --- 1. the lock covers the whole read-modify-write ------------------------
    def lock_path(self):
        p = sh(self.repo.root, 'git', 'rev-parse', '--git-path', 'review_guard.lock').stdout.strip()
        return p if os.path.isabs(p) else os.path.join(self.repo.root, p)

    @unittest.skipUnless(os.name == 'posix', 'flock is the POSIX lock the guard takes')
    def test_mark_waits_for_the_lock_before_it_reads_state(self):
        import fcntl
        with open(self.lock_path(), 'a+b') as fh:
            fcntl.flock(fh.fileno(), fcntl.LOCK_EX)
            proc = subprocess.Popen(
                [sys.executable, os.path.join(self.repo.root, 'tool', 'review_guard.py'),
                 'mark', 'ok', 'a.txt'], cwd=self.repo.root,
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
            time.sleep(1.0)
            self.assertIsNone(proc.poll(), 'mark finished while another process held the lock')
            # A writer that runs while mark is blocked must not be overwritten by it.
            with open(os.path.join(self.repo.root, '.review', 'state.json'), encoding='utf-8') as f:
                data = json.load(f)
            data['files']['b.txt'] = {'blob': 'x', 'status': 'ok', 'at': '2000-01-01', 'head': 'x'}
            with open(os.path.join(self.repo.root, '.review', 'state.json'), 'w', encoding='utf-8') as f:
                json.dump(data, f)
            fcntl.flock(fh.fileno(), fcntl.LOCK_UN)
        out, err = proc.communicate(timeout=60)
        self.assertEqual(proc.returncode, 0, err)
        self.assertEqual(set(self.repo.state()['files']), {'a.txt', 'b.txt'})

    def test_concurrent_marks_keep_every_record_and_every_entry(self):
        procs = [subprocess.Popen(
            [sys.executable, os.path.join(self.repo.root, 'tool', 'review_guard.py'),
             'mark', 'ok', f'many/f{i}.txt', '--batch', f'batch {i}'], cwd=self.repo.root,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) for i in range(12)]
        for p in procs:
            _, err = p.communicate(timeout=120)
            self.assertEqual(p.returncode, 0, err)
        self.assertEqual(set(self.repo.state()['files']), {f'many/f{i}.txt' for i in range(12)})
        log = self.repo.log()
        for i in range(12):
            self.assertIn(f'— batch {i}\n', log)


if __name__ == '__main__':
    unittest.main(verbosity=2)
