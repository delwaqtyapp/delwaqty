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
import sys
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


if __name__ == '__main__':
    unittest.main(verbosity=2)
