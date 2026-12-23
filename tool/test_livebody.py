#!/usr/bin/env python3
"""Fixtures for tool/livebody.py and for sqlbody's E'' decoding.

The expected values are not this module's output. Each is a value the chain itself states or a
digest the tree already pins, and each names where it is written down:

  335f49307ece79802f17deb689ba9bff / 278   _insurance_enabled as 1353 installs it, 1353:57
  4408d944013c2f8f023cbee9d30ceb74 / 167   _merchant_insurance_enabled as 1353 installs it, 1353:68
  6cce525b351e3293d9bee2b1bc455cdb / 4605  _wallet_credit as 1166 installs it, 1166:118 - NOT its live body

_wallet_credit is the case that made the module worth writing: 1166's body is the one the tree has
been citing since #1677, and 1320:84 rewrites it out of pg_get_functiondef output afterwards, so the
live body is 1320's patch and no file contains it. A resolver that returned 1166's digest here would
be making exactly the mistake it exists to prevent, so the fixture asserts the REFUSAL.
"""

import os
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import livebody  # noqa: E402
import sqlbody  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MIGRATIONS = os.path.join(ROOT, 'supabase', 'migrations')


class ChainOrder(unittest.TestCase):
    """The chain is ordered by number, not by text. sorted() puts 1166 before 410."""

    def test_numeric_prefix_beats_text(self):
        paths = ['1166_b.sql', '410_a.sql', '000_baseline.sql', '424b_c.sql', '424a_d.sql']
        ordered = sorted(paths, key=livebody.chain_order)
        self.assertEqual(ordered, ['000_baseline.sql', '410_a.sql', '424a_d.sql', '424b_c.sql',
                                   '1166_b.sql'])

    def test_an_unnumbered_file_sorts_last(self):
        ordered = sorted(['999_z.sql', 'notes.sql'], key=livebody.chain_order)
        self.assertEqual(ordered[-1], 'notes.sql')


class DecodeEscapes(unittest.TestCase):
    """E'' decodes its backslashes and a plain '...' does not. The chain writes multi-line anchors
    as E'...\\n...', so a reader that keeps the backslash looks for a string no database had."""

    def test_newline_and_tab(self):
        self.assertEqual(sqlbody.decode_escapes('a\\nb\\tc'), 'a\nb\tc')

    def test_backslash_and_quote(self):
        self.assertEqual(sqlbody.decode_escapes("a\\\\b\\'c"), "a\\b'c")

    def test_hex_and_octal(self):
        self.assertEqual(sqlbody.decode_escapes('\\x41\\101'), 'AA')

    def test_a_plain_literal_keeps_its_backslash(self):
        # unquote_string is what a plain '...' goes through; decode_escapes is never applied to it.
        self.assertEqual(sqlbody.unquote_string("'a\\nb'"), 'a\\nb')

    def test_the_prefix_decides(self):
        # E'...' is decoded by the tokenizer when the prefix is folded; '...' is not.
        e_tokens = [t for t in sqlbody.tokens("E'a\\nb'") if t.kind == sqlbody.STRING_TOKEN]
        plain_tokens = [t for t in sqlbody.tokens("'a\\nb'") if t.kind == sqlbody.STRING_TOKEN]
        self.assertEqual(e_tokens[0].value, 'a\nb')
        self.assertEqual(plain_tokens[0].value, 'a\\nb')


class Resolves(unittest.TestCase):
    """Two functions whose last touch is a literal CREATE: the body, its digest and its provenance."""

    def test_insurance_enabled(self):
        r = livebody.resolve('_insurance_enabled', directory=MIGRATIONS)
        self.assertTrue(r.resolved, r.refusals)
        self.assertEqual(r.md5, '335f49307ece79802f17deb689ba9bff')
        self.assertEqual(r.length, 278)
        self.assertEqual(r.definitions, 2)
        self.assertEqual(os.path.basename(r.provenance.file),
                         '1353_insurance_fail_closed_and_owner_only_grants.sql')
        self.assertEqual(r.provenance.line, 57)

    def test_merchant_insurance_enabled(self):
        r = livebody.resolve('_merchant_insurance_enabled', directory=MIGRATIONS)
        self.assertTrue(r.resolved, r.refusals)
        self.assertEqual(r.md5, '4408d944013c2f8f023cbee9d30ceb74')
        self.assertEqual(r.length, 167)
        self.assertEqual(r.provenance.line, 68)


