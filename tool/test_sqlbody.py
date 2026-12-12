#!/usr/bin/env python3
"""Fixtures for tool/sqlbody.py: ten groups, from two real failures and ten real files.

The expected values are not this module's output. Every digest below is a value the apply
chain already confirmed live, or an arithmetic identity the file itself states, and each
one names where it is written down:

  5d9080e5148a635e2c859d9ef54b385e / 4959   _pos_void_core as 985 installs it
                                            985:1697, 1242:173, 1245:57, rollback/985:71
  96bd192dcf027a7e07e33eb1ffd9032c / 39744  cashier_sync_push as 1115 installs it
                                            1242:340, rollback/1115:42
  ef4a087d81414bc10f869316942ce7be / 6499   _finalize_order_cancel as 1234 installs it
                                            1242:232, rollback/1234:332
  8372914b34208fbcc32b4b741a5214a7 / 5435   985's body after 1245's two replacements
                                            1245:64, 1246:72
  28f41f42c63c7c30f8d10c24d4d5bf97 / 6111   the body 1246 leaves installed
                                            1246:123

One expected value is deliberately not asserted as a digest: the body 1242 leaves for
cashier_sync_push. Nothing in this tree pins it, so a test that asserted its md5 would be
asserting this module's own output. Its two lengths (40135 and 40385) are asserted instead,
because they follow from the anchors 1242 itself contains (201 -> 592, then 142 -> 392),
and the composed body is asserted to carry each stock kind once - the shape that the
positional pairing got wrong.

Each group is one real thing that happened, not a hypothetical:

  A. an anchor inside its own replacement          1242's cashier_sync_push block, 40326
  B. a prose $n$ in a header comment               1246, the second failure of 9 December
  C. the repeated-anchor block shape               $o$ $o$ $o$ $o$ $n$ $n$ twice over
  D. tag styles                                    $$, $function$, $g1054$, $a1o$, digits
  E. a body with its own dollar literals           EXECUTE $def$ ... $def$ inside a body
  F. a literal holding -- and /* */ text           not comments, and not stripped
  G. a string holding '' and a dollar sign         not a literal, and not a tag
  H. a DEFAULT argument holding " as "             the reviewer's body change in 1243 that
                                                   was not there
  I. byte exactness                                CRLF, trailing space, no final newline
  J. calibration against the chain                 the five digests above, stage by stage
  K. two overloads of one name                     749 and 907's merchant_stop_remittance,
                                                   where a name-keyed answer is a wrong one

Run: python3 tool/test_sqlbody.py
"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import sqlbody as sb

ROOT = Path(__file__).resolve().parent.parent
MIGRATIONS = ROOT / "supabase" / "migrations"

FILES = {
    "803": "803_exec_grant_and_write_gates.sql",
    "985": "985_pos_credit_sale.sql",
    "1115": "1115_cashier_sync_push_shift_resolution.sql",
    "1234": "1234_order_refund_invariant.sql",
    "1242": "1242_pos_stock_exact_kinds.sql",
    "1243": "1243_pos_stock_availability_expiry_and_scope.sql",
    "1245": "1245_pos_void_core_stock_and_deferred.sql",
    "1246": "1246_pos_void_restore_ledger.sql",
    "749": "749_settlement_fix.sql",
    "907": "907_insurance_reassign_ledger_and_release.sql",
}

_READ = {}


def source(key):
    """The migration's own bytes. A fixture that pasted a body would prove nothing."""
    if key not in _READ:
        path = MIGRATIONS / FILES[key]
        if not path.is_file():
            raise AssertionError(
                "fixture file %s is missing: the fixtures read the migrations that are "
                "committed, and a run with nothing to read is a failure, not a pass"
                % path)
        _READ[key] = sb.read_text(str(path))
    return _READ[key]


def block(key, tag):
    for region in sb.lex(source(key)):
        if region.kind == sb.DOLLAR and region.tag == tag:
            return region.content
    raise AssertionError("no %s block in %s" % (tag, FILES[key]))


def body_of(key, name):
    bodies = sb.function_bodies(source(key)).get(name)
    if not bodies:
        raise AssertionError("no CREATE FUNCTION %s in %s" % (name, FILES[key]))
    return bodies[-1]


