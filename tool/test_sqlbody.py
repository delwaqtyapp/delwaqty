#!/usr/bin/env python3
"""Fixtures for tool/sqlbody.py: eleven groups, from two real failures and real files.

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
  K. a rewrite that does not follow a semicolon    655's four swaps, and the shapes that
                                                   refuse instead of reporting zero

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
    "655": "655_row_permission_requires_unscoped_grant.sql",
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

    def test_a_composed_install_refuses_instead_of_replaying_a_stale_body(self):
        # 1363 composes a CREATE ... FUNCTION and EXECUTEs it, so it offers no replace pair. Before this
        # refusal the replay carried 1115's body straight through 1363, and 1366's three pairs for
        # cashier_sync_push then rewrote a body that was one migration stale - silently, because a file
        # with no pair was treated as a file with nothing to say. A pair that does not fit raises; a
        # file that offers no pair must refuse too, and the refusal has to name the file and the form.
        p1363 = sorted(MIGRATIONS.glob("1363_*.sql"))[0]
        paths = [str(MIGRATIONS / FILES["1115"]), str(p1363)]
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replay_chain(paths, "cashier_sync_push")
        message = str(caught.exception)
        self.assertIn("1363_", message)
        self.assertIn("EXECUTEd in a DO block", message)
        self.assertIn("cashier_sync_push", message)

    def test_an_install_whose_target_cannot_be_named_refuses(self):
        # THE UNREADABLE-TARGET SHAPE, and the reason this case is this shape: a to_regprocedure or a
        # literal EXECUTE 'CREATE ... public.f' names its target, so it refuses under the first cut and
        # under the fixed one and proves nothing about the hole. Here the name is built with format(),
        # do_block_targets answers (), and the first cut read that empty tuple as "not this function"
        # and continued - leaving the previous body in place. The block installs; the module cannot say
        # what it installs; the only honest answer is a refusal.
        payload = ("v_sql := format('CREATE OR REPLACE FUNCTION public.%I() RETURNS void "
                   "AS $f$ BEGIN END $f$ LANGUAGE sql', 'cashier_sync_push');\n"
                   "EXECUTE v_sql;")
        self.assertEqual(('execute', (), 'body built and EXECUTEd in a DO block'),
                         sb._block_install(payload))
        text = "DO $g$\n" + payload + "\n$g$;\n"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replay(text, "cashier_sync_push", label="9999_synthetic.sql")
        message = str(caught.exception)
        self.assertIn("9999_synthetic.sql", message)
        self.assertIn("cannot even name", message)
        self.assertIn("cashier_sync_push", message)

    def test_length_counts_characters_and_md5_counts_bytes(self):
        # 985's _pos_void_core carries Arabic in its messages: 4959 characters, 4982 bytes.
        # A pin that printed one number for both would be wrong for exactly these bodies,
        # and Postgres length() is the character count.
        body = body_of("985", "_pos_void_core")
        self.assertEqual(4959, body.length)
        self.assertEqual(4982, len(body.text.encode("utf-8")))


class GroupK(unittest.TestCase):
    """A rewrite that does not follow a semicolon, and the shapes that refuse instead.

    The failure this closes: the statement walk ran back to the previous semicolon without
    stopping at BEGIN, THEN, ELSE or LOOP, so a rewrite that opened a block - or sat inside
    an IF - found an IF or a THEN instead of an assignment, was dropped, and the block
    reported zero pairs. Zero pairs is also what a clean block reports, which is the whole
    problem: a dropped rewrite and a clean block are the same answer to every caller.
    """

    def test_a_rewrite_that_opens_a_block_is_a_pair(self):
        block = "BEGIN\n  v_src := replace(v_src, 'a', 'b');\nEND"
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))

    def test_a_rewrite_inside_an_if_is_a_pair(self):
        block = ("BEGIN\n"
                 "  IF v_src IS NOT NULL THEN\n"
                 "    v_src := replace(v_src, 'a', 'b');\n"
                 "  END IF;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_655_reports_all_four_marker_swaps(self):
        # 655:139 and 655:145 open the body of an IF. Both were dropped before this fix,
        # and the block reported two pairs where it makes four. The two in and the two out
        # wrap regexp_replace() edits this module does not model - the "mixing" caveat in
        # the module docstring - so this fixture is about the count, not about a digest.
        pairs = sb.replace_pairs(block("655", "$p655$"))
        self.assertEqual([", NULL", ",__655NULL", ", NULL", ",__655NULL"],
                         [pair.anchor for pair in pairs])

    def test_a_rewrite_wrapped_in_upper_refuses_by_line(self):
        block = "BEGIN\n  v_src := upper(replace(v_src, 'a', 'b'));\nEND"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("line 2", str(caught.exception))
        self.assertIn("upper()", str(caught.exception))

    def test_a_rewrite_concatenated_refuses(self):
        block = "BEGIN\n  v_src := replace(v_src, 'a', 'b') || 'tail';\nEND"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("||", str(caught.exception))

    def test_a_rewrite_inside_a_case_expression_refuses(self):
        block = ("BEGIN\n"
                 "  v_src := CASE WHEN v_x THEN replace(v_src, 'a', 'b') ELSE 'y' END;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_rewrite_in_a_case_else_branch_refuses(self):
        # The ELSE twin of the fixture above. The walk out of the ELSE branch stops at
        # the THEN in front of it, so the assignment was never found and the rewrite
        # was dropped: zero pairs, the same answer a clean block reports.
        block = ("BEGIN\n"
                 "  v_src := CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("line 2", str(caught.exception))
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_rewrite_in_a_later_when_branch_refuses(self):
        block = ("BEGIN\n"
                 "  v_src := CASE WHEN v_x THEN 'y' WHEN v_z THEN replace(v_src, 'a', 'b')\n"
                 "                ELSE 'w' END;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_rewrite_in_a_simple_case_else_branch_refuses(self):
        block = ("BEGIN\n"
                 "  v_src := CASE v_x WHEN 1 THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_rewrite_in_a_nested_case_else_branch_refuses(self):
        block = ("BEGIN\n"
                 "  v_src := CASE WHEN v_x THEN CASE WHEN v_z THEN 'y'\n"
                 "                                  ELSE replace(v_src, 'a', 'b') END\n"
                 "                ELSE 'w' END;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_parenthesised_case_else_rewrite_refuses(self):
        block = ("BEGIN\n"
                 "  v_src := CASE WHEN v_x THEN 'y' ELSE (replace(v_src, 'a', 'b')) END;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_case_else_rewrite_wrapped_in_a_call_refuses(self):
        block = ("BEGIN\n"
                 "  v_src := coalesce(CASE WHEN v_x THEN 'y'\n"
                 "                         ELSE replace(v_src, 'a', 'b') END, v_src);\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_case_else_rewrite_wrapped_in_upper_refuses(self):
        block = ("BEGIN\n"
                 "  v_src := CASE WHEN v_x THEN 'y' ELSE upper(replace(v_src, 'a', 'b')) END;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("upper()", str(caught.exception))
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_case_else_rewrite_stored_by_select_into_refuses(self):
        block = ("BEGIN\n"
                 "  SELECT CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END\n"
                 "    INTO v_src;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("INTO", str(caught.exception))

    def test_a_rewrite_in_an_if_else_is_a_pair(self):
        # The control the branch refusal must not swallow: statement-level ELSE holds
        # plain assignments, and a plain assignment is a pair wherever it sits.
        block = ("BEGIN\n"
                 "  IF v_x THEN\n"
                 "    v_src := 'y';\n"
                 "  ELSE\n"
                 "    v_src := replace(v_src, 'a', 'b');\n"
                 "  END IF;\n"
                 "END")
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))

    def test_a_rewrite_in_a_statement_case_else_is_a_pair(self):
        block = ("BEGIN\n"
                 "  CASE WHEN v_x THEN\n"
                 "    v_src := 'y';\n"
                 "  ELSE\n"
                 "    v_src := replace(v_src, 'a', 'b');\n"
                 "  END CASE;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_a_case_measurement_is_not_a_refusal(self):
        # A CASE inside length() measures a body; the replace() in its ELSE branch is
        # measured, not written, so it stays neither a pair nor a refusal.
        block = ("BEGIN\n"
                 "  v_cnt := length(CASE WHEN v_x THEN 'y' ELSE replace(v_def, 'a', '') END);\n"
                 "END")
        self.assertEqual([], sb.replace_pairs(block))

    def test_a_parenthesised_case_else_upper_rewrite_refuses(self):
        block = ("BEGIN\n"
                 "  v_src := CASE WHEN v_x THEN 'y' ELSE (upper(replace(v_src, 'a', 'b'))) END;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("upper()", str(caught.exception))
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_generated_code_replace_is_not_a_refusal(self):
        # 454's backfill generates a license code from a uuid: the replace()
        # strips dashes inside substr(), casts and lpad(). That is generation
        # nested in an expression, not a rewrite of a body, and the sweep over
        # the migrations holds this shape to neither a pair nor a refusal.
        block = ("BEGIN\n"
                 "  c := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 14, 15))\n"
                 "             ::bit(60)::bigint % 1000000000000)::text, 12, '0');\n"
                 "END")
        self.assertEqual([], sb.replace_pairs(block))

    def test_a_replace_stored_by_select_into_refuses(self):
        block = "BEGIN\n  SELECT replace(v_src, 'a', 'b') INTO v_src;\nEND"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("INTO", str(caught.exception))

    def test_a_measurement_inside_an_assignment_is_not_a_refusal(self):
        # 1245 and 1022 both compute a count this way. A measurement is not a pair, and it
        # is not something to refuse either.
        block = ("BEGIN\n"
                 "  v_cnt := (length(v_def) - length(replace(v_def, 'a', ''))) / length('a');\n"
                 "END")
        self.assertEqual([], sb.replace_pairs(block))

    def test_a_case_assignment_opening_an_if_branch_refuses(self):
        # The assignment is the first statement after THEN. Hopping out of the CASE
        # branch must stop at that assignment, not hop over the THEN in front of it
        # into the IF statement and report zero pairs.
        block = ("BEGIN\n"
                 "  IF v_q THEN\n"
                 "    v_src := CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "  END IF;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("line 3", str(caught.exception))
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_case_then_assignment_opening_an_if_branch_refuses(self):
        block = ("BEGIN\n"
                 "  IF v_q THEN\n"
                 "    v_src := CASE WHEN v_x THEN replace(v_src, 'a', 'b') ELSE 'y' END;\n"
                 "  END IF;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_case_assignment_opening_an_if_else_branch_refuses(self):
        block = ("BEGIN\n"
                 "  IF v_q THEN\n"
                 "    v_src := 'z';\n"
                 "  ELSE\n"
                 "    v_src := CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "  END IF;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_case_assignment_opening_an_elsif_branch_refuses(self):
        block = ("BEGIN\n"
                 "  IF v_q THEN\n"
                 "    v_src := 'z';\n"
                 "  ELSIF v_r THEN\n"
                 "    v_src := CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "  END IF;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_case_assignment_opening_a_statement_case_branch_refuses(self):
        block = ("BEGIN\n"
                 "  CASE WHEN v_q THEN\n"
                 "    v_src := CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "  ELSE\n"
                 "    v_src := 'z';\n"
                 "  END CASE;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_case_assignment_opening_a_statement_case_else_refuses(self):
        block = ("BEGIN\n"
                 "  CASE WHEN v_q THEN\n"
                 "    v_src := 'z';\n"
                 "  ELSE\n"
                 "    v_src := CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "  END CASE;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_case_assignment_opening_an_exception_branch_refuses(self):
        block = ("BEGIN\n"
                 "  v_src := 'z';\n"
                 "EXCEPTION WHEN OTHERS THEN\n"
                 "  v_src := CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_an_upper_rewrite_opening_an_if_branch_refuses(self):
        # This shape refused before the branch hopping existed; the hop over the
        # THEN in front of the assignment silenced it again.
        block = ("BEGIN\n"
                 "  IF v_q THEN\n"
                 "    v_src := upper(replace(v_src, 'a', 'b'));\n"
                 "  END IF;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("upper()", str(caught.exception))
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_select_into_case_opening_an_if_branch_refuses(self):
        block = ("BEGIN\n"
                 "  IF v_q THEN\n"
                 "    SELECT CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END\n"
                 "      INTO v_src;\n"
                 "  END IF;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("INTO", str(caught.exception))

    def test_a_replace_of_a_case_expression_refuses(self):
        # The outer call alone would emit the (a, b) pair and drop the conditional
        # c -> d rewrite inside its first argument: a digest from an incomplete
        # pair list, reported as if it were complete.
        block = ("BEGIN\n"
                 "  v_src := replace(CASE WHEN v_x THEN v_src\n"
                 "                        ELSE replace(v_src, 'c', 'd') END, 'a', 'b');\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("first argument", str(caught.exception))

    def test_a_replace_of_an_upper_call_refuses(self):
        block = "BEGIN\n  v_src := replace(upper(v_src), 'a', 'b');\nEND"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("first argument", str(caught.exception))

    def test_a_replace_of_a_coalesce_call_refuses(self):
        block = "BEGIN\n  v_src := replace(coalesce(v_src, 'z'), 'a', 'b');\nEND"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("first argument", str(caught.exception))

    def test_a_replace_of_a_concatenation_refuses(self):
        block = "BEGIN\n  v_src := replace(v_src || '', 'a', 'b');\nEND"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("first argument", str(caught.exception))

    def test_a_plain_replace_chain_is_two_pairs(self):
        # The control the first-argument refusal must not swallow: a chain rooted
        # at a plain variable is two rewrites, in order.
        block = "BEGIN\n  v_src := replace(replace(v_src, 'c', 'd'), 'a', 'b');\nEND"
        pairs = sb.replace_pairs(block)
        self.assertEqual([("c", "d"), ("a", "b")],
                         [(pair.anchor, pair.replacement) for pair in pairs])

    def test_a_rewrite_into_a_new_variable_is_a_pair(self):
        # The shape the migrations themselves use: the body is read into v_def,
        # rewritten into v_new, and v_new is executed. A plain variable as the
        # first argument is a complete pair whichever variable receives it.
        block = "BEGIN\n  v_new := replace(v_def, 'a', 'b');\nEND"
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))

    def test_a_deeply_wrapped_rewrite_refuses(self):
        # One wrapper refuses; two wrappers around the same body variable must
        # not go quiet. Depth is not what makes 454 generation - its source is.
        block = "BEGIN\n  v_src := lpad(substr(replace(v_src, 'a', 'b'), 1, 3), 6, '0');\nEND"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_rewrite_wrapped_twice_refuses(self):
        block = "BEGIN\n  v_src := coalesce(upper(replace(v_src, 'a', 'b')), v_src);\nEND"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_deeply_wrapped_measurement_is_not_a_refusal(self):
        # A measuring call anywhere around the replace() makes its result a
        # number, however deep the replace() sits inside it.
        block = ("BEGIN\n"
                 "  v_cnt := length(lpad(replace(v_def, 'a', ''), 3, 'x'));\n"
                 "END")
        self.assertEqual([], sb.replace_pairs(block))

    def test_a_case_default_in_a_declaration_refuses(self):
        # `v_src text := ...` is a write with the type between the variable and
        # the :=. Reading only `v_src :=` missed it and reported zero pairs.
        block = ("DECLARE\n"
                 "  v_src text := CASE WHEN v_x THEN 'y' ELSE replace('s', 'a', 'b') END;\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_case_default_in_a_later_declaration_refuses(self):
        block = ("DECLARE\n"
                 "  v_a text;\n"
                 "  v_src text := CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_an_upper_default_in_a_declaration_refuses(self):
        block = ("DECLARE\n"
                 "  v_src text := upper(replace(v_src, 'a', 'b'));\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("upper()", str(caught.exception))

    def test_a_plain_default_in_a_declaration_is_a_pair(self):
        block = ("DECLARE\n"
                 "  v_src text := replace(v_src, 'a', 'b');\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))

    def test_an_equals_assignment_is_a_pair(self):
        # PL/pgSQL assigns with = as well as :=. Reading only := dropped a plain
        # rewrite in the = spelling and reported zero pairs.
        block = "BEGIN\n  v_src = replace(v_src, 'a', 'b');\nEND"
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))

    def test_a_case_under_an_equals_assignment_refuses(self):
        block = ("BEGIN\n"
                 "  v_src = CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("line 2", str(caught.exception))
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_an_upper_rewrite_under_an_equals_assignment_refuses(self):
        block = "BEGIN\n  v_src = upper(replace(v_src, 'a', 'b'));\nEND"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("upper()", str(caught.exception))
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_case_equals_assignment_opening_an_if_branch_refuses(self):
        block = ("BEGIN\n"
                 "  IF v_q THEN\n"
                 "    v_src = CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "  END IF;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("line 3", str(caught.exception))
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_an_equals_rewrite_opening_an_if_branch_is_a_pair(self):
        block = ("BEGIN\n"
                 "  IF v_q THEN\n"
                 "    v_src = replace(v_src, 'a', 'b');\n"
                 "  END IF;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_an_equals_replace_chain_is_two_pairs(self):
        block = "BEGIN\n  v_src = replace(replace(v_src, 'c', 'd'), 'a', 'b');\nEND"
        pairs = sb.replace_pairs(block)
        self.assertEqual([("c", "d"), ("a", "b")],
                         [(pair.anchor, pair.replacement) for pair in pairs])

    def test_a_deeply_wrapped_equals_rewrite_refuses(self):
        block = "BEGIN\n  v_src = lpad(substr(replace(v_src, 'a', 'b'), 1, 3), 6, '0');\nEND"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_replace_of_an_upper_call_under_equals_refuses(self):
        block = "BEGIN\n  v_src = replace(upper(v_src), 'a', 'b');\nEND"
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("first argument", str(caught.exception))

    def test_an_equals_rewrite_in_an_if_else_is_a_pair(self):
        block = ("BEGIN\n"
                 "  IF v_x THEN\n"
                 "    v_src = 'y';\n"
                 "  ELSE\n"
                 "    v_src = replace(v_src, 'a', 'b');\n"
                 "  END IF;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_an_equals_rewrite_in_a_statement_case_else_is_a_pair(self):
        block = ("BEGIN\n"
                 "  CASE WHEN v_x THEN\n"
                 "    v_src = 'y';\n"
                 "  ELSE\n"
                 "    v_src = replace(v_src, 'a', 'b');\n"
                 "  END CASE;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_an_if_comparison_is_not_an_assignment(self):
        # The control = recognition must not swallow: the = in the IF condition
        # compares, and only the assignment in the branch writes.
        block = ("BEGIN\n"
                 "  IF v_src = 'x' THEN\n"
                 "    v_src := replace(v_src, 'a', 'b');\n"
                 "  END IF;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_a_replace_in_an_if_comparison_is_not_a_rewrite(self):
        block = ("BEGIN\n"
                 "  IF replace(v_src, 'a', 'b') = 'x' THEN\n"
                 "    v_src := 'y';\n"
                 "  END IF;\n"
                 "END")
        self.assertEqual([], sb.replace_pairs(block))

    def test_an_elsif_comparison_is_not_an_assignment(self):
        block = ("BEGIN\n"
                 "  IF v_q THEN\n"
                 "    v_src := 'z';\n"
                 "  ELSIF v_src = 'x' THEN\n"
                 "    v_src = replace(v_src, 'a', 'b');\n"
                 "  END IF;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_a_while_comparison_is_not_an_assignment(self):
        block = ("BEGIN\n"
                 "  WHILE v_src = 'x' LOOP\n"
                 "    v_src = replace(v_src, 'a', 'b');\n"
                 "  END LOOP;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_a_parenthesised_comparison_is_not_an_assignment(self):
        block = ("BEGIN\n"
                 "  IF (v_src = 'x') THEN\n"
                 "    v_src := replace(v_src, 'a', 'b');\n"
                 "  END IF;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_an_update_set_equals_is_not_a_plpgsql_assignment(self):
        # UPDATE ... SET writes a table column, not a variable this module
        # follows; its = must not be read as the assignment above.
        block = "BEGIN\n  UPDATE t SET body = replace(v_src, 'a', 'b');\nEND"
        self.assertEqual([], sb.replace_pairs(block))

    def test_a_measurement_under_an_equals_assignment_is_not_a_refusal(self):
        block = "BEGIN\n  v_cnt = length(replace(v_def, 'a', ''));\nEND"
        self.assertEqual([], sb.replace_pairs(block))

    def test_a_generated_code_equals_replace_is_not_a_refusal(self):
        block = ("BEGIN\n"
                 "  c = lpad(substr(replace(gen_random_uuid()::text, '-', ''), 14, 15),"
                 " 12, '0');\n"
                 "END")
        self.assertEqual([], sb.replace_pairs(block))

    def test_a_plain_default_keyword_in_a_declaration_is_a_pair(self):
        # DEFAULT is the other spelling of a declaration default. Reading only
        # := missed it and reported zero pairs.
        block = ("DECLARE\n"
                 "  v_src text DEFAULT replace(v_def, 'a', 'b');\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))

    def test_a_case_default_keyword_in_a_declaration_refuses(self):
        block = ("DECLARE\n"
                 "  v_src text DEFAULT CASE WHEN v_x THEN 'y'"
                 " ELSE replace(v_src, 'a', 'b') END;\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_an_upper_default_keyword_in_a_declaration_refuses(self):
        block = ("DECLARE\n"
                 "  v_src text DEFAULT upper(replace(v_src, 'a', 'b'));\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("upper()", str(caught.exception))

    def test_a_deeply_wrapped_default_keyword_refuses(self):
        block = ("DECLARE\n"
                 "  v_src text DEFAULT lpad(substr(replace(v_src, 'a', 'b'), 1, 3),"
                 " 6, '0');\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_replace_of_an_upper_call_under_default_refuses(self):
        block = ("DECLARE\n"
                 "  v_src text DEFAULT replace(upper(v_src), 'a', 'b');\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("first argument", str(caught.exception))

    def test_a_plain_default_keyword_in_a_later_declaration_is_a_pair(self):
        block = ("DECLARE\n"
                 "  v_a text;\n"
                 "  v_src text DEFAULT replace(v_def, 'a', 'b');\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_a_deeply_wrapped_quoted_source_refuses(self):
        # The shallow quoted wrap refuses; quoting the variable must not move
        # the deep wrap from refusal to silence.
        block = ('BEGIN\n'
                 '  v_src := lpad(substr(replace("v_src", \'a\', \'b\'), 1, 3),'
                 ' 6, \'0\');\n'
                 'END')
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_deeply_wrapped_quoted_field_source_refuses(self):
        block = ('BEGIN\n'
                 '  v_src := lpad(substr(replace(rec."body", \'a\', \'b\'), 1, 3),'
                 ' 6, \'0\');\n'
                 'END')
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_deeply_wrapped_quoted_select_into_refuses(self):
        block = ('BEGIN\n'
                 '  SELECT lpad(substr(replace("v_src", \'a\', \'b\'), 1, 3),'
                 ' 6, \'0\') INTO v_src;\n'
                 'END')
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("INTO", str(caught.exception))

    def test_a_plain_quoted_source_rewrite_is_a_pair(self):
        block = 'BEGIN\n  v_src := replace("v_src", \'a\', \'b\');\nEND'
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_a_type_anchored_plain_default_is_a_pair(self):
        # v_def%TYPE is an ordinary declaration; the % must not end the type
        # run and drop the pair.
        block = ("DECLARE\n"
                 "  v_new v_def%TYPE := replace(v_def, 'a', 'b');\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))

    def test_a_type_anchored_case_default_refuses(self):
        block = ("DECLARE\n"
                 "  v_new v_def%TYPE := CASE WHEN v_x THEN 'y'"
                 " ELSE replace(v_def, 'a', 'b') END;\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_new'", str(caught.exception))

    def test_a_rowtype_anchored_plain_default_is_a_pair(self):
        block = ("DECLARE\n"
                 "  v_new mytab%ROWTYPE := replace(v_def, 'a', 'b');\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_a_quoted_type_case_default_refuses(self):
        block = ('DECLARE\n'
                 '  v_src "text" := CASE WHEN v_x THEN \'y\''
                 ' ELSE replace(v_src, \'a\', \'b\') END;\n'
                 'BEGIN\n'
                 '  NULL;\n'
                 'END')
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_quoted_schema_plain_default_is_a_pair(self):
        block = ('DECLARE\n'
                 '  v_src "public".mytype := replace(v_def, \'a\', \'b\');\n'
                 'BEGIN\n'
                 '  NULL;\n'
                 'END')
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_a_quoted_collation_case_default_refuses(self):
        block = ('DECLARE\n'
                 '  v_src text COLLATE "C" := CASE WHEN v_x THEN \'y\''
                 ' ELSE replace(v_src, \'a\', \'b\') END;\n'
                 'BEGIN\n'
                 '  NULL;\n'
                 'END')
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_type_anchored_default_keyword_is_a_pair(self):
        block = ("DECLARE\n"
                 "  v_new v_def%TYPE DEFAULT replace(v_def, 'a', 'b');\n"
                 "BEGIN\n"
                 "  NULL;\n"
                 "END")
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_a_quoted_target_plain_rewrite_is_a_pair(self):
        block = 'BEGIN\n  "v_src" := replace(v_src, \'a\', \'b\');\nEND'
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))

    def test_a_quoted_target_case_refuses(self):
        block = ('BEGIN\n'
                 '  "v_src" := CASE WHEN v_x THEN \'y\''
                 ' ELSE replace(v_src, \'a\', \'b\') END;\n'
                 'END')
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'v_src'", str(caught.exception))

    def test_a_quoted_target_equals_rewrite_is_a_pair(self):
        block = 'BEGIN\n  "v_src" = replace(v_src, \'a\', \'b\');\nEND'
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_a_numeric_subscript_plain_rewrite_is_a_pair(self):
        block = "BEGIN\n  arr[1] := replace(v_src, 'a', 'b');\nEND"
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))

    def test_a_numeric_subscript_case_refuses(self):
        block = ("BEGIN\n"
                 "  arr[1] := CASE WHEN v_x THEN 'y' ELSE replace(v_src, 'a', 'b') END;\n"
                 "END")
        with self.assertRaises(sb.SqlBodyError) as caught:
            sb.replace_pairs(block)
        self.assertIn("assigned to 'arr'", str(caught.exception))

    def test_a_numeric_subscript_equals_rewrite_is_a_pair(self):
        block = "BEGIN\n  arr[1] = replace(v_src, 'a', 'b');\nEND"
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_a_double_subscript_plain_rewrite_is_a_pair(self):
        block = "BEGIN\n  arr[1][2] := replace(v_src, 'a', 'b');\nEND"
        self.assertEqual(1, len(sb.replace_pairs(block)))

    def test_an_anchor_declared_with_default_keyword_resolves(self):
        block = ("DECLARE\n"
                 "  v_a text DEFAULT 'a';\n"
                 "BEGIN\n"
                 "  v_src := replace(v_src, v_a, 'b');\n"
                 "END")
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))

    def test_an_anchor_assigned_with_equals_resolves(self):
        block = ("BEGIN\n"
                 "  v_a = 'a';\n"
                 "  v_src := replace(v_src, v_a, 'b');\n"
                 "END")
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))

    def test_a_quoted_anchor_variable_resolves(self):
        block = ('DECLARE\n'
                 '  "v_a" text := \'a\';\n'
                 'BEGIN\n'
                 '  v_src := replace(v_src, "v_a", \'b\');\n'
                 'END')
        pairs = sb.replace_pairs(block)
        self.assertEqual(1, len(pairs))
        self.assertEqual(("a", "b"), (pairs[0].anchor, pairs[0].replacement))


class DoBlockTargets(unittest.TestCase):
    """What a DO block is allowed to credit as an install.

    A signature is a signature only where the code asks for a function. A string spelled like
    one is also how a position() needle, an error message and a replace() argument are written,
    and 1414 has all three in a single block.
    """

    def test_replace_arguments_are_not_installs(self):
        block = ("BEGIN\n"
                 "  v_old := 'public.assign_admin_role(p_member_id::text, p_role)';\n"
                 "  v_new := 'public.assign_admin_role(p_email => p_member_id::text)';\n"
                 "  EXECUTE replace(v_def, v_old, v_new);\n"
                 "END;")
        self.assertEqual((), sb.do_block_targets(block))

    def test_a_needle_and_a_message_are_not_installs(self):
        block = ("BEGIN\n"
                 "  IF position('public.assign_admin_role(p_member_id::text' in v_clean) > 0 THEN\n"
                 "    RAISE EXCEPTION 'still calls assign_admin_role positionally';\n"
                 "  END IF;\n"
                 "END;")
        self.assertEqual((), sb.do_block_targets(block))

    def test_a_to_regprocedure_argument_is_an_install(self):
        block = "BEGIN PERFORM to_regprocedure('public.assign_admin_role(uuid, text)'); END;"
        self.assertEqual(('assign_admin_role',), sb.do_block_targets(block))

    def test_a_regprocedure_cast_is_an_install(self):
        block = "BEGIN PERFORM 'public.assign_admin_role(uuid)'::regprocedure; END;"
        self.assertEqual(('assign_admin_role',), sb.do_block_targets(block))

    def test_a_signature_split_mid_identifier_is_refused(self):
        # The defect this case exists for: the backward scan took the nearest preceding literal,
        # so this block credited `adjust` - a function it does not touch - while the name it
        # installs is wallet_adjust. A credit is the wrong direction, so it refuses.
        block = ("BEGIN PERFORM (('public.wallet_' || "
                 "'adjust(uuid,numeric,text)')::regprocedure); END;")
        with self.assertRaises(sb.SqlBodyError):
            sb.do_block_targets(block)

    def test_a_to_regprocedure_argument_split_mid_identifier_is_refused(self):
        block = ("BEGIN PERFORM to_regprocedure(('public.wallet_' || "
                 "'adjust(uuid,numeric,text)')); END;")
        with self.assertRaises(sb.SqlBodyError):
            sb.do_block_targets(block)

    def test_a_schema_split_at_the_dot_is_still_an_install(self):
        # The narrowing: concatenation alone is not the defect. This split is at the dot, the
        # second literal is the signature, and refusing it would fire on correct code.
        block = "BEGIN PERFORM ('public.' || 'assign_admin_role(uuid)')::regprocedure; END;"
        self.assertEqual(('assign_admin_role',), sb.do_block_targets(block))

    def test_a_schema_concatenated_with_a_variable_credits_nothing(self):
        # The tree's two live `|| ... ::regprocedure` sites, 431:56 and 435:192, concatenate
        # 'public.' with a variable. Neither is a split identifier and neither is credited.
        block = ("DECLARE v_name text := 'assign_admin_role(uuid)'; BEGIN\n"
                 "  PERFORM ('public.' || v_name)::regprocedure;\n"
                 "END;")
        self.assertEqual((), sb.do_block_targets(block))

    def test_a_values_list_of_signatures_is_an_install(self):
        block = ("DECLARE r record; BEGIN\n"
                 "  FOR r IN SELECT * FROM (VALUES ('public.f(uuid)', $a$ SELECT 1; $a$),\n"
                 "                          ('public.g(uuid)', $b$ SELECT 2; $b$)) v(sig, body) LOOP\n"
                 "    PERFORM pg_get_functiondef(r.sig::regprocedure);\n"
                 "  END LOOP;\n"
                 "END;")
        self.assertEqual(('f', 'g'), sb.do_block_targets(block))

    def test_a_signature_held_in_a_variable_is_an_install(self):
        block = ("DECLARE v_sig constant text := 'public.f(uuid)'; v_def text; BEGIN\n"
                 "  v_def := pg_get_functiondef(v_sig::regprocedure);\n"
                 "END;")
        self.assertEqual(('f',), sb.do_block_targets(block))

    def test_a_wrapped_block_is_refused_rather_than_answered(self):
        block = "DO $m$ BEGIN PERFORM to_regprocedure('public.f(uuid)'); END $m$;"
        with self.assertRaises(sb.SqlBodyError):
            sb.do_block_targets(block)



    def test_a_fifteen_row_three_column_values_list_credits_every_row(self):
        # 687's shape: 15 rows, three columns, the two body columns dollar-quoted and full of
        # commas, parentheses and newlines, consumed as r.sig::regprocedure inside a loop. The
        # first version of this rule credited only the first row and the sweep went green while
        # five money bodies stopped being seen.
        rows = []
        names = ["approve_topup_request", "reject_topup_request", "approve_settlement_request",
                 "wallet_adjust", "admin_direct_topup", "admin_lookup_wallet_holder",
                 "owner_list_commission_topups"]
        for index, name in enumerate(names):
            rows.append("('public.%s(uuid)', $a$ SELECT 1, (2); -- row %d $a$, "
                        "$i$ SELECT 3, (4); $i$)" % (name, index))
        for index in range(len(names), 15):
            rows.append("('public.filler%d(uuid)', $a$ x, (y); $a$, $i$ z, (w); $i$)" % index)
        block = ("DECLARE r record; v_def text; BEGIN\n"
                 "  FOR r IN SELECT * FROM (VALUES\n      " + ",\n      ".join(rows) + "\n"
                 "  ) AS t(sig, anchor, ins) LOOP\n"
                 "    v_def := pg_get_functiondef(r.sig::regprocedure);\n"
                 "    IF position('public.needle_only(uuid)' in v_def) = 0 THEN\n"
                 "      RAISE EXCEPTION 'missing';\n"
                 "    END IF;\n"
                 "    EXECUTE replace(v_def, r.anchor, r.ins);\n"
                 "  END LOOP;\n"
                 "END;")
        targets = sb.do_block_targets(block)
        for name in names:
            self.assertIn(name, targets)
        self.assertEqual(15, len(targets))

    def test_a_two_row_values_list_credits_both_rows(self):
        block = ("BEGIN\n"
                 "  FOR r IN SELECT * FROM (VALUES ('public.f(uuid)', $a$ 1 $a$), "
                 "('public.g(uuid)', $b$ 2 $b$)) AS t(sig, body) LOOP\n"
                 "    PERFORM pg_get_functiondef(r.sig::regprocedure);\n"
                 "    IF position('public.needle_only(uuid)' in v_def) = 0 THEN\n"
                 "      RAISE EXCEPTION 'missing';\n"
                 "    END IF;\n"
                 "  END LOOP;\n"
                 "END;")
        self.assertEqual(("f", "g"), sb.do_block_targets(block))

    def test_a_two_row_select_union_all_credits_both_rows(self):
        block = ("BEGIN\n"
                 "  FOR r IN (SELECT 'public.f(uuid)'::text AS sig, $a$ 1 $a$::text AS body\n"
                 "            UNION ALL SELECT 'public.g(uuid)', $b$ 2 $b$) LOOP\n"
                 "    PERFORM pg_get_functiondef(r.sig::regprocedure);\n"
                 "    IF position('public.needle_only(uuid)' in v_def) = 0 THEN\n"
                 "      RAISE EXCEPTION 'missing';\n"
                 "    END IF;\n"
                 "  END LOOP;\n"
                 "END;")
        self.assertEqual(("f", "g"), sb.do_block_targets(block))

    def test_the_variable_rule_does_not_credit_a_string_it_merely_follows(self):
        # The false credit the first version produced: `\bsig\b[^;]*?:=` ran from the row-type
        # declaration to the next assignment anywhere below it, so a string that had nothing to
        # do with the loop was credited as an install.
        block = ("DECLARE r record; v_def text; v_other text; BEGIN\n"
                 "  FOR r IN SELECT * FROM (VALUES ('public.f(uuid)', $a$ 1 $a$)) AS t(sig, body) LOOP\n"
                 "    v_def := pg_get_functiondef(r.sig::regprocedure);\n"
                 "  END LOOP;\n"
                 "  v_other := 'public.not_an_install(uuid)';\n"
                 "END;")
        targets = sb.do_block_targets(block)
        self.assertIn("f", targets)
        self.assertNotIn("not_an_install", targets)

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


class LACallExpressionInsideAReplacePairIsNotAnInstall(unittest.TestCase):
    """Group L: an anchor that mentions a function is not a function being installed.

    1423's products_stock_accounting block carries the anchor 'round(v_shelf + v_store)::int'
    before its to_regprocedure call. The sweep reported an install of a function named `round`
    - a name invented from the anchor's first token - beside the install the block really
    performs, and the count looked plausible because one of the two was real.

    Both directions are asserted: the real target still reports, and the call expression inside
    the pair does not. A fix that only stopped naming `round` could have done it by naming
    nothing at all.
    """

    # The argument is the DO block's CONTENT, which is what the sweep passes: the body of the
    # dollar literal, not the DO statement around it.
    BLOCK = """