class Refuses(unittest.TestCase):
    """A refusal is the right answer where no file text is the body, and it must name the site."""

    def test_wallet_credit_is_refused_at_the_surgery(self):
        r = livebody.resolve('_wallet_credit', directory=MIGRATIONS)
        self.assertFalse(r.resolved)
        self.assertIsNone(r.body)
        joined = ' '.join(r.refusals)
        self.assertIn('1320_money_funnels_reject_nan.sql:84', joined)
        self.assertIn('pg_get_functiondef', joined)
        # The count is printed even on a refusal, so a cut-short list cannot look complete.
        self.assertEqual(r.definitions, 5)

    def test_wallet_credit_does_not_resolve_to_1166(self):
        # The mistake this module exists to prevent, asserted directly.
        r = livebody.resolve('_wallet_credit', directory=MIGRATIONS)
        self.assertNotEqual(r.md5, '6cce525b351e3293d9bee2b1bc455cdb')

    def test_create_order_is_refused_and_names_its_sites(self):
        r = livebody.resolve('create_order', directory=MIGRATIONS)
        self.assertFalse(r.resolved)
        joined = ' '.join(r.refusals)
        self.assertIn('pg_get_functiondef', joined)
        # It names the sites at or before the point the walk breaks, which is where the body it
        # carried stopped being the body the file was written against.
        self.assertIn('566_create_order_key_required.sql:16', joined)

    def test_a_name_nobody_installs_is_refused(self):
        r = livebody.resolve('_no_such_function_anywhere', directory=MIGRATIONS)
        self.assertFalse(r.resolved)
        self.assertTrue(any('no file in the chain installs' in x for x in r.refusals), r.refusals)


class ResolverSeesTheUnnamedSurgery(unittest.TestCase):
    """The reviewer's two real-tree counterexamples.

    Both bodies are installed by a DO block that reads pg_get_functiondef into a variable and
    EXECUTEs a replacement. The detector only read a to_regprocedure() argument, so it could not
    name the function in that shape, reported the last literal body, and exited 0 - the failure
    the tool exists to prevent, committed by the tool. Each case asserts the refusal AND that the
    superseded body is not reported.
    """

    def test_pos_stock_apply_internal_is_refused_at_1248(self):
        r = livebody.resolve('_pos_stock_apply_internal', directory=MIGRATIONS)
        self.assertFalse(r.resolved)
        # 1243's body, which does not pass p_batch_id. 1248:172 patches it afterwards.
        self.assertNotEqual(r.md5, '6f41830ee64316d9d751c5700ca16003')
        self.assertIn('1248_pos_stock_consume_named_batch.sql:172', ' '.join(r.refusals))

    def test_merchant_cancel_order_after_arrival_is_refused_at_1384(self):
        r = livebody.resolve('merchant_cancel_order_after_arrival', directory=MIGRATIONS)
        self.assertFalse(r.resolved)
        # 1338's body, which has no ack deadline. 1384:904 adds it afterwards.
        self.assertNotEqual(r.md5, 'a72cc2408a3fd935178da5b59ca82aa7')
        self.assertIn('1384_merchant_penalty_ack_timeout_escalation.sql:904',
                      ' '.join(r.refusals))