class GroupA(unittest.TestCase):
    """An anchor that its own replacement reintroduces: 1242's cashier_sync_push block.

    Pairing the block's markers by position gave the second pair the anchor the first
    replacement had just reintroduced, and the body came out 39744-201+592-201+392 = 40326
    instead of 40135 and then 40385.
    """

    def setUp(self):
        self.body = body_of("1115", "cashier_sync_push")
        self.pairs = sb.replace_pairs(block("1242", "$cashier_sync_push$"))

    def test_pre_image_is_the_body_1115_installs(self):
        # 1242:340 pins this body before it rewrites it.
        self.assertEqual("96bd192dcf027a7e07e33eb1ffd9032c", self.body.md5)
        self.assertEqual(39744, self.body.length)

    def test_two_pairs_with_the_anchors_the_file_states(self):
        self.assertEqual(2, len(self.pairs))
        self.assertEqual([201, 142], [len(pair.anchor) for pair in self.pairs])
        self.assertEqual([592, 392], [len(pair.replacement) for pair in self.pairs])

    def test_intermediate_and_final_lengths(self):
        after_first = sb.apply(self.body.text, self.pairs[:1])
        after_both = sb.apply(self.body.text, self.pairs)
        self.assertEqual(39744 - 201 + 592, len(after_first))
        self.assertEqual(40135, len(after_first))
        self.assertEqual(40385, len(after_both))

    def test_the_positional_pairing_answer_is_not_the_answer(self):
        # 40326 is what pairing markers by position produced. Asserting it is absent is
        # the one assertion that fails if the defect comes back.
        after = sb.apply(self.body.text, self.pairs)
        self.assertNotEqual(40326, len(after))

    def test_the_buggy_pairing_really_would_give_40326(self):
        # The negative control: the same file, read the way the defect read it - the second
        # pair's anchor taken as the anchor the first replacement reintroduced - produces
        # the wrong length the spec names. Without this, "40385 is right" would only say
        # that one number differs from another.
        buggy = [self.pairs[0],
                 sb.Pair(self.pairs[0].anchor, self.pairs[1].replacement, (0, 0), 0)]
        self.assertEqual(40326, len(sb.apply(self.body.text, buggy)))

    def test_the_first_replacement_survives_the_second_pair(self):
        after = sb.apply(self.body.text, self.pairs)
        # The anchor is still there, inside the text that replaced it...
        self.assertIn(self.pairs[0].anchor, after)
        # ...and each stock kind was written exactly once: the second pair wrapped the
        # count-adjustment UPDATE, not the sale UPDATE the first pair had just written.
        self.assertEqual(1, after.count("set_config('pos.stock_kind', 'sale', true)"))
        self.assertEqual(1, after.count("set_config('pos.stock_kind', 'count_adjustment', true)"))
        self.assertEqual(1, after.count("set_config('pos.stock_replay', '1', true)"))

    def test_a_missing_anchor_is_an_error_not_a_warning(self):
        missing = sb.Pair("an anchor this body does not contain", "x", (0, 0), 0)
        with self.assertRaises(sb.SqlBodyError) as raised:
            sb.apply(self.body.text, [missing])
        self.assertIn("anchor 1 is not in the body", str(raised.exception))


class GroupB(unittest.TestCase):
    """A prose marker swallowing a real one: 1246's header says "$n$" before any literal.

    A scan that treats every $tag$ as an opener pairs that prose marker with the real $n$
    opener, and every block after it shifts by one. Expected here: the prose marker is
    comment text, the file has exactly one $n$ literal, and the block yields one pair.
    """

    def test_the_prose_marker_is_inside_a_line_comment(self):
        text = source("1246")
        offset = text.index("a comment inside the $n$ literal")
        region = [r for r in sb.lex(text) if r.start <= offset < r.end][0]
        self.assertEqual(sb.LINE_COMMENT, region.kind)

    def test_the_prose_marker_is_not_a_literal(self):
        text = source("1246")
        top_level = [r for r in sb.lex(text) if r.kind == sb.DOLLAR and r.tag == "$n$"]
        # The only real $n$ is inside the DO block, where it is a literal of that block.
        self.assertEqual([], top_level)
        inside = [r for r in sb.lex(block("1246", "$g1054$"))
                  if r.kind == sb.DOLLAR and r.tag == "$n$"]
        self.assertEqual(1, len(inside))
        # Three occurrences of the text "$n$", one literal: that gap is the failure.
        self.assertEqual(3, text.count("$n$"))

    def test_the_block_yields_one_pair(self):
        pairs = sb.replace_pairs(block("1246", "$g1054$"))
        self.assertEqual(1, len(pairs))
        self.assertEqual((134, 810), (len(pairs[0].anchor), len(pairs[0].replacement)))

    def test_the_comment_does_not_change_the_body_bytes(self):
        # 1245 leaves 8372914b / 5435 (1245:64); this file's insertion leaves
        # 28f41f42 / 6111 (1246:123).
        start = body_of("985", "_pos_void_core").text
        after_1245 = sb.apply(start, sb.replace_pairs(block("1245", "$g1053$")))
        self.assertEqual("8372914b34208fbcc32b4b741a5214a7", sb.md5_of(after_1245))
        after_1246 = sb.apply(after_1245, sb.replace_pairs(block("1246", "$g1054$")))
        self.assertEqual(6111, len(after_1246))
        self.assertEqual("28f41f42c63c7c30f8d10c24d4d5bf97", sb.md5_of(after_1246))


