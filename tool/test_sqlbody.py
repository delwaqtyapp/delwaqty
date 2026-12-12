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

Run: python3 tool/test_sqlbody.py
"""

import os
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
    """The resolver, and the one thing it must never do: answer for the wrong overload.

    merchant_stop_remittance is the case that produced this group. 907 rewrites the
    five-argument form while the only literal CREATE in the tree installs the four-argument
    one, so a resolver that matched on the name returned the four-argument body for a
    five-argument question - confidently, and wrongly. Every test here is about the refusal
    rather than the answer, because the answer was never the hard part.
    """

    CREATE_4 = ("CREATE OR REPLACE FUNCTION public.f(p_a uuid, p_b text, p_c text, p_d text)\n"
                " RETURNS int LANGUAGE sql AS $f$ SELECT 1 $f$;\n")
    CREATE_5 = ("CREATE OR REPLACE FUNCTION public.f(p_a uuid, p_b text, p_c text, p_d text,"
                " p_e uuid)\n RETURNS int LANGUAGE sql AS $f$ SELECT 2 $f$;\n")
    # A block that names the five-argument signature and rewrites a body it fetched, which is
    # the shape 907 uses: the signature it names is not the signature any CREATE installs.
    RESHAPE = ("DO $m$ DECLARE v_def text; BEGIN\n"
               "  v_def := pg_get_functiondef('public.f(uuid,text,text,text,uuid)'::regprocedure);\n"
               "  EXECUTE replace(v_def, 'SELECT 2', 'SELECT 3');\n"
               "END $m$;\n")

    def _tree(self, files):
        import tempfile
        directory = tempfile.mkdtemp()
        for name, body in files.items():
            with open(os.path.join(directory, name), "w", encoding="utf-8") as handle:
                handle.write(body)
        return directory

    def test_a_name_with_two_signatures_and_no_arity_refuses(self):
        tree = self._tree({"001_a.sql": self.CREATE_4, "002_b.sql": self.CREATE_5})
        resolution = sb.resolve(tree, "f")
        self.assertIsNone(resolution.md5,
                          "it answered for one overload without being told which")
        self.assertFalse(resolution.proven)
        reasons = " ".join(resolution.unproven_reasons)
        self.assertIn("arity=N", reasons)
        self.assertIn("4, 5", reasons)

    def test_a_requested_arity_no_create_installs_refuses_and_withholds_the_digest(self):
        tree = self._tree({"001_a.sql": self.CREATE_4, "002_b.sql": self.RESHAPE})
        resolution = sb.resolve(tree, "f", arity=5)
        self.assertIsNone(resolution.md5,
                          "it printed a four-argument body under a five-argument request")
        # Either gate may answer here - "no statement names it with 5 arguments" when the block's
        # signature could not be read, "no CREATE installs 5 arguments" when it could - and both
        # are refusals. What must hold is that no digest came back.
        reasons = " ".join(resolution.unproven_reasons)
        self.assertIn("5 argument", reasons)

    def test_the_arity_that_is_installed_is_answered(self):
        tree = self._tree({"001_a.sql": self.CREATE_4, "002_b.sql": self.CREATE_5})
        resolution = sb.resolve(tree, "f", arity=5)
        self.assertIsNotNone(resolution.md5)
        self.assertIn("002_b.sql", str(resolution.provenance))

    def test_an_absent_function_and_a_refusal_are_different_exit_statuses(self):
        # Load-bearing: a caller that reads both as 1 cannot tell "there is no such function"
        # from "I will not answer", and those want different things done about them.
        import subprocess
        tree = self._tree({"001_a.sql": self.CREATE_4, "002_b.sql": self.CREATE_5})
        refused = subprocess.run([sys.executable, str(ROOT / "tool" / "sqlbody.py"),
                                  "resolve", tree, "f"],
                                 capture_output=True).returncode
        absent = subprocess.run([sys.executable, str(ROOT / "tool" / "sqlbody.py"),
                                 "resolve", tree, "no_such_function"],
                                capture_output=True).returncode
        self.assertEqual(1, absent)
        self.assertEqual(2, refused)

    def test_an_empty_directory_is_a_failure_not_a_pass(self):
        import tempfile
        with self.assertRaises(sb.SqlBodyError):
            sb.resolve(tempfile.mkdtemp(), "f")

class GroupK(unittest.TestCase):
    """The four Major findings on #1739's resolver, each written to be RED on this head.

    CodeRabbit's four Majors are one class: the resolver certifying a digest it did not
    compute. Each fixture below is the smallest tree that shows one of them, and each
    asserts the answer the resolver SHOULD give. They are added red on purpose - a
    resolver suite that has never been red is a suite nobody knows runs - and the fix
    turns them green without editing the expectation.
    """

    CREATE_4 = ("CREATE OR REPLACE FUNCTION public.f(p_a uuid)\n"
                " RETURNS int LANGUAGE sql AS $f$ SELECT 1 $f$;\n")
    CREATE_5 = ("CREATE OR REPLACE FUNCTION public.f(p_a uuid, p_b integer)\n"
                " RETURNS int LANGUAGE sql AS $f$ SELECT 2 $f$;\n")
    DROP_5 = "DROP FUNCTION public.f(uuid, integer);\n"

    # A block that rewrites the body through a value this module cannot read: the call to
    # replace() is assembled at runtime, so there is no anchor argument to read. The body
    # may or may not have changed and nothing here can say which.
    OPAQUE = ("DO $m$ DECLARE v_def text; v_fn text; BEGIN\n"
              "  v_def := pg_get_functiondef('public.f(uuid)'::regprocedure);\n"
              "  v_fn := 'replace';\n"
              "  EXECUTE v_fn || '(' || quote_literal(v_def) || ', ''SELECT 1'', ''SELECT 9'')';\n"
              "END $m$;\n")

    # A readable rewrite that changes only part of the body - it does not replace it in full,
    # so it cannot clear an earlier uncertainty.
    PARTIAL = ("DO $m$ DECLARE v_def text; BEGIN\n"
               "  v_def := pg_get_functiondef('public.f(uuid)'::regprocedure);\n"
               "  EXECUTE replace(v_def, 'SELECT 1', 'SELECT 2');\n"
               "END $m$;\n")

    # Two rewrites in one block where the second anchor only exists after the first has been
    # applied. Applied against the original body the second pair matches nothing.
    CHAINED = ("DO $m$ DECLARE v_def text; BEGIN\n"
               "  v_def := pg_get_functiondef('public.f(uuid)'::regprocedure);\n"
               "  v_def := replace(v_def, 'SELECT 1', 'SELECT 2');\n"
               "  v_def := replace(v_def, 'SELECT 2', 'SELECT 3');\n"
               "  EXECUTE v_def;\n"
               "END $m$;\n")

    def _tree(self, files):
        import tempfile
        directory = tempfile.mkdtemp()
        for name, body in files.items():
            with open(os.path.join(directory, name), "w", encoding="utf-8") as handle:
                handle.write(body)
        return directory

    def test_major_1_an_unrecognised_executable_rewrite_refuses(self):
        # A rewrite the module cannot read must not certify the previous digest. Reporting
        # "unchanged" after reading something that says it changed is a checker answering
        # about input it could not parse.
        tree = self._tree({"001_a.sql": self.CREATE_4, "002_b.sql": self.OPAQUE})
        resolution = sb.resolve(tree, "f", arity=1)
        # The contract is that an unproven answer is printed and REFUSED: the digest stays
        # visible because a reader needs to see what was found, and the exit status is 2 so
        # no caller may treat it as the body. That is the boundary this fixture holds.
        self.assertFalse(resolution.proven,
                         "it certified a digest while a rewrite it could not read was in "
                         "the tree")
        reasons = " ".join(resolution.unproven_reasons)
        self.assertIn("cannot read as a rewrite", reasons)
        import subprocess
        code = subprocess.run([sys.executable, str(ROOT / "tool" / "sqlbody.py"),
                               "resolve", tree, "f", "--arity", "1"],
                              capture_output=True).returncode
        self.assertEqual(2, code, "the CLI exited as if the answer were proven")

    def test_major_2_a_drop_of_another_overload_is_not_this_functions_drop(self):
        # f(uuid) is installed and f(uuid,integer) is dropped in a later file. Asking for the
        # one-argument body must answer with it, not report the function gone.
        tree = self._tree({"001_a.sql": self.CREATE_4 + self.CREATE_5,
                           "002_b.sql": self.DROP_5})
        resolution = sb.resolve(tree, "f", arity=1)
        self.assertFalse(resolution.dropped,
                         "a drop of the two-argument overload was read as a drop of the "
                         "one-argument function")
        self.assertIsNotNone(resolution.md5)

    def test_major_3_a_partial_rewrite_does_not_clear_earlier_uncertainty(self):
        # 001 leaves a rewrite nobody can read; 002 rewrites part of the body. The body is not
        # replaced in full by 002, so what 001 did is still unknown and the answer is unproven.
        tree = self._tree({"001_a.sql": self.CREATE_4,
                           "002_b.sql": self.OPAQUE,
                           "003_c.sql": self.PARTIAL})
        resolution = sb.resolve(tree, "f", arity=1)
        self.assertFalse(resolution.proven,
                         "a readable partial rewrite cleared an earlier unreadable one")
        reasons = " ".join(resolution.unproven_reasons)
        self.assertIn("cannot read as a rewrite", reasons,
                      "the earlier unreadable rewrite is no longer recorded at all")

    def test_major_4_pairs_apply_sequentially_so_a_later_anchor_sees_the_earlier_result(self):
        # The second replace's anchor exists only after the first one ran. Applied to the
        # original body both, neither, or the wrong one wins.
        tree = self._tree({"001_a.sql": self.CREATE_4, "002_b.sql": self.CHAINED})
        resolution = sb.resolve(tree, "f", arity=1)
        self.assertTrue(resolution.proven)
        expected = sb.md5_of(" SELECT 3 ")
        self.assertEqual(expected, resolution.md5,
                         "the chained rewrites did not resolve to the twice-rewritten body")

    def test_major_5_the_caveat_is_printed_on_the_same_line_as_the_digest(self):
        # A digest printed above its own "unproven:" lines reads as an answer, because the
        # number is what a person copies. The word has to sit where the number is, on the
        # value line itself - and it must not appear on a proven answer, or it stops meaning
        # anything. Both directions are asserted, from the CLI's own output rather than from
        # report() called directly, because the CLI is what a reader sees.
        import subprocess

        def printed(tree):
            return subprocess.run([sys.executable, str(ROOT / "tool" / "sqlbody.py"),
                                   "resolve", tree, "f", "--arity", "1"],
                                  capture_output=True, text=True)

        unproven = printed(self._tree({"001_a.sql": self.CREATE_4, "002_b.sql": self.OPAQUE}))
        value_lines = [line for line in unproven.stdout.splitlines()
                       if line.startswith("leaves installed:")]
        self.assertEqual(1, len(value_lines), "the report printed no single value line")
        self.assertIn("(UNPROVEN", value_lines[0],
                      "the digest was printed on a line with no caveat on it")
        import re
        self.assertRegex(value_lines[0], r"leaves installed: [0-9a-f]{32} / \d+\s+\(UNPROVEN",
                         "the caveat is not on the line that carries the digest")

        proven = printed(self._tree({"001_a.sql": self.CREATE_4, "002_b.sql": self.CHAINED}))
        proven_lines = [line for line in proven.stdout.splitlines()
                        if line.startswith("leaves installed:")]
        self.assertEqual(1, len(proven_lines))
        self.assertNotIn("UNPROVEN", proven_lines[0],
                         "a proven answer carried the unproven caveat, which makes the "
                         "caveat worthless on the answers that need it")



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