class SyntheticTrees(unittest.TestCase):
    """The same shapes, small enough that a pass cannot hide behind the size of the real tree."""

    def tree(self, files):
        directory = tempfile.mkdtemp()
        for name, text in files.items():
            with open(os.path.join(directory, name), 'w') as handle:
                handle.write(text)
        self.addCleanup(shutil.rmtree, directory)
        return directory

    LITERAL = ('CREATE OR REPLACE FUNCTION public.f()\n RETURNS integer\n LANGUAGE sql\n'
               'AS $fn$\n SELECT 1\n$fn$;\n')

    def test_a_surgery_block_that_cannot_be_named_refuses(self):
        directory = self.tree({
            '1000_f.sql': self.LITERAL,
            '1001_rewrite.sql': (
                'DO $rw$\nDECLARE\n  v_def text;\nBEGIN\n'
                "  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p WHERE p.proname = 'f';\n"
                "  v_def := replace(v_def, 'SELECT 1', 'SELECT 2');\n"
                '  EXECUTE v_def;\nEND\n$rw$;\n'),
        })
        r = livebody.resolve('f', paths=livebody.chain_paths(directory))
        self.assertFalse(r.resolved, 'the surgery installs a body no file text contains')
        self.assertIsNone(r.body)
        self.assertIn('1001_rewrite.sql', ' '.join(r.refusals))

    def test_an_execute_format_install_refuses(self):
        directory = self.tree({
            '1000_f.sql': self.LITERAL,
            '1001_exec.sql': (
                'DO $ex$\nBEGIN\n'
                "  EXECUTE format('CREATE OR REPLACE FUNCTION public.%I() RETURNS integer "
                "LANGUAGE sql AS $fn$ SELECT 2 $fn$', 'f');\n"
                'END\n$ex$;\n'),
        })
        r = livebody.resolve('f', paths=livebody.chain_paths(directory))
        self.assertFalse(r.resolved, 'the body is built at run time and named by format()')
        self.assertIn('1001_exec.sql', ' '.join(r.refusals))

    def test_a_literal_install_still_resolves(self):
        # The control: a chain of literal definitions with no unreadable install resolves.
        directory = self.tree({
            '1000_f.sql': self.LITERAL,
            '1002_f_again.sql': self.LITERAL.replace('SELECT 1', 'SELECT 3'),
        })
        r = livebody.resolve('f', paths=livebody.chain_paths(directory))
        self.assertTrue(r.resolved, r.refusals)
        self.assertIn('1002_f_again.sql', r.provenance.file)


class RatchetOnInstalls(unittest.TestCase):
    """The ratchet's unit is the install, not the file.

    A file that grows another unreadable install must fail, and a file that gains one readable
    body must not drop off the list while its unreadable install is still there. Both of those
    passed under a file-name key, which is why the count got greener as coverage got worse.
    """

    def setUp(self):
        self.directory = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.directory)
        self.baseline = os.path.join(self.directory, 'baseline.txt')

    def write(self, name, text):
        with open(os.path.join(self.directory, name), 'w') as handle:
            handle.write(text)

    def gate(self):
        return sqlbody._main(['sweep', self.directory, '--baseline', self.baseline])

    def keys(self):
        return {key for key, _, _ in
                sqlbody.blind_installs(os.path.join(self.directory, '1001_x.sql'),
                                       sqlbody.read_text(os.path.join(self.directory, '1001_x.sql')))}

    SURGERY = ('DO $rw$\nDECLARE\n  v_def text;\nBEGIN\n'
               "  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p WHERE p.proname = 'f';\n"
               "  v_def := replace(v_def, 'SELECT 1', 'SELECT 2');\n  EXECUTE v_def;\nEND\n$rw$;\n")
    LITERAL = ('CREATE OR REPLACE FUNCTION public.f()\n RETURNS integer\n LANGUAGE sql\n'
               'AS $fn$\n SELECT 1\n$fn$;\n')

    def test_a_new_unreadable_install_in_a_baselined_file_fails(self):
        self.write('1000_f.sql', self.LITERAL)
        self.write('1001_x.sql', self.SURGERY)
        self.write('baseline.txt', '\n'.join(sorted(self.keys())) + '\n')
        self.assertEqual(self.gate(), 0)
        # One more surgery block in the same file: same file, one more body nobody can read.
        self.write('1001_x.sql', self.SURGERY + self.SURGERY)
        self.assertEqual(self.gate(), 1, 'a second unreadable install in a listed file must fail')

    def test_a_visible_body_does_not_clear_an_unreadable_install(self):
        self.write('1000_f.sql', self.LITERAL)
        self.write('1001_x.sql', self.SURGERY)
        before = self.keys()
        self.write('baseline.txt', '\n'.join(sorted(before)) + '\n')
        self.assertEqual(self.gate(), 0)
        # The file gains a parseable body. Its surgery is still there and still unreadable.
        self.write('1001_x.sql', self.LITERAL + self.SURGERY)
        self.assertEqual(self.keys(), before, 'the unreadable install is still listed')
        self.assertEqual(self.gate(), 0)

    def test_a_cleared_entry_fails_until_the_baseline_changes(self):
        self.write('1000_f.sql', self.LITERAL)
        self.write('1001_x.sql', self.SURGERY)
        self.write('baseline.txt', '\n'.join(sorted(self.keys())) + '\n')
        self.assertEqual(self.gate(), 0)
        self.write('1001_x.sql', '-- the surgery moved into a literal CREATE\n')
        self.assertEqual(self.gate(), 1, 'a cleared entry is a commit to the baseline, not a pass')

    def test_a_missing_baseline_refuses(self):
        self.write('1000_f.sql', self.LITERAL)
        self.assertEqual(self.gate(), 2)