class GroupC(unittest.TestCase):
    """The repeated-anchor shape: each replace is preceded by an ASSERT of its own anchor.

    Markers run $o$ $o$ $o$ $o$ $n$ $n$ $o$ $o$ $o$ $o$ $n$ $n$. Two pairs come out, in
    file order, and the two asserts are anchors - not a third and a fourth pair.
    """

    def setUp(self):
        self.block = block("1242", "$cashier_sync_push$")

    def test_marker_sequence(self):
        # Each literal is two delimiters, so the raw marker sequence a positional parser
        # sees is the region sequence with every tag written twice.
        sequence = "".join({"$o$": "oo", "$n$": "nn"}[region.tag]
                           for region in sb.lex(self.block) if region.kind == sb.DOLLAR)
        self.assertEqual("oooonnoooonn", sequence)

    def test_two_pairs_and_two_anchors_in_the_same_order(self):
        pairs = sb.replace_pairs(self.block)
        anchors = sb.assert_anchors(self.block)
        self.assertEqual(2, len(pairs))
        self.assertEqual(2, len(anchors))
        self.assertEqual([pair.anchor for pair in pairs], [anchor.anchor for anchor in anchors])

    def test_pairs_come_from_calls_not_from_markers(self):
        self.assertEqual(2, self.block.count("replace("))
        self.assertEqual(2, len(sb.replace_pairs(self.block)))


class GroupD(unittest.TestCase):
    """Tag styles that are really in the tree, and the two that are not tags at all."""

    def test_double_dollar(self):
        self.assertEqual("$$", body_of("1234", "admin_review_refund").tag)

    def test_named_tags(self):
        self.assertEqual("$function$", body_of("985", "_pos_void_core").tag)
        tags = {r.tag for r in sb.lex(source("1246")) if r.kind == sb.DOLLAR}
        self.assertIn("$g1054$", tags)
        tags = {r.tag for r in sb.lex(block("1245", "$g1053$")) if r.kind == sb.DOLLAR}
        self.assertIn("$a1o$", tags)          # a letter then digits
        self.assertIn("$a2o$", tags)
        tags = {r.tag for r in sb.lex(source("1242")) if r.kind == sb.DOLLAR}
        self.assertIn("$cashier_sync_push$", tags)

    def test_a_tag_of_digits_is_not_a_tag(self):
        # PostgreSQL's tag is an identifier, so $1$ is the parameter $1 and a dollar, not
        # an opener. Reading it as a literal is how a body acquires a phantom block.
        regions = sb.lex("SELECT $1$ x $1$")
        self.assertEqual([], [r for r in regions if r.kind == sb.DOLLAR])

    def test_a_tag_inside_a_literal_is_text(self):
        regions = sb.lex("DO $g$ v := $n$text$n$; $g$")
        self.assertEqual(1, len([r for r in regions if r.kind == sb.DOLLAR]))
        self.assertEqual("$g$", [r.tag for r in regions if r.kind == sb.DOLLAR][0])