DECLARE
  v_oid oid := to_regprocedure('public.products_stock_accounting()');
  v_def text;
  v_old text := $o$round(v_shelf + v_store)::int$o$;
  v_new text := $o$round(v_shelf + v_store, 3)$o$;
BEGIN
  v_def := pg_get_functiondef(v_oid);
  v_def := replace(v_def, v_old, v_new);
  EXECUTE v_def;
END
"""

    def test_the_real_target_still_reports(self):
        self.assertEqual(("products_stock_accounting",), sb.do_block_targets(self.BLOCK))

    def test_the_call_expression_is_not_a_target(self):
        self.assertNotIn("round", sb.do_block_targets(self.BLOCK))

    def test_a_literal_cast_to_regprocedure_still_names(self):
        block = """
DECLARE v_oid oid := 'public.products_stock_accounting()'::regprocedure;
BEGIN
  EXECUTE pg_get_functiondef(v_oid);
END
"""
        self.assertEqual(("products_stock_accounting",), sb.do_block_targets(block))

    def test_a_message_holding_a_call_is_not_a_target(self):
        block = """
DECLARE v_oid oid := to_regprocedure('public.products_stock_accounting()');
BEGIN
  RAISE NOTICE 'rewriting products_stock_accounting (round(v_shelf)::int)';
  EXECUTE pg_get_functiondef(v_oid);
END
"""
        self.assertEqual(("products_stock_accounting",), sb.do_block_targets(block))


if __name__ == "__main__":
    sys.exit(main())