class HelperCallInstalls(unittest.TestCase):
    """The shape the first fix still missed: a DO block with no EXECUTE of its own.

    652 defines pg_temp.p652_fn, which reads pg_get_functiondef and EXECUTEs the result, and then
    calls it from one DO block for ten functions. The block contains neither keyword, so the block
    classifier saw a block that did nothing and reported the body from before 652 - which for
    these five functions is the body before the region check was added to the authorization
    predicate. That is the question a security reviewer asks this tool, so the superseded digest
    is asserted NOT returned, not merely counted as a refusal.
    """

    STALE = {
        # function: (file, digest of the last literal body before 652's helper patched it)
        'get_order_invoice': ('519', '14180fb4e56a76e237c454e52fa70434'),
        'merchant_statement': ('519', 'da443b92e9476d68189fc0ce5c44de44'),
        'order_chat_join_admin': ('521', '67be154e5849ca2b48471093a262f113'),
        'order_payment_summary': ('486', '0a510d8d52734835e5be3532eec0af6f'),
        'update_order_status': ('503', 'a7456aff0b84326f1129eea2acc2c0ad'),
    }

    def test_each_refuses_and_does_not_return_the_body_before_652(self):
        paths = livebody.chain_paths(MIGRATIONS)
        for name, (file, stale) in self.STALE.items():
            with self.subTest(name=name):
                r = livebody.resolve(name, paths=paths)
                self.assertFalse(r.resolved, '%s resolves to a body 652 rewrote' % name)
                self.assertNotEqual(r.md5, stale)
                self.assertIn('652_', ' '.join(r.refusals))

    def test_a_block_that_calls_an_installer_helper_is_an_install(self):
        # The mechanism, asserted on its own: 652's block produces an install event.
        path = [p for p in livebody.chain_paths(MIGRATIONS) if os.path.basename(p).startswith('652_')][0]
        text = sqlbody.read_text(path)
        helpers = frozenset(sqlbody.helper_installers(text))
        self.assertIn('p652_fn', helpers)
        kinds = [e.kind for e in sqlbody.installs(text, helpers=helpers)]
        self.assertIn('surgery', kinds)


class WidenedShapes(unittest.TestCase):
    """Two shapes that still exited 0 with a resolved body before this change."""

    LITERAL = ('CREATE OR REPLACE FUNCTION public.f()\n RETURNS integer\n LANGUAGE sql\n'
               'AS $fn$\n SELECT 1\n$fn$;\n')

    def tree(self, files):
        directory = tempfile.mkdtemp()
        for name, text in files.items():
            with open(os.path.join(directory, name), 'w') as handle:
                handle.write(text)
        self.addCleanup(shutil.rmtree, directory)
        return directory

    def test_a_create_split_across_concatenated_literals_is_an_install(self):
        directory = self.tree({
            '1000_f.sql': self.LITERAL,
            '1001_concat.sql': (
                'DO $c$\nBEGIN\n'
                "  EXECUTE 'CREATE ' || 'OR REPLACE FUNCTION public.f() RETURNS integer "
                "LANGUAGE sql AS $fn$ SELECT 2 $fn$';\n"
                'END\n$c$;\n'),
        })
        r = livebody.resolve('f', paths=livebody.chain_paths(directory))
        self.assertFalse(r.resolved, 'one statement split into two literals is still an install')

    def test_a_regexp_replace_surgery_is_an_install(self):
        directory = self.tree({
            '1000_f.sql': self.LITERAL,
            '1001_rx.sql': (
                'DO $rx$\nDECLARE\n  v_def text;\nBEGIN\n'
                "  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p WHERE p.proname = 'f';\n"
                "  v_def := regexp_replace(v_def, 'SELECT 1', 'SELECT 2');\n"
                '  EXECUTE v_def;\nEND\n$rx$;\n'),
        })
        r = livebody.resolve('f', paths=livebody.chain_paths(directory))
        self.assertFalse(r.resolved, 'regexp_replace rewrites the body too')