class GroupE(unittest.TestCase):
    """A body containing its own dollar-quoted literals, which stay inside the body.

    No migration in this tree has the shape, so this text is written here; the point is
    that the outer literal wins and the inner markers are body bytes.
    """

    TEXT = ("CREATE OR REPLACE FUNCTION public.f()\n"
            " RETURNS void\n"
            " LANGUAGE plpgsql\n"
            "AS $function$\n"
            "BEGIN\n"
            "  EXECUTE $def$ SELECT 1 $def$;\n"
            "END\n"
            "$function$;\n")

    def test_one_body_and_the_inner_markers_are_in_it(self):
        bodies = sb.function_bodies(self.TEXT)
        self.assertEqual(["f"], list(bodies))
        body = bodies["f"][0]
        self.assertIn("$def$ SELECT 1 $def$", body.text)
        self.assertEqual(1, len([r for r in sb.lex(self.TEXT) if r.kind == sb.DOLLAR]))

    def test_the_body_is_exactly_what_postgres_would_store(self):
        body = sb.function_bodies(self.TEXT)["f"][0]
        expected = "\nBEGIN\n  EXECUTE $def$ SELECT 1 $def$;\nEND\n"
        self.assertEqual(expected, body.text)
        self.assertEqual(sb.md5_of(expected), body.md5)


class GroupF(unittest.TestCase):
    """A literal that contains -- and /* */ text: not comments, and not stripped."""

    def test_a_real_body_with_a_block_comment_inside_it(self):
        body = body_of("803", "_member_exec_delete")
        self.assertIn("/*", body.text)
        overlapping = [r for r in sb.lex(source("803"))
                       if r.kind in (sb.LINE_COMMENT, sb.BLOCK_COMMENT)
                       and r.start < body.span[1] and r.end > body.span[0]]
        self.assertEqual([], overlapping)
        self.assertEqual(sb.md5_of(body.text), body.md5)

    def test_a_synthetic_body_keeping_both_markers(self):
        text = ("CREATE FUNCTION public.g() RETURNS void LANGUAGE sql AS $g$\n"
                "SELECT 1; -- not a comment\n"
                "/* also not a comment */\n"
                "$g$;")
        body = sb.function_bodies(text)["g"][0]
        self.assertIn("-- not a comment", body.text)
        self.assertIn("/* also not a comment */", body.text)
        self.assertEqual(len(body.text), body.length)


class GroupG(unittest.TestCase):
    """A single-quoted string holding '' and a dollar sign: not a literal, not a tag."""

    def test_the_string_is_one_region_and_holds_no_literal(self):
        text = "SELECT 'it''s $5, $notatag$ here';"
        regions = sb.lex(text)
        strings = [r for r in regions if r.kind == sb.STRING]
        self.assertEqual(1, len(strings))
        self.assertEqual("it's $5, $notatag$ here", sb.unquote_string(strings[0].text))
        self.assertEqual([], [r for r in regions if r.kind == sb.DOLLAR])

    def test_a_tag_in_a_string_is_not_an_anchor(self):
        block_text = "BEGIN v_note := 'a''b $n$ c'; END"
        self.assertEqual([], sb.replace_pairs(block_text))
        self.assertEqual([], sb.assert_anchors(block_text))


class GroupH(unittest.TestCase):
    """A CREATE FUNCTION whose DEFAULT holds a quoted string, and whose body says " as ".

    The reviewer's first extractor searched for " as " and reported a body change in 1243
    that did not exist. The AS that introduces a body is a token, not a substring.
    """

    def setUp(self):
        self.text = source("985")
        self.body = body_of("985", "pos_create_sale")

    def test_the_signature_carries_a_quoted_default(self):
        signature = self.text[:self.body.span[0]]
        self.assertIn("DEFAULT 'cash'", signature)

    def test_the_body_itself_is_full_of_as(self):
        self.assertGreater(self.body.text.count(" as "), 0)

    def test_a_search_for_as_lands_inside_the_body(self):
        create = self.text.index("CREATE OR REPLACE FUNCTION public.pos_create_sale")
        naive = self.text.find(" as ", create)
        self.assertGreater(naive, self.body.span[0],
                           "the naive ' as ' search must land inside the body, which is "
                           "what made it report a change that was not there")

    def test_the_body_1243_was_reported_for_is_found_by_token(self):
        # The false report was a body change in 1243 that was not there: a search for
        # " as " from the CREATE lands inside this body, so it read a change where the
        # file had none.
        text = source("1243")
        body = body_of("1243", "products_stock_accounting")
        create = text.index("CREATE OR REPLACE FUNCTION public.products_stock_accounting")
        self.assertGreater(text.find(" as ", create), body.span[0])
        self.assertEqual(7485, body.length)

    def test_the_token_before_the_body_is_the_as_keyword(self):
        toks = sb.tokens(self.text)
        index = next(i for i, token in enumerate(toks)
                     if token.kind == sb.LITERAL and token.start == self.body.literal_span[0])
        self.assertEqual("as", toks[index - 1].value.lower())
        self.assertEqual(sb.LITERAL, toks[index].kind)


