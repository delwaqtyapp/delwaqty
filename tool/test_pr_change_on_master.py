import unittest
from unittest import mock

import pr_change_on_master as pcm


PATCH = """diff --git a/pos/Foo.cs b/pos/Foo.cs
--- a/pos/Foo.cs
+++ b/pos/Foo.cs
@@ -1,3 +1,5 @@
+        public sealed class PullFigureUnreadable : Exception
+            throw new PullFigureUnreadable(who, name, text);
 context
diff --git a/supabase/migrations/943_audit.sql b/supabase/migrations/943_audit.sql
new file mode 100644
--- /dev/null
+++ b/supabase/migrations/943_audit.sql
+create trigger trg_audit_delete after delete on public.orders
+create or replace function audit_read_service() returns void as $$ $$ language sql;
"""


class FakeGit:
    """Answers the handful of git calls verdict() makes, from a script."""

    def __init__(self, ancestor=False, cherry='+ abc\n', diff=PATCH, master_lines=None,
                 found_symbols=(), ref_ok=True):
        self.ancestor = ancestor
        self.cherry = cherry
        self.diff = diff
        self.master_lines = master_lines or {}
        self.found_symbols = set(found_symbols)
        self.ref_ok = ref_ok
        self.calls = []

    def __call__(self, *args, repo='.', check=False):
        self.calls.append(args)

        class Result:
            def __init__(self, stdout='', returncode=0):
                self.stdout = stdout
                self.returncode = returncode

        if args[0] == 'fetch':
            return Result('', 0 if self.ref_ok else 128)
        if args[0] == 'rev-parse':
            return Result('deadbeef\n', 0 if self.ref_ok else 1)
        if args[0] == 'merge-base' and '--is-ancestor' in args:
            return Result('', 0 if self.ancestor else 1)
        if args[0] == 'merge-base':
            return Result('base123\n')
        if args[0] == 'cherry':
            return Result(self.cherry)
        if args[0] == 'diff':
            return Result(self.diff)
        if args[0] == 'log':
            if '--no-merges' in args:
                return Result('a subject about the change\n')
            if '--name-only' in args:
                return Result('\x00abc123\tan unrelated subject\ndocs/x.md\n')
            return Result('head subject\n')
        if args[0] == 'show':
            path = args[1].split(':', 1)[1] if ':' in args[1] else ''
            if path in self.master_lines:
                return Result('\n'.join(self.master_lines[path]) + '\n')
            return Result('', 1)
        if args[0] == 'grep':
            patterns = [args[i + 1] for i, a in enumerate(args) if a == '-e']
            hits = [p for p in patterns if p in self.found_symbols]
            return Result('\n'.join(hits) + ('\n' if hits else ''), 0 if hits else 1)
        return Result('')


class PatchTest(unittest.TestCase):
    def test_parse_patch_splits_added_and_removed_per_file(self):
        files = pcm.parse_patch(PATCH)
        self.assertEqual(set(files), {'pos/Foo.cs', 'supabase/migrations/943_audit.sql'})
        self.assertEqual(len(files['pos/Foo.cs']['added']), 2)

    def test_declared_symbols_finds_csharp_sql_and_trigger_names(self):
        symbols = pcm.declared_symbols(pcm.parse_patch(PATCH))
        self.assertIn('PullFigureUnreadable', symbols)
        self.assertIn('audit_read_service', symbols)
        self.assertIn('trg_audit_delete', symbols)

    def test_added_lines_ignores_blank_lines(self):
        files = {'a': {'added': ['x', '  ', '', 'y'], 'removed': []}}
        self.assertEqual(pcm.added_lines(files), ['x', 'y'])


class VerdictTest(unittest.TestCase):
    def run_with(self, fake, **kwargs):
        with mock.patch.object(pcm, 'git', fake):
            return pcm.verdict('.', 1, **kwargs)

    def test_ancestor_is_present(self):
        result = self.run_with(FakeGit(ancestor=True))
        self.assertEqual(result['verdict'], 'PRESENT')
        self.assertEqual(result['reason'], 'ancestor')

    def test_every_commit_upstream_is_present_by_rebase(self):
        result = self.run_with(FakeGit(cherry='- abc\n- def\n'))
        self.assertEqual(result['verdict'], 'PRESENT')
        self.assertEqual(result['reason'], 'rebased')

    def test_one_commit_not_upstream_is_not_rebased(self):
        result = self.run_with(FakeGit(cherry='+ abc\n- def\n'))
        self.assertEqual(result['verdict'], 'ABSENT')

    def test_rewritten_present_needs_a_symbol_and_most_lines(self):
        fake = FakeGit(found_symbols={'PullFigureUnreadable', 'audit_read_service',
                                      'trg_audit_delete'},
                       master_lines={'pos/Foo.cs': [
                           '        public sealed class PullFigureUnreadable : Exception',
                           '            throw new PullFigureUnreadable(who, name, text);'],
                           'supabase/migrations/943_audit.sql': [
                           'create trigger trg_audit_delete after delete on public.orders',
                           'create or replace function audit_read_service() returns void as $$ $$ language sql;']})
        result = self.run_with(fake)
        self.assertEqual(result['verdict'], 'PRESENT')
        self.assertEqual(result['reason'], 'rewritten')

    def test_lines_alone_decide_when_the_pr_declares_nothing(self):
        # Docs and CI declare no symbols, so the line measure is all there is. #1616
        # measured 5/3677 and stays a refusal; a fully present docs edit does not.
        fake = FakeGit(diff='diff --git a/docs/x.md b/docs/x.md\n--- a/docs/x.md\n'
                            '+++ b/docs/x.md\n@@ -1 +1 @@\n+one line\n',
                       master_lines={'docs/x.md': ['one line']})
        result = self.run_with(fake)
        self.assertEqual(result['verdict'], 'PRESENT')  # 1/1 lines, no symbols declared

    def test_similar_commit_is_a_hint_and_never_a_verdict(self):
        fake = FakeGit(diff='diff --git a/docs/x.md b/docs/x.md\n--- a/docs/x.md\n'
                            '+++ b/docs/x.md\n@@ -1 +1 @@\n+gone\n',
                       master_lines={'docs/x.md': ['other']})
        result = self.run_with(fake)
        self.assertEqual(result['verdict'], 'ABSENT')
        self.assertNotIn('similar_commit', result['evidence'])

    def test_missing_ref_is_unverifiable(self):
        result = self.run_with(FakeGit(ref_ok=False))
        self.assertEqual(result['verdict'], 'UNVERIFIABLE')

    def test_superseded_by_off_master_refuses(self):
        fake = FakeGit(master_lines={'pos/Foo.cs': ['nothing']})
        result = self.run_with(fake, superseded_by='deadbeef')
        self.assertEqual(result['verdict'], 'ABSENT')
        self.assertIn('not on', result['reason'])

    def test_exit_codes_refuse(self):
        results = [{'pr': 1, 'verdict': 'PRESENT'}, {'pr': 2, 'verdict': 'ABSENT'}]
        with mock.patch.object(pcm, 'verdict', side_effect=results), \
             mock.patch.object(pcm, 'git', FakeGit()):
            self.assertEqual(pcm.main(['--pr', '1', '--pr', '2']), 1)


if __name__ == '__main__':
    unittest.main()