class HelperShapes(unittest.TestCase):
    """Two shapes the reviewer's third verdict named: a helper that executes FUNCTION DDL without
    ever reading pg_get_functiondef, and a helper reached through another helper. Neither is in
    the tree today; both are one commit away from being in it."""

    LITERAL = ('CREATE OR REPLACE FUNCTION public.f()\n RETURNS integer\n LANGUAGE sql\n'
               'AS $fn$\n SELECT 1\n$fn$;\n')

    def tree(self, files):
        directory = tempfile.mkdtemp()
        for name, text in files.items():
            with open(os.path.join(directory, name), 'w') as handle:
                handle.write(text)
        self.addCleanup(shutil.rmtree, directory)
        return directory

    def test_a_helper_that_executes_create_function_without_getfn(self):
        directory = self.tree({
            '1000_f.sql': self.LITERAL,
            '1001_h.sql': (
                'CREATE FUNCTION pg_temp.h() RETURNS void LANGUAGE plpgsql AS $h$\n'
                'BEGIN\n'
                "  EXECUTE 'CREATE OR REPLACE FUNCTION public.f() RETURNS integer LANGUAGE sql "
                "AS $fn$ SELECT 2 $fn$';\n"
                'END\n$h$;\n'
                'DO $d$\nBEGIN\n  PERFORM pg_temp.h();\nEND\n$d$;\n'),
        })
        r = livebody.resolve('f', paths=livebody.chain_paths(directory))
        self.assertFalse(r.resolved, 'a helper that executes CREATE FUNCTION installs a body')

    def test_a_helper_reached_through_another_helper(self):
        directory = self.tree({
            '1000_f.sql': self.LITERAL,
            '1001_h1.sql': (
                'CREATE FUNCTION pg_temp.h1(p_sig text) RETURNS void LANGUAGE plpgsql AS $h$\n'
                'DECLARE v_def text;\n'
                'BEGIN\n'
                '  SELECT pg_get_functiondef(p.oid) INTO v_def FROM pg_proc p '
                'WHERE p.proname = p_sig;\n'
                "  v_def := replace(v_def, 'SELECT 1', 'SELECT 2');\n"
                '  EXECUTE v_def;\n'
                'END\n$h$;\n'),
            '1002_h2.sql': (
                'CREATE FUNCTION pg_temp.h2(p_sig text) RETURNS void LANGUAGE plpgsql AS $h$\n'
                'BEGIN\n  PERFORM pg_temp.h1(p_sig);\nEND\n$h$;\n'
                'DO $d$\nBEGIN\n  PERFORM pg_temp.h2(\'f\');\nEND\n$d$;\n'),
        })
        r = livebody.resolve('f', paths=livebody.chain_paths(directory))
        self.assertFalse(r.resolved, 'a helper two hops out is still the installer')

    def test_the_resolve_line_names_its_population(self):
        # The line a reviewer quotes must say what it counted, not just print a zero.
        r = livebody.resolve('_insurance_enabled', directory=MIGRATIONS)
        self.assertTrue(r.resolved, r.refusals)
        text = livebody.report(r)
        self.assertIn('0 of', text)
        self.assertIn('install event(s)', text)
        self.assertIn('not installs this module recognises', text)
        self.assertGreater(r.installs_after, 0)


if __name__ == '__main__':
    unittest.main(verbosity=2)