class GroupI(unittest.TestCase):
    """Byte exactness: the digest is over the bytes between the delimiters, all of them."""

    TEXT = ("CREATE FUNCTION public.f() RETURNS void LANGUAGE plpgsql AS $f$\r\n"
            "BEGIN  \r\n"
            "  NULL;\t\r\n"
            "END"
            "$f$;")

    def test_crlf_trailing_space_and_no_final_newline_survive(self):
        body = sb.function_bodies(self.TEXT)["f"][0]
        expected = "\r\nBEGIN  \r\n  NULL;\t\r\nEND"
        self.assertEqual(expected, body.text)
        self.assertEqual(len(expected), body.length)
        self.assertEqual(sb.md5_of(expected), body.md5)

    def test_the_digest_notices_whitespace_a_length_does_not(self):
        # The same body with one line's trailing spaces removed: two characters shorter and
        # a different digest, which is why a pin prints the length beside the digest and
        # never instead of it.
        body = sb.function_bodies(self.TEXT)["f"][0]
        edited = body.text.replace("BEGIN  \r\n", "BEGIN\r\n")
        self.assertEqual(len(body.text) - 2, len(edited))
        self.assertNotEqual(sb.md5_of(edited), body.md5)

    def test_apply_keeps_them(self):
        body = sb.function_bodies(self.TEXT)["f"][0]
        pair = sb.Pair("NULL;", "NULL; -- touched", (0, 0), 0)
        after = sb.apply(body.text, [pair])
        self.assertIn("\r\n", after)
        self.assertTrue(after.endswith("END"))


class GroupJ(unittest.TestCase):
    """Calibration: the digests the apply chain already confirmed live, stage by stage."""

    def test_985_pos_void_core(self):
        body = body_of("985", "_pos_void_core")
        self.assertEqual(("5d9080e5148a635e2c859d9ef54b385e", 4959), (body.md5, body.length))

    def test_1115_cashier_sync_push(self):
        body = body_of("1115", "cashier_sync_push")
        self.assertEqual(("96bd192dcf027a7e07e33eb1ffd9032c", 39744), (body.md5, body.length))

    def test_1234_finalize_order_cancel(self):
        body = body_of("1234", "_finalize_order_cancel")
        self.assertEqual(("ef4a087d81414bc10f869316942ce7be", 6499), (body.md5, body.length))

    def test_the_chain_reaches_1245s_output_and_1246s(self):
        paths = [str(MIGRATIONS / FILES[key]) for key in ("985", "1245", "1246")]
        replay = sb.replay_chain(paths, "_pos_void_core")
        self.assertEqual([4959, 5197, 5435, 6111], [stage.length for stage in replay.stages])
        self.assertEqual("5d9080e5148a635e2c859d9ef54b385e", replay.stages[0].md5)
        self.assertEqual("8372914b34208fbcc32b4b741a5214a7", replay.stages[2].md5)
        self.assertEqual("28f41f42c63c7c30f8d10c24d4d5bf97", replay.final.md5)

    def test_length_counts_characters_and_md5_counts_bytes(self):
        # 985's _pos_void_core carries Arabic in its messages: 4959 characters, 4982 bytes.
        # A pin that printed one number for both would be wrong for exactly these bodies,
        # and Postgres length() is the character count.
        body = body_of("985", "_pos_void_core")
        self.assertEqual(4959, body.length)
        self.assertEqual(4982, len(body.text.encode("utf-8")))


class GroupK(unittest.TestCase):
    """Two overloads of one name: merchant_stop_remittance in 749 and 907.

    749 installs the four-argument form. 907's $msr$ block reads that definition with
    pg_get_functiondef, rewrites its signature to five arguments, EXECUTEs the result and
    then leaves a four-argument wrapper that delegates to it. Asked for the name alone,
    the answer this module used to give was 749's body - 37fcccda / 6475 - which is the
    body the five-argument function does not have and the four-argument function no longer
    has either. Both of those are now refusals, and the refusal names the arities.
    """

    def test_749_installs_one_overload_and_it_is_the_pre_image(self):
        body = sb.installed_body(source("749"), "merchant_stop_remittance")
        self.assertEqual(("37fcccda48a4ae2c2c38fcaa853457ae", 6475), (body.md5, body.length))
        self.assertEqual(4, body.arity)

    def test_the_name_alone_is_ambiguous_and_the_refusal_names_both_arities(self):
        with self.assertRaises(sb.AmbiguousOverload) as caught:
            sb.installed_body(source("907"), "merchant_stop_remittance")
        self.assertEqual((4, 5), caught.exception.arities)
        self.assertIn("arities 4, 5", str(caught.exception))

    def test_the_four_argument_body_is_installed_inside_a_do_block(self):
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.installed_body(source("907"), "merchant_stop_remittance", arity=4)
        self.assertIn("inside the DO block", str(caught.exception))
        self.assertIn("53793", str(caught.exception))

    def test_the_five_argument_body_is_a_rewrite_of_the_four_argument_one(self):
        # The block reads the four-argument definition and installs a five-argument one, so
        # neither arity names a single overload inside this file. That is a refusal, and it
        # says why: the two arities are the evidence.
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.installed_body(source("907"), "merchant_stop_remittance", arity=5)
        self.assertIn("more than one overload", str(caught.exception))
        self.assertIn("arities 4, 5", str(caught.exception))

    def test_the_chain_refuses_before_it_replays_anything(self):
        paths = [str(MIGRATIONS / FILES[key]) for key in ("749", "907")]
        with self.assertRaises(sb.AmbiguousOverload):
            sb.replay_chain(paths, "merchant_stop_remittance")
        for arity in (4, 5):
            with self.assertRaises(sb.SqlBodyError) as caught:
                sb.replay_chain(paths, "merchant_stop_remittance", arity=arity)
            self.assertIn("more than one overload", str(caught.exception))

    def test_a_file_that_only_rewrites_the_body_installs_nothing_of_its_own(self):
        # 1245 rewrites _pos_void_core and never creates it: the body it starts from comes
        # from 985. "Nothing installed here" is the answer, and it is not a body.
        self.assertIsNone(sb.installed_body(source("1245"), "_pos_void_core"))

    def test_an_arity_that_is_not_there_is_named_rather_than_answered(self):
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.installed_body(source("749"), "merchant_stop_remittance", arity=5)
        self.assertIn("never touched at arity 5", str(caught.exception))
        self.assertIn("appears at arity 4", str(caught.exception))

    def test_two_plain_overloads_are_answered_one_by_one(self):
        text = ("CREATE OR REPLACE FUNCTION public.f(p_one integer)\n"
                " RETURNS integer LANGUAGE sql AS $f$ SELECT 1 $f$;\n"
                "CREATE OR REPLACE FUNCTION public.f(p_one integer, p_two text)\n"
                " RETURNS integer LANGUAGE sql AS $f$ SELECT 2 $f$;\n")
        with self.assertRaises(sb.AmbiguousOverload):
            sb.installed_body(text, "f")
        self.assertEqual(" SELECT 1 ", sb.installed_body(text, "f", arity=1).text)
        self.assertEqual(" SELECT 2 ", sb.installed_body(text, "f", arity=2).text)

    def test_the_cli_refuses_with_two_rather_than_answering_or_crashing(self):
        # Exit 2 is the module saying "this is not a question I can answer", which is a
        # different word from the 1 that means "no" and from the 0 that means "yes". A
        # traceback would read as a crash of the caller's own and be retried as one.
        import contextlib
        import io

        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            code = sb._main(["body", str(MIGRATIONS / FILES["907"]),
                             "merchant_stop_remittance"])
        self.assertEqual(2, code)
        self.assertIn("2 overloads", stderr.getvalue())


def main():
    loader = unittest.TestLoader()
    suite = loader.loadTestsFromModule(sys.modules[__name__])
    result = unittest.TextTestRunner(verbosity=1).run(suite)
    groups = len([name for name in dir(sys.modules[__name__]) if name.startswith("Group")])
    print("sqlbody fixtures: %d groups, %d fixtures, %d of %d migration files read"
          % (groups, result.testsRun, len(_READ), len(FILES)))
    return 0 if result.wasSuccessful() else 1


def _walk(suite):
    for item in suite:
        if isinstance(item, unittest.TestSuite):
            yield from _walk(item)
        else:
            yield item


if __name__ == "__main__":
    sys.exit(main())
