#!/usr/bin/env python3
"""What Postgres stores as prosrc, and what a migration does to a body it did not write.

Two questions decide every pin in the migration chain, and until now every lane answered
them with its own parser:

  * what text will Postgres store as prosrc for this function in this file, and
  * what does this migration do to a body it did not write.

Both parsers were wrong in the same night, in the same way: they treated the text between
two dollar signs as a literal wherever it appeared, and paired markers by position.

  1. 1242_pos_stock_exact_kinds.sql, the cashier_sync_push block. The replacement of the
     first pair contains the anchor of the first pair inside itself. Pairing the block's
     markers by position hands the second pair the anchor the first replacement
     reintroduced, and the body comes out 39744 - 201 + 592 - 201 + 392 = 40326 instead of
     39744 - 201 + 592 = 40135 and then 40135 - 142 + 392 = 40385. A wrong answer of the
     right shape, and the only thing that catches it is a length the chain had already
     confirmed.
  2. 1246_pos_void_restore_ledger.sql. Its header comment says "a comment inside the $n$
     literal is part of the function body" before any real literal appears in the file. A
     scan that treats every $tag$ as an opener pairs that prose marker with the real $n$
     opener and every block after it shifts by one, so a body is reconstructed from the
     wrong fragments.

The fix is one lexer, and nothing downstream reading raw text: lex() decides what is code
and what is text, in Postgres's own precedence order, and every other function in this
module works on the regions it returns. A tag is a literal only in code position; a tag
inside a comment, a string or another literal is text, so a $n$ inside $g$...$g$ is not a
literal and a prose $n$ in a header is not one either.

Two things this module deliberately does not do. It does not execute SQL, so a file that
installs a body with EXECUTE inside a DO block has no CREATE FUNCTION for it here - 1242
rewrites bodies that way. replay() says so instead of pretending the file defines them, and
sweep() counts such a file as UNSEEN, prints it by name, and fails the run when a new one
appears: a file that could not be read is not a file that passed.
And it does not know which body a database holds: every entry point takes the text it
works on, so the starting point of a replay is a body you pass in, not one it guesses.

Two more limits, parked rather than fixed. Eight DO blocks mix a replace() pair with an
edit this module does not model - a regexp_replace() or a format() that rewrites the same
text - and then report a final digest that does not mention the edit it skipped: 1242
(twice), 1250, 1251, 655, 907, 1160, 1161. A digest from one of those blocks is the digest
of its replace() pairs alone. And the sweep finds a DO block by the `DO` keyword followed
by a literal, so the `DO LANGUAGE plpgsql $tag$ ... $tag$` form is invisible to it; no file
in supabase/migrations writes that way today.

Run it:
    python3 tool/sqlbody.py body   supabase/migrations/985_pos_credit_sale.sql _pos_void_core
    python3 tool/sqlbody.py pairs  supabase/migrations/1245_pos_void_core_stock_and_deferred.sql
    python3 tool/sqlbody.py replay supabase/migrations/1246_pos_void_restore_ledger.sql \
        _pos_void_core --start supabase/migrations/985_pos_credit_sale.sql
    python3 tool/sqlbody.py chain  supabase/migrations/985_pos_credit_sale.sql \
        supabase/migrations/1245_pos_void_core_stock_and_deferred.sql \
        supabase/migrations/1246_pos_void_restore_ledger.sql --function _pos_void_core
    python3 tool/sqlbody.py sweep  supabase/migrations

Fixtures: tool/test_sqlbody.py, eleven groups, run by .github/workflows/sqlbody-fixtures.yml
on any pull request that touches supabase/migrations or this module.
"""

from __future__ import annotations

import argparse
import glob
import hashlib
import os
import re
import sys
from dataclasses import dataclass, field
from typing import Dict, Iterable, List, Optional, Sequence, Tuple

__all__ = [
    "SqlBodyError",
    "Region",
    "Token",
    "Body",
    "Pair",
    "Anchor",
    "Stage",
    "Replay",
    "lex",
    "tokens",
    "function_bodies",
    "installed_body",
    "replace_pairs",
    "assert_anchors",
    "apply",
    "replay",
    "read_text",
]


class SqlBodyError(ValueError):
    """A text this module refuses to guess about.

    Every refusal names the offset and the line, because the caller is usually a checker
    looking at a migration nobody has read, and "unbalanced dollar quote" on its own sends
    that person to grep the file.
    """


# --------------------------------------------------------------------------------------
# lex
# --------------------------------------------------------------------------------------

CODE = "code"
LINE_COMMENT = "line_comment"
BLOCK_COMMENT = "block_comment"
STRING = "string"
IDENTIFIER = "identifier"
DOLLAR = "dollar"

# PostgreSQL's dollar-quote tag (scan.l): $ (ident_start ident_cont*)? $, where
# ident_start is a letter, underscore or high-bit byte and ident_cont adds digits. A tag
# may not contain a dollar and may not be all digits, so `$1$` is not a literal - `$1` is
# a parameter and the second dollar is an operator.
_TAG = re.compile(r"\$([A-Za-z_\u0080-\uffff][A-Za-z0-9_\u0080-\uffff]*)?\$")

_IDENT_CONT = re.compile(r"[A-Za-z0-9_$\u0080-\uffff]")


@dataclass(frozen=True)
class Region:
    """One stretch of the source, classified.

    start/end are offsets into the text lex() was given. For a dollar literal they cover
    the delimiters as well; `content_start`/`content_end` cover the text between them,
    which is the text Postgres stores as prosrc.
    """

    kind: str
    start: int
    end: int
    text: str
    tag: Optional[str] = None
    content_start: Optional[int] = None
    content_end: Optional[int] = None

    @property
    def is_code(self) -> bool:
        return self.kind == CODE

    @property
    def content(self) -> Optional[str]:
        if self.content_start is None:
            return None
        return self.text[self.content_start - self.start:self.content_end - self.start]


def _line_col(text: str, offset: int) -> str:
    line = text.count("\n", 0, offset) + 1
    col = offset - (text.rfind("\n", 0, offset) + 1) + 1
    return "line %d, column %d (offset %d)" % (line, col, offset)


def lex(text: str) -> List[Region]:
    """Classify every byte of `text`. The one place that decides code from text.

    Precedence is Postgres's: a line comment or block comment swallows whatever follows it
    on its line or inside it, a string swallows dollar signs, and a dollar literal swallows
    comments and strings. Nothing else in this module looks at raw text.
    """
    if not isinstance(text, str):
        raise SqlBodyError("lex() takes str, not %s" % type(text).__name__)
    regions: List[Region] = []
    i = 0
    n = len(text)
    code_start = 0

    def flush(upto: int) -> None:
        nonlocal code_start
        if upto > code_start:
            regions.append(Region(CODE, code_start, upto, text[code_start:upto]))
        code_start = upto

    while i < n:
        ch = text[i]

        if ch == "-" and text.startswith("--", i):
            flush(i)
            end = text.find("\n", i)
            end = n if end < 0 else end
            regions.append(Region(LINE_COMMENT, i, end, text[i:end]))
            i = code_start = end
            continue

        if ch == "/" and text.startswith("/*", i):
            flush(i)
            depth = 1
            j = i + 2
            while j < n and depth:
                if text.startswith("/*", j):
                    depth += 1
                    j += 2
                elif text.startswith("*/", j):
                    depth -= 1
                    j += 2
                else:
                    j += 1
            if depth:
                raise SqlBodyError("unterminated block comment at %s" % _line_col(text, i))
            regions.append(Region(BLOCK_COMMENT, i, j, text[i:j]))
            i = code_start = j
            continue

        if ch == "'":
            # E'...' is the one string form where a backslash escapes, and only when the E
            # is its own token: `SELECT e'\''` escapes, `name'...'` does not.
            escapes = False
            if i and text[i - 1] in "Ee":
                escapes = i < 2 or not _IDENT_CONT.match(text[i - 2])
            j = i + 1
            while j < n:
                c = text[j]
                if escapes and c == "\\":
                    j += 2
                    continue
                if c == "'":
                    if text[j + 1:j + 2] == "'":
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            else:
                raise SqlBodyError("unterminated string at %s" % _line_col(text, i))
            if j > n:
                raise SqlBodyError("unterminated string at %s" % _line_col(text, i))
            flush(i)
            regions.append(Region(STRING, i, j, text[i:j],
                                  content_start=i + 1, content_end=j - 1))
            i = code_start = j
            continue

        if ch == '"':
            j = i + 1
            while j < n:
                if text[j] == '"':
                    if text[j + 1:j + 2] == '"':
                        j += 2
                        continue
                    j += 1
                    break
                j += 1
            else:
                raise SqlBodyError("unterminated quoted identifier at %s"
                                   % _line_col(text, i))
            flush(i)
            regions.append(Region(IDENTIFIER, i, j, text[i:j],
                                  content_start=i + 1, content_end=j - 1))
            i = code_start = j
            continue

        if ch == "$":
            match = _TAG.match(text, i)
            if match:
                tag = match.group(0)
                close = text.find(tag, match.end())
                if close < 0:
                    raise SqlBodyError(
                        "unbalanced dollar quote: %s opened at %s is never closed"
                        % (tag, _line_col(text, i)))
                flush(i)
                regions.append(Region(DOLLAR, i, close + len(tag), text[i:close + len(tag)],
                                      tag=tag,
                                      content_start=match.end(),
                                      content_end=close))
                i = code_start = close + len(tag)
                continue
            # A bare $ that is not a tag opener: a parameter ($1), an operator, or the
            # inside of an operator name. Code.
            i += 1
            continue

        i += 1

    flush(n)
    return regions


# --------------------------------------------------------------------------------------
# tokens
# --------------------------------------------------------------------------------------

WORD = "word"
PUNCT = "punct"
LITERAL = "literal"
STRING_TOKEN = "string"
QUOTED_IDENT = "quoted_ident"


@dataclass(frozen=True)
class Token:
    kind: str
    value: str
    start: int
    end: int
    region: Optional[Region] = None


_CODE_TOKEN = re.compile(
    r"[A-Za-z_\u0080-\uffff][A-Za-z0-9_$\u0080-\uffff]*"   # identifier or keyword
    r"|::|:=|\|\||<=|>=|<>|!=|\d+(?:\.\d+)?"               # operators worth one token
    r"|\S"                                                  # any other punctuation
)


def tokens(text: str, regions: Optional[Sequence[Region]] = None) -> List[Token]:
    """The text as tokens, with every comment dropped and every literal one token.

    This is what makes walking a signature safe: a word `as` inside a string, a comment or
    a literal is inside that region and never comes back as a WORD token.
    """
    if regions is None:
        regions = lex(text)
    out: List[Token] = []
    for region in regions:
        if region.kind == CODE:
            for match in _CODE_TOKEN.finditer(region.text):
                out.append(Token(WORD if match.group(0)[0].isalpha()
                                 or match.group(0)[0] in "_$"
                                 else PUNCT,
                                 match.group(0),
                                 region.start + match.start(),
                                 region.start + match.end()))
        elif region.kind == DOLLAR:
            out.append(Token(LITERAL, region.content or "", region.start, region.end, region))
        elif region.kind == STRING:
            out.append(Token(STRING_TOKEN, unquote_string(region.text), region.start,
                             region.end, region))
        elif region.kind == IDENTIFIER:
            out.append(Token(QUOTED_IDENT, (region.content or "").replace('""', '"'),
                             region.start, region.end, region))
        # comments produce nothing
    return _fold_string_prefixes(out)


_STRING_PREFIXES = ("e", "b", "x", "n")


def _fold_string_prefixes(toks: List[Token]) -> List[Token]:
    """Drop the E/B/X/N in front of a string literal, and the U& of a unicode string.

    Postgres writes these as one token, and the lexer already read the string as one
    region; leaving the prefix as a WORD would make `replace(body, E'\\n', '')` look like
    a call whose second argument is a variable named E, which is a refusal nobody wants.
    """
    out: List[Token] = []
    i = 0
    while i < len(toks):
        token = toks[i]
        if (token.kind == WORD and i + 1 < len(toks)
                and toks[i + 1].kind == STRING_TOKEN
                and token.end == toks[i + 1].start
                and token.value.lower() in _STRING_PREFIXES):
            # E'' decodes its backslash escapes; B'', X'' and N'' do not, and a plain '...'
            # never does. The prefix is dropped here, so this is the last place that knows.
            if token.value.lower() == "e":
                literal = toks[i + 1]
                toks[i + 1] = Token(literal.kind, decode_escapes(literal.value),
                                    literal.start, literal.end, literal.region)
            i += 1
            continue
        if (token.kind == WORD and token.value.lower() == "u" and i + 2 < len(toks)
                and toks[i + 1].kind == PUNCT and toks[i + 1].value == "&"
                and toks[i + 2].kind == STRING_TOKEN
                and toks[i + 1].end == toks[i + 2].start):
            i += 2
            continue
        out.append(token)
        i += 1
    return out


def md5_of(text: str) -> str:
    """The digest Postgres md5() would give for this text: over its encoded bytes.

    length() is a different measure: it counts characters, so a body carrying Arabic or
    any other non-ASCII text has a byte length and a character length that differ, and a
    pin that prints one number for both is wrong for exactly those bodies.
    """
    return hashlib.md5(text.encode("utf-8")).hexdigest()


def unquote_string(literal: str) -> str:
    """The value of a single-quoted literal, '' collapsed to '."""
    body = literal[1:-1]
    return body.replace("''", "'")


_ESCAPE_SEQUENCES = {'n': '\n', 't': '\t', 'r': '\r', 'b': '\b', 'f': '\f',
                     '\\': '\\', "'": "'", '"': '"'}


def decode_escapes(value: str) -> str:
    """The value of an E'...' literal, whose backslash escapes Postgres decodes.

    A plain '...' literal does NOT decode: with standard_conforming_strings on, which is the
    default and this repository's setting, 'a\nb' is the four characters a, backslash, n, b.
    E'a\nb' is three, with a newline. Anchors in this chain are written with E'' whenever they
    span lines - 610's _wallet_credit rewrite is the one that found this - so a reader that
    keeps the backslash looks for a string the database never had, and every replay over that
    file refuses with "anchor is not in the body" while the anchor is there.
    """
    out: List[str] = []
    i = 0
    while i < len(value):
        c = value[i]
        if c != "\\" or i + 1 >= len(value):
            out.append(c)
            i += 1
            continue
        nxt = value[i + 1]
        if nxt in _ESCAPE_SEQUENCES:
            out.append(_ESCAPE_SEQUENCES[nxt])
            i += 2
            continue
        if nxt == "x":
            m = re.match(r"[0-9A-Fa-f]{1,2}", value[i + 2:])
            if m:
                out.append(chr(int(m.group(0), 16)))
                i += 2 + len(m.group(0))
                continue
        if nxt in "01234567":
            m = re.match(r"[0-7]{1,3}", value[i + 1:])
            out.append(chr(int(m.group(0), 8)))
            i += 1 + len(m.group(0))
            continue
        if nxt in "uU":
            m = re.match(r"[0-9A-Fa-f]{4,8}", value[i + 2:])
            if m:
                out.append(chr(int(m.group(0), 16)))
                i += 2 + len(m.group(0))
                continue
        out.append(nxt)
        i += 2
    return "".join(out)


def _is_word(token: Token, word: str) -> bool:
    return token.kind == WORD and token.value.lower() == word


def _match_paren(toks: Sequence[Token], index: int) -> int:
    """Index of the ')' that closes the '(' at `index`."""
    if not (toks[index].kind == PUNCT and toks[index].value == "("):
        raise SqlBodyError("expected '(' at offset %d" % toks[index].start)
    depth = 0
    for i in range(index, len(toks)):
        if toks[i].kind == PUNCT:
            if toks[i].value == "(":
                depth += 1
            elif toks[i].value == ")":
                depth -= 1
                if depth == 0:
                    return i
    raise SqlBodyError("unbalanced parentheses opened at offset %d" % toks[index].start)


# --------------------------------------------------------------------------------------
# function bodies
# --------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Body:
    """One body a file installs, and what Postgres would store for it.

    length and md5 are over the exact bytes between the delimiters, because that is what
    prosrc is: trailing whitespace, CRLF and a missing final newline all count. A consumer
    that prints the digest prints the length with it - tonight's worst case was the same
    length with different content, and a length-only check hides it.
    """

    name: str
    qualified: str
    text: str
    md5: str
    length: int
    tag: str
    span: Tuple[int, int]
    literal_span: Tuple[int, int]
    arity: int = 0

    def __str__(self) -> str:
        return "%s: %s / %d" % (self.qualified, self.md5, self.length)


def _qualified_name(toks: Sequence[Token], index: int) -> Tuple[str, int]:
    """Read a possibly schema-qualified name starting at `index`; return (name, next)."""
    parts: List[str] = []
    i = index
    while i < len(toks):
        token = toks[i]
        if token.kind in (WORD, QUOTED_IDENT):
            parts.append(token.value)
        else:
            break
        i += 1
        if i < len(toks) and toks[i].kind == PUNCT and toks[i].value == ".":
            i += 1
            continue
        break
    if not parts:
        raise SqlBodyError("expected a function name at offset %d" % toks[index].start)
    return ".".join(part.lower() for part in parts), i


@dataclass(frozen=True)
class _Definition:
    kind: str            # 'create' | 'drop'
    name: str            # bare, lowercased
    qualified: str
    body: Optional[Body]
    offset: int
    arity: int           # argument count, so a DROP of another overload is not this one


def _arity(toks: Sequence[Token], open_index: int, close_index: int) -> int:
    """How many arguments the signature between the parentheses declares."""
    if close_index == open_index + 1:
        return 0
    depth = 0
    count = 1
    for i in range(open_index + 1, close_index):
        token = toks[i]
        if token.kind == PUNCT:
            if token.value in "([":
                depth += 1
            elif token.value in ")]":
                depth -= 1
            elif token.value == "," and depth == 0:
                count += 1
    return count


def _definitions(text: str) -> List[_Definition]:
    toks = tokens(text)
    out: List[_Definition] = []
    i = 0
    while i < len(toks):
        token = toks[i]
        if _is_word(token, "create"):
            j = i + 1
            if j < len(toks) and _is_word(toks[j], "or"):
                j += 1
                if j < len(toks) and _is_word(toks[j], "replace"):
                    j += 1
            if not (j < len(toks) and _is_word(toks[j], "function")):
                i += 1
                continue
            qualified, k = _qualified_name(toks, j + 1)
            if not (k < len(toks) and toks[k].kind == PUNCT and toks[k].value == "("):
                raise SqlBodyError("function %s has no argument list (offset %d)"
                                   % (qualified, toks[j].start))
            close_paren = _match_paren(toks, k)
            arity = _arity(toks, k, close_paren)
            k = close_paren + 1
            # Walk the clause after the signature for the AS keyword. Everything between
            # is RETURNS, LANGUAGE, SET, WINDOW and so on; the first WORD `as` is the one
            # that introduces the body, because every other `as` in that stretch is inside
            # a string or a comment and never reaches here as a WORD.
            literal_index = None
            while k < len(toks):
                if _is_word(toks[k], "as"):
                    literal_index = k + 1
                    break
                if toks[k].kind == PUNCT and toks[k].value == ";":
                    break
                k += 1
            if literal_index is None or literal_index >= len(toks):
                raise SqlBodyError("CREATE FUNCTION %s has no AS body before its statement "
                                   "ends (offset %d)" % (qualified, toks[j].start))
            literal = toks[literal_index]
            if literal.kind not in (LITERAL, STRING_TOKEN):
                raise SqlBodyError(
                    "CREATE FUNCTION %s has %r after AS, not a literal body (offset %d)"
                    % (qualified, literal.value[:40], literal.start))
            if literal.kind == STRING_TOKEN:
                content = literal.value
                tag = "'"
                span = (literal.start + 1, literal.end - 1)
            else:
                content = literal.value
                tag = literal.region.tag
                span = (literal.region.content_start, literal.region.content_end)
            out.append(_Definition(
                "create",
                qualified.split(".")[-1],
                qualified,
                Body(qualified.split(".")[-1], qualified, content,
                     md5_of(content), len(content), tag, span,
                     (literal.start, literal.end), arity),
                token.start, arity))
            i = literal_index + 1
            continue
        if _is_word(token, "drop") and i + 1 < len(toks) and _is_word(toks[i + 1], "function"):
            j = i + 2
            if j + 1 < len(toks) and _is_word(toks[j], "if") and _is_word(toks[j + 1], "exists"):
                j += 2
            qualified, k = _qualified_name(toks, j)
            drop_arity = -1
            if k < len(toks) and toks[k].kind == PUNCT and toks[k].value == "(":
                drop_arity = _arity(toks, k, _match_paren(toks, k))
            out.append(_Definition("drop", qualified.split(".")[-1], qualified, None,
                                   token.start, drop_arity))
            i = k
            continue
        i += 1
    return out


def function_bodies(text: str) -> Dict[str, List[Body]]:
    """{bare name: [Body]} in file order, one entry per CREATE [OR REPLACE] FUNCTION.

    The last Body for a name is what the file leaves installed, unless a DROP FUNCTION for
    it comes later - installed_body() answers that question directly. A body installed by
    EXECUTE inside a DO block does not appear: this module does not run SQL.
    """
    out: Dict[str, List[Body]] = {}
    for definition in _definitions(text):
        if definition.kind == "create" and definition.body is not None:
            out.setdefault(definition.name, []).append(definition.body)
    return out


def installed_body(text: str, name: str) -> Optional[Body]:
    """The body this file leaves installed for `name`, or None if it drops it.

    This module tracks names, not signatures, so a DROP is matched to a body by argument
    count. 985 drops the old nine-argument pos_create_sale and installs an eleven-argument
    one, and without the count the drop would erase the body the same file installs. Two
    overloads with the same arity and different types would still be conflated here, and
    no file in this tree has that shape.
    """
    name = name.split(".")[-1].lower()
    current: Optional[Body] = None
    for definition in _definitions(text):
        if definition.name != name:
            continue
        if definition.kind == "create":
            current = definition.body
        elif current is not None and (definition.arity == -1
                                      or definition.arity == current.arity):
            current = None
    return current


# --------------------------------------------------------------------------------------
# replace pairs and asserts
# --------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Pair:
    """One rewrite: `anchor` becomes `replacement`, both as Postgres would see them."""

    anchor: str
    replacement: str
    span: Tuple[int, int]
    call_offset: int

    def __iter__(self):
        # Keeps `for anchor, replacement in pairs` working, which is how the spec writes it.
        yield self.anchor
        yield self.replacement


@dataclass(frozen=True)
class Anchor:
    """One ASSERT position(<anchor> IN <body>): the same tag, a different thing."""

    anchor: str
    span: Tuple[int, int]
    call_offset: int


class _Expression:
    """Evaluates the little expression language a replace() argument uses.

    A literal, a string, a declared variable, or a `||` chain of those. Nothing else: an
    argument this cannot read is refused by name rather than guessed at, because the guess
    would be a body nobody can pin.
    """

    def __init__(self, toks: Sequence[Token]):
        self.toks = toks
        self.declared: Dict[str, Tuple[int, int]] = {}
        self._find_declarations()

    def _find_declarations(self) -> None:
        """NAME [type] := <expression>;  in the DECLARE section, by token span.

        The := scan below is the original one. Beside it, an assignment or
        declaration default at a statement start - `v_a = 'a'`,
        `v_a text DEFAULT 'a'`, `v_a v_b%TYPE := 'a'`, a quoted name - records
        its plain name the same way, so an anchor spelled with any of them
        resolves like the := spelling instead of refusing as undeclared. Only
        a statement start records: the `=` of `IF v_a = 'a'` is a comparison
        and must not declare anything.
        """
        for i, token in enumerate(self.toks):
            if _at_statement_start(self.toks, i):
                rhs = _assign_rhs(self.toks, i)
                if (rhs is not None and token.kind in (WORD, QUOTED_IDENT)
                        and _target_end(self.toks, i) == i + 1):
                    name = (token.value if token.kind == QUOTED_IDENT
                            else token.value.lower())
                    self.declared.setdefault(name, (rhs, self._statement_end(rhs)))
            if not (token.kind == PUNCT and token.value == ":="):
                continue
            # `v_anchor text := ...` and `c_pre_md5 constant text := ...`: the declared
            # name is the last word of the run of words before the :=, because the rest of
            # that run is the type.
            run = []
            j = i - 1
            while j >= 0 and self.toks[j].kind == WORD:
                run.append(self.toks[j].value.lower())
                j -= 1
            if not run:
                continue
            self.declared.setdefault(run[-1], (i + 1, self._statement_end(i + 1)))

    def _statement_end(self, start: int) -> int:
        depth = 0
        i = start
        while i < len(self.toks):
            token = self.toks[i]
            if token.kind == PUNCT:
                if token.value == "(":
                    depth += 1
                elif token.value == ")":
                    depth -= 1
                elif token.value == ";" and depth == 0:
                    return i
            i += 1
        return len(self.toks)

    def value(self, start: int, end: int) -> str:
        """The text of toks[start:end] as a value."""
        parts: List[str] = []
        i = start
        while i < end:
            token = self.toks[i]
            if token.kind in (LITERAL, STRING_TOKEN):
                parts.append(token.value)
                i += 1
            elif token.kind in (WORD, QUOTED_IDENT):
                # A quoted name is the same variable its declaration spelled:
                # exact first, then the folded form an unquoted declaration
                # recorded.
                declared = self.declared.get(token.value)
                if declared is None:
                    declared = self.declared.get(token.value.lower())
                if declared is None:
                    raise SqlBodyError(
                        "cannot read %r as a value: it is not a literal, a string or a "
                        "variable declared in this block (offset %d)"
                        % (token.value, token.start))
                parts.append(self.value(*declared))
                i += 1
            elif token.kind == PUNCT and token.value == "||":
                i += 1
            elif token.kind == PUNCT and token.value == "(":
                close = _match_paren(self.toks, i)
                parts.append(self.value(i + 1, close))
                i = close + 1
            elif token.kind == PUNCT and token.value == "::":
                # a cast on a literal changes nothing about its text
                i += 2
            else:
                raise SqlBodyError("cannot read %r as a value (offset %d)"
                                   % (token.value, token.start))
        return "".join(parts)


def _split_arguments(toks: Sequence[Token], open_index: int) -> List[Tuple[int, int]]:
    """(start, end) token spans of each argument of the call whose '(' is at open_index."""
    close = _match_paren(toks, open_index)
    spans: List[Tuple[int, int]] = []
    depth = 0
    start = open_index + 1
    for i in range(open_index + 1, close):
        token = toks[i]
        if token.kind == PUNCT:
            if token.value in "([":
                depth += 1
            elif token.value in ")]":
                depth -= 1
            elif token.value == "," and depth == 0:
                spans.append((start, i))
                start = i + 1
    if close > start or spans:
        spans.append((start, close))
    return [span for span in spans if span[0] < span[1]]


def _calls(toks: Sequence[Token], name: str) -> List[Tuple[int, int]]:
    """[(open_paren_index, close_paren_index)] for every `name(` in the token stream."""
    out = []
    for i, token in enumerate(toks):
        if _is_word(token, name) and i + 1 < len(toks) \
                and toks[i + 1].kind == PUNCT and toks[i + 1].value == "(":
            out.append((i + 1, _match_paren(toks, i + 1)))
    return out


# The words that end a statement as surely as a semicolon does. A rewrite can be the first
# statement of a block, and then there is no semicolon in front of it to find: the walk
# back runs past BEGIN into the statement before it, finds something that is not an
# assignment, and the pair is dropped while the block still reports a clean zero.
_OPENERS = frozenset(("begin", "then", "else", "loop", "declare"))

# Calls whose result is a number, a count or a digest: a replace() inside one is a
# measurement of a body, never a rewrite of it. length() is the one 1245 uses.
_MEASURES = frozenset(("length", "char_length", "character_length", "octet_length",
                       "bit_length", "md5", "position", "strpos"))


def _statement_start(toks: Sequence[Token], index: int) -> int:
    """Index of the first token of the statement containing toks[index].

    A statement ends at a semicolon, at the `(` whose argument the call is, at the opener
    of the block it sits in, and at the start of the text. The openers are the point:
    `v_src := replace(v_src, a, b)` as the first statement of a block has no semicolon in
    front of it, and walking past BEGIN into the previous statement is how a rewrite got
    dropped while the block reported zero pairs - which is also what a clean block reports.
    """
    depth = 0
    i = index
    while i > 0:
        token = toks[i - 1]
        if token.kind == PUNCT:
            if token.value == ")":
                depth += 1
            elif token.value == "(":
                if depth == 0:
                    break
                depth -= 1
            elif token.value == ";" and depth == 0:
                break
        elif depth == 0 and token.kind == WORD and token.value.lower() in _OPENERS:
            break
        i -= 1
    return i


# Words that end the type run of a declaration: a statement starting with one of
# these is not `name type := ...`, however many words follow it.
_NOT_TYPE_WORDS = frozenset(("then", "else", "elsif", "case", "when", "select", "if",
                             "loop", "begin", "end", "return", "execute", "exception",
                             "declare", "into", "from", "where", "exit", "continue",
                             "raise", "perform", "assert"))

# Words that are never a variable reference inside a replace() source: keywords,
# literals in word form, and the parameterless functions Postgres spells as words.
_NOT_VARIABLES = frozenset(("case", "when", "then", "else", "end", "and", "or", "not",
                            "in", "is", "null", "true", "false", "between", "like",
                            "ilike", "exists", "select", "from", "where", "as",
                            "distinct", "all", "any", "some", "collate", "escape",
                            "similar", "to", "isnull", "notnull", "current_date",
                            "current_time", "current_timestamp", "localtime",
                            "localtimestamp", "current_user", "session_user", "user"))


# Statement starters that are never an assignment target: a statement starting
# with one of these compares, selects, updates or calls, however a `=` or a
# `:=` later in it reads. `IF v_src = ...` and `UPDATE t SET body = ...` are
# the shapes this guards: the walk lands on IF or UPDATE, and the `=` inside
# them must not be read back as an assignment to IF or UPDATE.
_STATEMENT_WORDS = _NOT_TYPE_WORDS | frozenset((
    "update", "insert", "delete", "with", "for", "while", "values", "set",
    "create", "drop", "alter", "grant", "revoke", "commit", "rollback", "do"))


def _at_statement_start(toks: Sequence[Token], index: int) -> bool:
    """True when toks[index] opens a statement: start, after `;`, after an opener."""
    if index == 0:
        return True
    prev = toks[index - 1]
    if prev.kind == PUNCT and prev.value == ";":
        return True
    return prev.kind == WORD and prev.value.lower() in _OPENERS


def _match_bracket(toks: Sequence[Token], index: int) -> Optional[int]:
    """Index of the ']' that closes the '[' at `index`, or None."""
    depth = 0
    for i in range(index, len(toks)):
        if toks[i].kind == PUNCT:
            if toks[i].value == "[":
                depth += 1
            elif toks[i].value == "]":
                depth -= 1
                if depth == 0:
                    return i
    return None


def _target_end(toks: Sequence[Token], outer: int) -> Optional[int]:
    """Index just past the assignment target starting at `outer`, or None.

    A target is a name - word or quoted - followed by field and subscript
    steps: `rec.body`, `rec."body"`, `arr[1]`, `arr[1][2]`, `arr[v_i]`. The
    subscript is consumed whole, balanced, so an `=` inside it compares and
    never assigns, and a digit subscript reads like a variable one.
    """
    if toks[outer].kind not in (WORD, QUOTED_IDENT):
        return None
    i = outer + 1
    while i < len(toks) and i <= outer + 16:
        token = toks[i]
        if (token.kind == PUNCT and token.value == "." and i + 1 < len(toks)
                and toks[i + 1].kind in (WORD, QUOTED_IDENT)):
            i += 2
            continue
        if token.kind == PUNCT and token.value == "[":
            close = _match_bracket(toks, i)
            if close is None:
                return None
            i = close + 1
            continue
        break
    return i


def _assign_rhs(toks: Sequence[Token], outer: int) -> Optional[int]:
    """Index just past the operator of the assignment at `outer`, or None.

    The spellings that assign: `v_src := ...`, `v_src = ...`, a quoted or
    subscripted target under either operator, and a declaration default,
    `v_src text := ...` or `v_src text DEFAULT ...`, where the type sits
    between the variable and the operator. Reading only `v_src :=` missed
    every other spelling and reported its rewrites as zero pairs - the same
    answer a clean block reports.

    `=` assigns only at a statement start, directly after the target. The
    walk lands on the enclosing statement, so a comparison's `=` sits inside
    a statement starting with IF, WHILE, WHEN, RETURN or UPDATE, and those
    starters are refused as targets before any operator is read; a `=` after
    a type run is not an assignment either, so `UPDATE t SET body = ...`
    never reads as one. The type run is words and quoted names, a qualified
    name, a %TYPE or %ROWTYPE anchor, array brackets, a COLLATE name, and a
    parenthesised size like varchar(10); a "(" holding anything else is a
    call, and a statement keyword ends the run, so `IF v_x THEN` and
    `EXECUTE replace(...)` never read as declarations.
    """
    token = toks[outer]
    if token.kind == WORD:
        if token.value.lower() in _STATEMENT_WORDS:
            return None
    elif token.kind != QUOTED_IDENT:
        return None
    end = _target_end(toks, outer)
    if end is None or end >= len(toks):
        return None
    if toks[end].kind == PUNCT and toks[end].value == ":=":
        return end + 1
    if toks[end].kind == PUNCT and toks[end].value == "=":
        return end + 1 if _at_statement_start(toks, outer) else None
    if end != outer + 1:
        return None
    words = 0
    i = outer + 1
    while i < len(toks) and i <= outer + 24:
        token = toks[i]
        if token.kind == PUNCT and token.value == ":=":
            return i + 1 if words else None
        if _is_word(token, "default"):
            return i + 1 if words else None
        if token.kind == WORD:
            if token.value.lower() in _NOT_TYPE_WORDS:
                return None
            words += 1
            i += 1
            continue
        if token.kind == QUOTED_IDENT:
            words += 1
            i += 1
            continue
        if token.kind == PUNCT and token.value == ".":
            i += 1
            continue
        if token.kind == PUNCT and token.value == "%":
            if (i + 1 < len(toks) and toks[i + 1].kind == WORD
                    and toks[i + 1].value.lower() in ("type", "rowtype")):
                words += 1
                i += 2
                continue
            return None
        if token.kind == PUNCT and token.value == "[":
            close = _match_bracket(toks, i)
            if close is None:
                return None
            if any(toks[j].kind != PUNCT
                   or not (toks[j].value == "," or toks[j].value.isdigit())
                   for j in range(i + 1, close)):
                return None
            i = close + 1
            continue
        if token.kind == PUNCT and token.value == "(":
            try:
                close = _match_paren(toks, i)
            except SqlBodyError:
                return None
            if any(toks[j].kind != PUNCT
                   or not (toks[j].value == ","
                           or toks[j].value.replace(".", "").isdigit())
                   for j in range(i + 1, close)):
                return None
            i = close + 1
            continue
        return None
    return None


def _write_at(toks: Sequence[Token], outer: int) -> Optional[str]:
    """The write starting at `outer`: "assign", "select", or None.

    A SELECT directly inside "(" is a subquery, not the statement the value lands
    in, so it is not a write here: the walk must hop its "(" to the assignment
    around it. A statement SELECT has a boundary - an opener, a semicolon, the
    start of the text - in front of it, never a "(".
    """
    if _is_word(toks[outer], "select"):
        if (outer > 0 and toks[outer - 1].kind == PUNCT
                and toks[outer - 1].value == "("):
            return None
        return "select"
    if _assign_rhs(toks, outer) is not None:
        return "assign"
    return None


def _source_is_variable(toks: Sequence[Token], call_open: int) -> bool:
    """True when a replace() rewrites a variable, not a generated value.

    454 strips the dashes from gen_random_uuid()::text inside substr() and lpad():
    generation, whose source names no variable. The same wrapper depth around
    replace(v_src, ...) truncates and pads a body. Depth cannot tell the two
    apart; the source can. A variable reference is a word that is no keyword, no
    function name (a word before "("), no type (a word after :: or before a
    string literal), and no schema name (a word before ".", whose field decides).
    """
    args = _split_arguments(toks, call_open)
    if len(args) != 3:
        return False
    start, end = args[0]
    for i in range(start, end):
        token = toks[i]
        # A quoted name is a variable reference exactly as a word is - the
        # first-argument check already reads it so, and the two checks must
        # not disagree: quoting the body variable moved a deep wrap from
        # refusal to silence while they did. The exclusions below still
        # apply: a quoted type after ::, a quoted function name before "(",
        # and a quoted schema before "." are not the variable.
        if token.kind == WORD and token.value.lower() in _NOT_VARIABLES:
            continue
        if token.kind not in (WORD, QUOTED_IDENT):
            continue
        prev = toks[i - 1] if i > 0 else None
        nxt = toks[i + 1] if i + 1 < end else None
        if prev is not None and prev.kind == PUNCT and prev.value == "::":
            continue
        if nxt is not None and nxt.kind == PUNCT and nxt.value == "(":
            continue
        if nxt is not None and nxt.kind in (STRING_TOKEN, LITERAL):
            continue
        if prev is not None and prev.kind == PUNCT and prev.value == ".":
            base = toks[i - 2] if i >= 2 else None
            if base is not None and base.kind == PUNCT and base.value == "::":
                continue
            return True
        if nxt is not None and nxt.kind == PUNCT and nxt.value == ".":
            continue
        return True
    return False


def _enclosing_write(toks: Sequence[Token], index: int,
                     hop_parens: bool) -> Tuple[Optional[str], int]:
    """(kind, outer): the write enclosing toks[index], hopping over CASE branches.

    kind is "assign" when the enclosing statement assigns to a variable, "select"
    when it is a SELECT, and None when the call sits in no write this module
    follows. The hops are the point. The walk out of an ELSE branch stops at the
    THEN in front of it, and the walk out of a CASE nested in a call stops at
    its "(", so one statement walk finds a branch value where the assignment
    is, the guard falls through, and the rewrite is dropped as zero pairs.
    Hopping over each branch opener - and, from a branch, over each "(" the
    CASE is nested in, stopping at a measuring call, whose result is a number
    and not a body - reaches the statement the value actually lands in.

    The write at each landing is checked before hopping further. When the
    assignment is itself the first statement of an IF, ELSIF, statement-CASE or
    EXCEPTION branch, the walk lands on it with a THEN or ELSE in front of it;
    hopping first jumped over that assignment into the enclosing IF or CASE and
    reported zero pairs for a rewrite one level in.

    hop_parens is False for the shallow walk from inside an expression: it hops
    only a "(" a branch opens directly, `ELSE (upper(replace(...)))`. The deep
    walk hops every "(", and its caller refuses only when the replace() source
    is a variable - 454's generated uuid stays generation at any depth, while a
    body variable wrapped twice refuses like one wrapped once.
    """
    outer = _statement_start(toks, index)
    while True:
        kind = _write_at(toks, outer)
        if kind is not None:
            return kind, outer
        if outer == 0:
            return None, outer
        prev = toks[outer - 1]
        if prev.kind == WORD and prev.value.lower() in ("then", "else"):
            outer = _statement_start(toks, outer - 1)
            continue
        if prev.kind == PUNCT and prev.value == "(":
            wrapper = toks[outer - 2] if outer >= 2 else None
            if wrapper is not None and wrapper.kind == WORD \
                    and wrapper.value.lower() in _MEASURES:
                return None, outer
            if not hop_parens and not (wrapper is not None and wrapper.kind == WORD
                                       and wrapper.value.lower() in ("then", "else")):
                return None, outer
            outer = _statement_start(toks, outer - 1)
            continue
        return None, outer


def _refuse_branch_rewrite(toks: Sequence[Token], call_open: int, text: str, var: str):
    raise SqlBodyError(
        "the replace() at %s sits inside an expression assigned to %r, which this "
        "module cannot read as a rewrite; write it as a plain %r statement or pin "
        "the result yourself"
        % (_line_col(text, toks[call_open - 1].start), var,
           "%s := replace(%s, ...)" % (var, var)))


def _refuse_wrapped_rewrite(toks: Sequence[Token], call_open: int, text: str,
                            wrapper: Optional[Token], var: str):
    # The wrapper names a call only when it is one: a parenthesised right-hand
    # side reaches here with the assignment operator in front of its "(",
    # and "wrapped in :=()" would name a call that is not there.
    if (wrapper is not None and wrapper.kind == WORD
            and wrapper.value.lower() not in ("then", "else", "default")):
        wrapped = "%s()" % wrapper.value
    else:
        wrapped = "parentheses"
    raise SqlBodyError(
        "the replace() at %s is wrapped in %s inside a statement assigned to "
        "%r, which this module cannot read as a rewrite; write it as a plain "
        "%r statement or pin the result yourself"
        % (_line_col(text, toks[call_open - 1].start), wrapped,
           var, "%s := replace(%s, ...)" % (var, var)))


def _refuse_if_stored_by_select_into(toks: Sequence[Token], call_open: int, text: str):
    close = _match_paren(toks, call_open)
    for token in toks[close:]:
        if token.kind == PUNCT and token.value == ";":
            return
        if _is_word(token, "into"):
            raise SqlBodyError(
                "the replace() at %s is stored by SELECT ... INTO rather than :=, "
                "which this module cannot read as a rewrite"
                % _line_col(text, toks[call_open - 1].start))


def _rewrite_target(toks: Sequence[Token], call_open: int, text: str = "") -> Optional[str]:
    """The variable a replace() writes into, when the call is a rewrite and not a measure.

    1245 is why this exists. It rewrites the body twice and then measures the result twice
    with `length(replace(v_src, v_marker, ''))`. Those two calls are not rewrites: their
    result is a number, not a body. Pairing them as pairs - which "a pair comes from one
    call" invites - deletes the marker from the body on the way to a digest that then
    agrees with nothing.

    A call that writes into a variable and cannot be read as a rewrite is refused rather
    than skipped. Zero pairs is what a clean block reports, so a dropped rewrite and a
    clean block are the same answer to every caller: a refusal that names the line costs a
    lane five minutes, and a silent zero costs a night.
    """
    start = _statement_start(toks, call_open)
    before = toks[start - 1] if start else None
    if before is not None and before.kind == PUNCT and before.value == "(":
        # An argument of another call. `length(replace(...))` is how 1245 measures the body
        # between its two rewrites, and a measurement is not a pair. Any other wrapper -
        # upper(), format(), a coalesce() - carries text, so a replace() inside it can be a
        # rewrite whose result this module cannot follow to the variable it lands in.
        wrapper = toks[start - 2] if start >= 2 else None
        if wrapper is not None and wrapper.kind == WORD \
                and wrapper.value.lower() in _MEASURES:
            return None
        # The enclosing write is found by hopping, not by one walk: the "(" can
        # open a CASE branch - `ELSE (replace(...))`, `ELSE upper(replace(...))` -
        # and one walk out of the branch stops at its THEN or ELSE.
        kind, enclosing = _enclosing_write(toks, start - 1, hop_parens=False)
        if kind == "assign":
            if wrapper is not None and wrapper.kind == WORD \
                    and wrapper.value.lower() in ("then", "else"):
                _refuse_branch_rewrite(toks, call_open, text, toks[enclosing].value)
            _refuse_wrapped_rewrite(toks, call_open, text, wrapper, toks[enclosing].value)
        if kind == "select":
            _refuse_if_stored_by_select_into(toks, call_open, text)
            return None
        # Deeper than one wrapper, the shallow walk stops at the next "(" and the
        # assignment is never reached. Hop every "(" - a measuring call still
        # stops the walk - and let the source decide: a body variable wrapped
        # twice is the rewrite one wrapper refuses, while 454's generated uuid
        # is generation at any depth and stays neither pair nor refusal.
        kind, enclosing = _enclosing_write(toks, start - 1, hop_parens=True)
        if kind == "assign" and _source_is_variable(toks, call_open):
            _refuse_wrapped_rewrite(toks, call_open, text, wrapper, toks[enclosing].value)
        if kind == "select" and _source_is_variable(toks, call_open):
            _refuse_if_stored_by_select_into(toks, call_open, text)
        return None
    rhs = _assign_rhs(toks, start)
    if rhs is not None:
        head = rhs
        while head < len(toks) and _is_word(toks[head], "replace"):
            if head + 1 >= len(toks) or not (toks[head + 1].kind == PUNCT
                                             and toks[head + 1].value == "("):
                break
            head = _match_paren(toks, head + 1) + 1
        if head < len(toks) and toks[head].kind == PUNCT and toks[head].value == ";":
            target = toks[start]
            return target.value if target.kind == QUOTED_IDENT else target.value.lower()
        raise SqlBodyError(
            "the replace() at %s is assigned to %r, but the right-hand side is not a plain "
            "replace() chain: it continues with %r. This module cannot read that as a "
            "rewrite, and will not report the block as having none"
            % (_line_col(text, toks[call_open - 1].start), toks[start].value,
               toks[head].value if head < len(toks) else "the end of the block"))
    if before is not None and before.kind == WORD and before.value.lower() in ("then", "else"):
        # A CASE branch value. One walk out of an ELSE branch - or out of a
        # non-first WHEN/THEN branch - stops at the branch opener in front of
        # it and finds a branch value, not the assignment, so the hops in
        # _enclosing_write are what refuse every branch, not just the first.
        kind, outer = _enclosing_write(toks, start - 1, hop_parens=True)
        if kind == "assign":
            _refuse_branch_rewrite(toks, call_open, text, toks[outer].value)
        if kind == "select":
            _refuse_if_stored_by_select_into(toks, call_open, text)
    if _is_word(toks[start], "select"):
        _refuse_if_stored_by_select_into(toks, call_open, text)
    return None


def _nested(toks: Sequence[Token], index: int, calls: Sequence[Tuple[int, int]]) -> bool:
    """True when the call at `index` sits inside another replace() call's arguments."""
    for open_index, close_index in calls:
        if open_index < index < close_index:
            return True
    return False


def _plain_variable(toks: Sequence[Token], span: Tuple[int, int]) -> bool:
    """True when toks[span] is one variable and nothing else."""
    if span[1] - span[0] != 1:
        return False
    token = toks[span[0]]
    return token.kind == QUOTED_IDENT or (token.kind == WORD
                                          and token.value.lower() not in _NOT_VARIABLES)


def _replace_chain(toks: Sequence[Token], span: Tuple[int, int]) -> bool:
    """True when toks[span] is exactly one replace() call, with nothing after it."""
    return (span[1] - span[0] >= 2 and _is_word(toks[span[0]], "replace")
            and toks[span[0] + 1].kind == PUNCT and toks[span[0] + 1].value == "("
            and _match_paren(toks, span[0] + 1) == span[1] - 1)


def _pairs_in_call(expr: "_Expression", toks: Sequence[Token],
                   open_index: int, text: str = "", var: str = "") -> List[Pair]:
    """Pairs from one replace() call, and from any replace() nested as its first argument.

    The first argument is the body being rewritten, so it must read as one: a
    plain variable, or a plain replace() chain rooted at one. Anything else -
    a CASE, an upper(), a concatenation - transforms the body before this call
    rewrites it, and emitting this call's pair alone hands every caller a digest
    computed from an incomplete pair list, reported as if it were complete.
    """
    args = _split_arguments(toks, open_index)
    if len(args) != 3:
        raise SqlBodyError("replace() takes three arguments, found %d (offset %d)"
                           % (len(args), toks[open_index].start))
    pairs: List[Pair] = []
    # A chain `replace(replace(body, a, b), c, d)` is two rewrites, in that order.
    first = args[0]
    if _replace_chain(toks, first):
        pairs.extend(_pairs_in_call(expr, toks, first[0] + 1, text, var))
    elif not _plain_variable(toks, first):
        raise SqlBodyError(
            "the replace() at %s has a first argument this module cannot read as "
            "the body it rewrites: it is not a plain variable or a plain "
            "replace() chain of one, so the pairs from this call would be "
            "incomplete; write it as a plain %r statement or pin the result yourself"
            % (_line_col(text, toks[open_index - 1].start) if text
               else "offset %d" % toks[open_index].start,
               "%s := replace(%s, ...)" % (var, var) if var else "v_src := replace(v_src, ...)"))
    anchor = expr.value(*args[1])
    replacement = expr.value(*args[2])
    pairs.append(Pair(anchor, replacement,
                      (toks[args[1][0]].start, toks[args[2][1] - 1].end),
                      toks[open_index].start))
    return pairs


def replace_pairs(do_block: str) -> List[Pair]:
    """[(anchor, replacement, span)] in file order, one Pair per rewrite.

    A pair comes from one call, never from pairing marker occurrences by position: the
    anchors and the replacements are read as arguments, so an anchor that a replacement
    reintroduces is still only the anchor of its own call, and a $n$ that a comment
    mentions is inside the comment and never becomes an argument at all.
    """
    toks = tokens(do_block)
    expr = _Expression(toks)
    calls = _calls(toks, "replace")
    pairs: List[Pair] = []
    for open_index, _ in calls:
        if _nested(toks, open_index, calls):
            continue
        target = _rewrite_target(toks, open_index, do_block)
        if target is None:
            continue
        pairs.extend(_pairs_in_call(expr, toks, open_index, do_block, target))
    return pairs


def assert_anchors(do_block: str, strict: bool = False) -> List[Anchor]:
    """[(anchor, span)] for ASSERT position(<anchor> IN <body>), kept out of the pairs.

    They use the same tags as the replacements and mean something else: an assert states
    that a fragment is present, and reading it as a pair turns a check into an edit.

    An ASSERT over a computed expression - `position(chr(10) IN v_def)`, or a variable
    filled by a SELECT - states no fixed fragment, so it is not an anchor and is skipped.
    strict=True refuses it instead, which is what a caller wants when a missing anchor
    would change an answer rather than a count.
    """
    toks = tokens(do_block)
    expr = _Expression(toks)
    out: List[Anchor] = []
    for open_index, _ in _calls(toks, "position"):
        args = _split_arguments(toks, open_index)
        if len(args) != 1:
            continue
        inner = args[0]
        in_index = None
        for i in range(inner[0], inner[1]):
            if _is_word(toks[i], "in"):
                in_index = i
                break
        if in_index is None or in_index == inner[0]:
            continue
        try:
            anchor = expr.value(inner[0], in_index)
        except SqlBodyError:
            if strict:
                raise
            continue
        out.append(Anchor(anchor, (toks[inner[0]].start, toks[in_index - 1].end),
                          toks[open_index].start))
    return out


# --------------------------------------------------------------------------------------
# apply and replay
# --------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Stage:
    """One step of a replay: what it did, and the body's digest and length after it."""

    step: int
    kind: str
    detail: str
    md5: Optional[str]
    length: Optional[int]
    occurrences: int = 0

    def line(self) -> str:
        if self.md5 is None:
            return "%2d  %-8s %-52s %s" % (self.step, self.kind, self.detail, "no body")
        return "%2d  %-8s %-52s %s / %d" % (self.step, self.kind, self.detail,
                                            self.md5, self.length)


@dataclass
class Replay:
    """What a file, or a chain of files, does to one function's body, stage by stage."""

    name: str
    stages: List[Stage] = field(default_factory=list)
    skipped: List[str] = field(default_factory=list)

    @property
    def final(self) -> Optional[Stage]:
        for stage in reversed(self.stages):
            if stage.md5 is not None:
                return stage
        return None

    def report(self) -> str:
        lines = ["%s: %d stage(s)" % (self.name, len(self.stages))]
        lines.extend(stage.line() for stage in self.stages)
        for note in self.skipped:
            lines.append("skipped: %s" % note)
        final = self.final
        if final is not None:
            lines.append("leaves installed: %s / %d" % (final.md5, final.length))
        return "\n".join(lines)


def apply(body: str, pairs: Iterable[Pair]) -> str:
    """The body after every pair, in order, or a refusal naming the anchor that is gone.

    Matching is on the current body at each step, and the body is re-scanned after each
    replacement, because a replacement can reintroduce an anchor. Every occurrence of an
    anchor is replaced in one step, which is what Postgres replace() does - a rewrite that
    quietly changed only the first of two would disagree with the migration that ran.
    """
    return _apply_stages(body, pairs)[1]


def _apply_stages(body: str, pairs: Iterable[Pair]) -> Tuple[List[Stage], str]:
    current = body
    stages: List[Stage] = [Stage(0, "start", "body as given", md5_of(current),
                                 len(current))]
    for index, pair in enumerate(pairs, 1):
        if pair.anchor not in current:
            raise SqlBodyError(
                "anchor %d is not in the body (first 60 characters: %r)"
                % (index, pair.anchor[:60]))
        occurrences = current.count(pair.anchor)
        current = current.replace(pair.anchor, pair.replacement)
        stages.append(Stage(index, "replace",
                            "anchor %d chars -> %d chars, %d occurrence(s)"
                            % (len(pair.anchor), len(pair.replacement), occurrences),
                            md5_of(current), len(current), occurrences))
    return stages, current


def _function_literals(do_block: str) -> List[str]:
    """Every literal in the block that NAMES a function for the database.

    Two contexts count, and only two: the argument of to_regprocedure(...) / to_regproc(...),
    and a literal cast to ::regprocedure. Everything else - an anchor in a replace() pair, a
    message, a value assigned to v_old - mentions a function without naming one for the
    catalog, and reading those as targets invented an install of `round` in 1423 from the
    anchor 'round(v_shelf + v_store)::int'.
    """
    toks = tokens(do_block)
    out: List[str] = []
    for index, token in enumerate(toks):
        if token.kind != STRING_TOKEN:
            continue
        if (index >= 2 and toks[index - 1].kind == PUNCT and toks[index - 1].value == "("
                and toks[index - 2].kind == WORD
                and toks[index - 2].value.lower() in ("to_regprocedure", "to_regproc")):
            out.append(token.value)
        elif (index + 2 < len(toks)
                and toks[index + 1].kind == PUNCT and toks[index + 1].value == "::"
                and toks[index + 2].kind == WORD
                and toks[index + 2].value.lower() == "regprocedure"):
            out.append(token.value)
    return out


def _function_named_by(do_block: str) -> Optional[str]:
    """The function a DO block operates on, from a literal that NAMES one.

    Only a literal the database resolves to a function counts: the argument of
    to_regprocedure(...) / to_regproc(...), or a literal cast to ::regprocedure. A string that
    merely contains a call - the anchor of a replace() pair, a value assigned to v_old, a
    message - mentions a function, it does not install one.

    Before this rule, the first such string in the block won: 1423's block for
    products_stock_accounting carries the anchor 'round(v_shelf + v_store)::int' before its
    to_regprocedure call, and the sweep reported an install of a function named `round`. The
    install that block really performs was reported as well, which is why the count looked
    plausible: one real, one invented.
    """
    toks = tokens(do_block)
    for index, token in enumerate(toks):
        if token.kind != STRING_TOKEN:
            continue
        named = False
        if (index >= 2 and toks[index - 1].kind == PUNCT and toks[index - 1].value == "("
                and toks[index - 2].kind == WORD
                and toks[index - 2].value.lower() in ("to_regprocedure", "to_regproc")):
            named = True
        if (not named and index + 2 < len(toks)
                and toks[index + 1].kind == PUNCT and toks[index + 1].value == "::"
                and toks[index + 2].kind == WORD
                and toks[index + 2].value.lower() == "regprocedure"):
            named = True
        if not named:
            continue
        match = re.match(r"\s*(?:public\.)?([A-Za-z_][A-Za-z0-9_]*)\s*\(", token.value)
        if match:
            return match.group(1).lower()
    return None


def _events(text: str) -> List[Tuple[int, str, object]]:
    """(offset, kind, payload) for everything in a file that touches a function, in order.

    kind is 'create', 'drop' or 'do'. Order is the file's own order, which matters: a file
    that installs a body and then rewrites it in a later DO block leaves the rewrite.
    """
    events: List[Tuple[int, str, object]] = []
    for definition in _definitions(text):
        events.append((definition.offset, definition.kind, definition))
    toks = tokens(text)
    for index, token in enumerate(toks):
        if token.kind != LITERAL or index == 0:
            continue
        if _is_word(toks[index - 1], "do"):
            events.append((token.start, "do", token.region))
    events.sort(key=lambda event: event[0])
    return events


def _block_install(block: str):
    """(kind, targets, mechanism) for one DO block, by the same tests installs() uses.

    A block reaches this module as text; whether it INSTALLS a body is a separate question from
    whether it carries a pair this module can apply, and conflating the two is how a composed
    install went missing.
    """
    code = _code_only(block)
    if _is_surgery(block, code):
        return 'surgery', do_block_targets(block), 'pg_get_functiondef rewritten in a DO block'
    if _is_execute_install(block, code):
        return 'execute', do_block_targets(block), 'body built and EXECUTEd in a DO block'
    return None, (), ''


def _replay_into(result: "Replay", text: str, bare: str, current: Optional[str],
                 label: str) -> Optional[str]:
    """Apply one file's operations to `current`, appending stages to `result`."""
    prefix = label + ": " if label else ""
    for offset, kind, payload in _events(text):
        if kind in ("create", "drop"):
            definition = payload
            if definition.name != bare:
                continue
            step = len(result.stages)
            if kind == "create" and definition.body is not None:
                current = definition.body.text
                result.stages.append(Stage(
                    step, "create", "%sCREATE FUNCTION, tag %s" % (prefix, definition.body.tag),
                    definition.body.md5, definition.body.length))
            else:
                current = None
                result.stages.append(Stage(step, "drop", "%sDROP FUNCTION" % prefix,
                                           None, None))
            continue
        block = payload.content or ""
        pairs = replace_pairs(block)
        if not pairs:
            # A BLOCK THAT INSTALLS THE BODY WITH NO PAIR IS NOT A NO-OP. 1363 composes a
            # CREATE ... FUNCTION and EXECUTEs it, so replace_pairs finds nothing; the old
            # `continue` left `current` at the body from before 1363 and every later file
            # replayed against it - 1366's three pairs for cashier_sync_push then rewrote a body
            # that was one migration stale, and nothing said so. A pair that does not fit is
            # loud (_apply_stages raises); a file that offers no pair must not be silent.
            _kind, _targets, _mechanism = _block_install(block)
            # NAMING A FUNCTION IS NOT INSTALLING IT. 1246's block at 6821 reads
            # to_regprocedure('public._pos_void_core(...)') to ASSERT a digest and installs nothing,
            # so the test is the classifier's own - a surgery or an EXECUTE install - and not
            # whether the function's name appears in the block.
            #
            # AND AN EMPTY TARGET LIST IS NOT "NOT THIS FUNCTION". do_block_targets returns () when it
            # cannot read the name - a format()-built one, a variable filled by a SELECT - and its own
            # docstring says the callers treat that as "this may be anything". Reading () as "not this
            # function" resolved that contradiction in the silent direction: a block the classifier
            # called an install, with no name to point at, fell through to the continue below and left
            # the previous body in place. That is 1363's defect one shape over, inside the guard written
            # to remove it. So an unattributable install refuses too, and says which of the two it is.
            if _kind and (not _targets or bare in _targets):
                if _targets:
                    detail = "%sblock at offset %d (%s) installs %s by %s" % (
                        prefix, payload.start, payload.tag, bare,
                        _mechanism or "a form this module cannot name")
                else:
                    detail = ("%sblock at offset %d (%s) is an install by %s and I cannot even name "
                              "the function it installs, so whether it touches %s is unknown" % (
                                  prefix, payload.start, payload.tag,
                                  _mechanism or "a form this module cannot name", bare))
                raise SqlBodyError(
                    "%s, and it offers no replace pair this module can read, so the body after this "
                    "file is not known and no later file may be replayed against it" % detail)
            continue
        owner = _function_named_by(block)
        if owner != bare:
            result.skipped.append("%sblock at offset %d (%s) rewrites %s"
                                  % (prefix, payload.start, payload.tag,
                                     owner or "an object this module cannot name"))
            continue
        if current is None:
            raise SqlBodyError(
                "%s is rewritten by a block at offset %d before this file installs it; "
                "pass the body it starts from as start=" % (bare, payload.start))
        stages, current = _apply_stages(current, pairs)
        for stage in stages[1:]:
            result.stages.append(Stage(len(result.stages), stage.kind,
                                       prefix + stage.detail, stage.md5, stage.length,
                                       stage.occurrences))
    return current


def replay(text: str, name: str, start: Optional[str] = None, label: str = "") -> Replay:
    """Replay one file's operations on `name`'s body and report the digest at each stage.

    The starting body is either this file's own CREATE FUNCTION for the name, or `start`
    (the text of a body, usually installed_body() of an earlier migration). A DO block
    that carries pairs but names no function is listed as skipped rather than silently
    dropped.
    """
    bare = name.split(".")[-1].lower()
    result = Replay(bare)
    if start is not None:
        result.stages.append(Stage(0, "start", "body passed in", md5_of(start), len(start)))
    _replay_into(result, text, bare, start, label=label)
    if not result.stages:
        raise SqlBodyError("nothing in this file creates, drops or rewrites %s" % bare)
    return result


def replay_chain(paths: Sequence[str], name: str) -> Replay:
    """Replay several files in order, carrying the body forward.

    This is the question the chain asks - what body does this file leave installed - and a
    single file cannot answer it: 1246 applies to the body 1245 composes, which applies to
    the body 985 installs. Each stage names its file, so a wrong middle step reads as a
    wrong middle step instead of only a wrong answer at the end.
    """
    import os

    bare = name.split(".")[-1].lower()
    result = Replay(bare)
    current: Optional[str] = None
    for path in paths:
        current = _replay_into(result, read_text(path), bare, current,
                               label=os.path.basename(path))
    if not result.stages:
        raise SqlBodyError("nothing in these files creates, drops or rewrites %s" % bare)
    return result


# --------------------------------------------------------------------------------------
# files and the command line
# --------------------------------------------------------------------------------------

# --------------------------------------------------------------------------------------
# installs
# --------------------------------------------------------------------------------------
#
# A body reaches the tree four ways, and only the first two leave their text in a file:
#
#   create   CREATE [OR REPLACE] FUNCTION ... AS $tag$ ... $tag$   - the text is in the file
#   drop     DROP FUNCTION ...                                      - no body afterwards
#   surgery  a DO block that reads pg_get_functiondef, rewrites it and EXECUTEs the result
#   execute  a DO block that EXECUTEs text containing CREATE ... FUNCTION
#
# The last two install a body no file text contains. WHICH function they touch is a different
# question from WHETHER they install, and both answers have to be stated. An install whose
# target cannot be named is not "not an install": it is an install this module cannot
# attribute, and a reader that drops it silently reports the last literal body it saw and
# calls that resolved. That is the defect this section exists to close - 1248:172 patches
# _pos_stock_apply_internal and 1384:904 patches merchant_cancel_order_after_arrival, and
# both went unseen because the old detector only read a to_regprocedure() argument.

INSTALL_KINDS = ("create", "drop", "surgery", "execute")

_CREATE_FN_VERB = re.compile(r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\b", re.I)
# The lookahead is load-bearing: `FUNCTION public.%I()` would otherwise match with the schema
# taken as the name ("public"), and a target list that names the schema is worse than none - it
# says the install is attributed when it is not.
_CREATE_FN = re.compile(
    r"CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(?:public\.)?([A-Za-z_][A-Za-z0-9_]*)(?![.\w%])",
    re.I)
# A schema-qualified signature whose arguments are types only: no quotes, no calls.
_SIGNATURE_ARG = re.compile(
    r"^\s*public\.([A-Za-z_][A-Za-z0-9_]*)\s*\(\s*(?:[A-Za-z_][A-Za-z0-9_\[\] ]*(?:,\s*)?)*\)\s*$")
_SIGNATURE = re.compile(r"^\s*(?:public\.)?([A-Za-z_][A-Za-z0-9_]*)\s*\(", re.I)
_PRONAME_EQ = re.compile(r"\bproname\s*=\s*'([A-Za-z_][A-Za-z0-9_]*)'", re.I)
_PRONAME_VAR = re.compile(r"\bproname\s*=\s*([A-Za-z_][A-Za-z0-9_]*)", re.I)
_ARRAY_LITERAL = re.compile(r"ARRAY\s*\[([^\]]*)\]", re.I | re.S)
_FOREACH = re.compile(r"\bFOREACH\s+([A-Za-z_][A-Za-z0-9_]*)\s+IN\s+ARRAY\s+([A-Za-z_][A-Za-z0-9_]*|ARRAY\s*\[)", re.I)
_STRING_IN = re.compile(r"'((?:[^']|'')*)'")


@dataclass(frozen=True)
class Install:
    """One install or rewrite of a function body, and whether its text is in the file.

    `targets` is empty when the block installs a body this module cannot attribute to a
    function. That is a finding, not a miss: every caller has to decide what to do with an
    install it cannot name, and the only answer that stays honest is to refuse.
    """

    offset: int
    kind: str
    targets: Tuple[str, ...]
    mechanism: str
    body_text: Optional[str] = None

    @property
    def visible(self) -> bool:
        """The body's text is in the file, so a reader can cite it."""
        return self.kind in ("create", "drop")

    @property
    def unattributable(self) -> bool:
        return not self.targets


def _literals(block: str) -> List[str]:
    """Every string and dollar literal in a block, decoded, in file order."""
    out = []
    for region in lex(block):
        if region.kind == DOLLAR:
            out.append(region.content or "")
        elif region.kind == STRING:
            out.append(unquote_string(region.text))
    return out


def _code_only(block: str) -> str:
    """The block with comments and literals blanked, so a regex sees statements and not prose."""
    out = []
    for region in lex(block):
        if region.kind in (LINE_COMMENT, BLOCK_COMMENT, STRING, DOLLAR):
            out.append(" " * (region.end - region.start))
        else:
            out.append(region.text)
    return "".join(out)


def _no_comments(block: str) -> str:
    """The block with comments blanked and literals kept.

    Names are read from here: a comment that quotes SQL must not become a target, and a name
    inside a literal - the only place `proname = 'f'` and `ARRAY['f','g']` keep it - must.
    """
    out = []
    for region in lex(block):
        if region.kind in (LINE_COMMENT, BLOCK_COMMENT):
            out.append(" " * (region.end - region.start))
        else:
            out.append(region.text)
    return "".join(out)


_BODY_INDEX: Dict[str, Tuple[Tuple[str, str], ...]] = {}


def _body_index(text: str) -> Tuple[Tuple[str, str], ...]:
    """(name, body) for every function this file installs, cached by the text's digest.

    The fixed point below re-reads every file once per hop, and re-parsing 551 migrations for each
    hop is most of a resolver run. The digest is over the same bytes the parser read, so a cache
    hit cannot go stale within a run.
    """
    key = md5_of(text)
    hit = _BODY_INDEX.get(key)
    if hit is None:
        hit = tuple((d.name, d.body.text) for d in _definitions(text)
                    if d.kind == "create" and d.body is not None)
        _BODY_INDEX[key] = hit
    return hit


def helper_installers(text: str, known: frozenset = frozenset()) -> Tuple[str, ...]:
    """Names of functions in a file whose body installs a body itself, directly or by calling one
    that does.

    652 defines pg_temp.p652_fn and then calls it ten times from one DO block: the block has no
    pg_get_functiondef and no EXECUTE of its own, so a classifier that reads only the block sees a
    block that does nothing and reports the body from before 652. 655, 665 and 1388 do the same.

    A body installs when it EXECUTEs FUNCTION DDL - pg_get_functiondef output or a CREATE ...
    FUNCTION statement - and NOT when it merely EXECUTEs a GRANT or a REVOKE, which is why the
    verb is part of the test rather than EXECUTE alone. `known` carries the names already known to
    install, so a helper reached through another helper is still followed: 652's shape one hop out
    is a helper that only calls the helper.
    """
    direct = []
    bodies = _body_index(text)
    for name, body in bodies:
        upper = body.upper()
        if "EXECUTE" in upper and ("PG_GET_FUNCTIONDEF" in upper or _CREATE_FN_VERB.search(body)):
            direct.append(name)
    names = set(direct) | (set(known) & {name for name, _ in bodies})
    reachable = set(known) | names
    # Fixed point over calls: a function whose body calls an installer is an installer. The set
    # only grows and is bounded by the functions in the file, so this terminates.
    changed = True
    while changed:
        changed = False
        for name, body in bodies:
            if name in names:
                continue
            code = _no_comments(body)
            for installer in reachable:
                if re.search(r"\b(?:pg_temp\.)?%s\s*\(" % re.escape(installer), code, re.I):
                    names.add(name)
                    reachable.add(name)
                    changed = True
                    break
    return tuple(sorted(names))


def helper_call_targets(block: str, helpers: frozenset) -> Tuple[str, ...]:
    """The functions a block patches by calling an installer helper, read from the call's arguments.

    Only literals INSIDE the call's parentheses count. Reading every literal in the block instead
    picks up the guard's own pre-check - `position('648: ...' in pg_get_functiondef('public.
    has_permission(text,uuid,uuid)'::regprocedure))` - and reports has_permission as patched by a
    block that only checks it, which is a false refusal on a function that is fine.
    """
    if not helpers:
        return ()
    toks = tokens(block)
    names = set()
    for index, token in enumerate(toks):
        if token.kind != "word":
            continue
        bare = token.value.split(".")[-1].lower()
        if bare not in helpers:
            continue
        open_index = None
        for j in range(index + 1, min(index + 3, len(toks))):
            if toks[j].value == "(":
                open_index = j
                break
        if open_index is None:
            continue
        close_index = _match_paren(toks, open_index)
        if close_index is None:
            continue
        chunk = block[toks[open_index].end:toks[close_index].start]
        for value in _literals(chunk):
            # A SIGNATURE, not a call: 'public.f(uuid, text)' names a function; the replacement
            # text 'public.admin_has_permission(''ORDER_VIEW'', v_region)' mentions one it
            # merely calls, and taking that as a target refuses a function nobody patched.
            match = _SIGNATURE_ARG.match(value)
            if match:
                names.add(match.group(1).lower())
        for match in _CREATE_FN.finditer(chunk):
            names.add(match.group(1).lower())
        for match in _PRONAME_EQ.finditer(chunk):
            names.add(match.group(1).lower())
    return tuple(sorted(names))


def _calls_helper(block: str, helpers: frozenset) -> bool:
    if not helpers:
        return False
    code = _no_comments(block)
    for name in helpers:
        if re.search(r"\b(?:pg_temp\.)?%s\s*\(" % re.escape(name), code, re.I):
            return True
    return False


def _balanced_end(masked: str, opener: int) -> Optional[int]:
    """Index just past the bracket that closes the one at `opener`, or None."""
    closer = {"(": ")", "[": "]"}.get(masked[opener])
    if closer is None:
        return None
    depth = 0
    for i in range(opener, len(masked)):
        if masked[i] == masked[opener]:
            depth += 1
        elif masked[i] == closer:
            depth -= 1
            if depth == 0:
                return i + 1
    return None


def _values_span(masked: str, opener: int) -> Optional[Tuple[int, int]]:
    """A VALUES list has no bracket of its own: `VALUES (a), (b), (c)`.

    Its rows are siblings, so a span built from the first row's brackets covers one row and
    silently drops the rest - which is how five of 687's seven rewrite targets stopped being
    credited while the sweep went green. The span runs to the last row, following commas.
    """
    start = opener
    while True:
        end = _balanced_end(masked, opener)
        if end is None:
            return None
        k = end
        while k < len(masked) and masked[k] in " \t\r\n":
            k += 1
        if k < len(masked) and masked[k] == ",":
            k += 1
            while k < len(masked) and masked[k] in " \t\r\n":
                k += 1
            if k < len(masked) and masked[k] == "(":
                opener = k
                continue
        return (start, end)


def _signature_spans(block: str) -> List[Tuple[int, int]]:
    """Spans in which a signature-shaped string is a NAME rather than a mention.

    The constructs that qualify are the ones where the code asks for a function rather than
    talks about one:
      to_regprocedure('public.f(uuid)')          the catalog is asked to resolve it
      'public.f(uuid)'::regprocedure             the same, by cast
      VALUES ('public.f(uuid)', ...), (...)      a list of names a loop walks
      (SELECT 'public.f(uuid)' UNION ALL ...)    the same, as a derived table
      a signature held in a variable or row field and resolved later

    Nothing else. A signature-shaped string is also how a position() needle, an error message
    and a replace() argument are written - 1414 has all three in one block - so the question is
    where the string sits, never what it says.

    Brackets are matched on `_code_only`, where comments and literals are blanked to the same
    width: a list holds dollar-quoted bodies full of parentheses, and counting on the raw text
    ends the span inside one of them.
    """
    masked = _code_only(block)
    spans: List[Tuple[int, int]] = []

    for match in re.finditer(r"to_regprocedure\s*\(", masked, re.I):
        end = _balanced_end(masked, match.end() - 1)
        if end:
            spans.append((match.end() - 1, end))

    for match in re.finditer(r"\bVALUES\s*\(", masked, re.I):
        span = _values_span(masked, match.end() - 1)
        if span:
            spans.append(span)

    for match in re.finditer(r"\bARRAY\s*\[", masked, re.I):
        end = _balanced_end(masked, match.end() - 1)
        if end:
            spans.append((match.end() - 1, end))

    # A derived table of signatures, resolved later by the catalog: 687 and 1175 both build the
    # loop body this way, and its rows are sibling SELECTs rather than one bracketed list.
    if re.search(r"::\s*regprocedure|pg_get_functiondef\s*\(", masked, re.I):
        for match in re.finditer(r"\(\s*SELECT\b", masked, re.I):
            end = _balanced_end(masked, match.start())
            if end and re.search(r"\bUNION\s+ALL\b", masked[match.start():end], re.I):
                spans.append((match.start(), end))

    strings = [(region.start, region.end) for region in lex(block) if region.kind == STRING]

    # A signature held in a variable and handed to the catalog later. The assignment must be a
    # direct one: `v_sig constant text := '...'` or `v_sig := '...'`. An earlier version matched
    # `\bsig\b[^;]*?:=` and ran from a row-type declaration (`AS t(sig, anchor, ins)`) to the
    # next assignment anywhere below it, crediting whatever string happened to follow - a false
    # credit of exactly the kind the fix exists to remove.
    for match in re.finditer(
            r"(?:to_regprocedure|pg_get_functiondef)\s*\(\s*([A-Za-z_][A-Za-z0-9_]*)"
            r"|([A-Za-z_][A-Za-z0-9_]*)\s*::\s*regprocedure\b", masked, re.I):
        variable = match.group(1) or match.group(2)
        # The variable, then its declaration or its assignment - not "the variable, then the
        # next := anywhere below it", which ran from a row-type declaration to an unrelated
        # assignment and credited whatever string happened to follow.
        assignment = re.search(
            r"\b%s\s+(?:constant\s+)?(?:text\s+)?:=|\b%s\s*:="
            % (re.escape(variable), re.escape(variable)), masked, re.I)
        if assignment:
            held = [span for span in strings if span[0] >= assignment.end()]
            if held and held[0][0] - assignment.end() < 200:
                spans.append(held[0])

    # `'public.f(uuid)'::regprocedure`: the literal is blanked in `masked`, so the cast is found
    # there and the string it applies to is taken from the original text just before it. A cast on
    # a parenthesised expression takes the whole expression: `('public.wallet_' || 'adjust(...)')`
    # is one name built from two literals, and the span has to hold both for the split to be seen.
    for match in re.finditer(r"::\s*regprocedure\b", masked, re.I):
        operand = _operand_start(masked, match.start())
        before = [span for span in strings if span[1] <= match.start()]
        if before:
            start, end = before[-1]
            spans.append((min(start, operand), match.end()))
    return spans


_WORD = re.compile(r"[A-Za-z0-9_$]")


def _operand_start(masked: str, at: int) -> int:
    """The opening paren of the parenthesised expression immediately before `at`, or `at`.

    A cast on `(...)` applies to the whole expression, and the expression is where a name can be
    built from more than one literal.
    """
    k = at - 1
    while k >= 0 and masked[k] in " \t\r\n":
        k -= 1
    if k < 0 or masked[k] != ")":
        return at
    depth = 0
    j = k
    while j >= 0:
        if masked[j] == ")":
            depth += 1
        elif masked[j] == "(":
            depth -= 1
            if depth == 0:
                return j
        j -= 1
    return at


def _identifier_split(block: str, literals, index: int, span_start: int, span_end: int):
    """Why this signature literal's name is split across a ||, or None when it is not.

    `('public.wallet_' || 'adjust(uuid,numeric,text)')::regprocedure` credits `adjust`: the
    nearest literal before the cast reads as a bare name, and the identifier it belongs to is
    `wallet_adjust`. The split is the defect, not the concatenation - `('public.' || 'f(uuid)')`
    splits at the dot and the second literal really is the signature - so the test is whether the
    split falls inside an identifier: the literal continues the word the literal before it
    started, or it ends mid-word with more of the name built beside it.

    ONLY A NEIGHBOUR INSIDE THE SAME NAME EXPRESSION COUNTS. The first version took the nearest
    literal anywhere before it, and that refuses correct code: in 649 the literal before the
    signature is a RAISE message ending "...reconcile drift before patching", in 690 it is an md5
    constant, in 851 a drift message ending "...in the core" - and in each of them the || that
    appears between that literal and the signature belongs to another statement entirely. The
    signature literal itself is right. What trips the test is any earlier literal that happens to
    end in a word character, a || somewhere later in the block, and a signature that starts with
    one. Measured at this head by scanning all 563 migrations: unqualified, the neighbour test
    refuses exactly eleven files - 649, 690, 691, 692, 693, 744, 851, 1285, 1338, 1366, 1390; with
    the span condition, none. A name is built inside one expression, so the neighbour has to be
    inside the same span.
    """
    region = literals[index]
    try:
        value = unquote_string(region.text)
    except Exception:
        return None
    if not value:
        return None
    if index:
        previous = literals[index - 1]
        if previous.start >= span_start and "||" in block[previous.end:region.start]:
            try:
                before = unquote_string(previous.text)
            except Exception:
                before = ""
            if before and _WORD.match(before[-1]) and _WORD.match(value[0]):
                return "`%s` continues the identifier `%s` starts" % (value, before)
    if _WORD.match(value[-1]) and "||" in block[region.end:span_end]:
        return ("`%s` ends mid-identifier and the rest of the name is built beside it" % value)
    return None


def do_block_targets(block: str) -> Tuple[str, ...]:
    """The bare names a DO block installs or rewrites, or () when it cannot be told.

    Five shapes, all read statically:

      to_regprocedure('public.f(uuid)')            a signature argument
      WHERE p.proname = 'f'                        a predicate on the catalog
      FOREACH v IN ARRAY ARRAY['f','g'] ... proname = v
      EXECUTE 'CREATE OR REPLACE FUNCTION public.f ...'
      v_def := $x$CREATE OR REPLACE FUNCTION public.f ...$x$

    Anything else - a name built with format(), a variable filled by a SELECT, a name read
    from a table - comes back empty, which the callers treat as "this may be anything".
    """
    # The payload, not the wrapper. A block passed as `DO $m$ ... $m$;` is one dollar-quoted
    # string to the literal reader, so every shape below sees the wrapper's text and answers
    # whatever it happens to contain - and a case built from a regex-sliced block passes
    # whatever the parser does. Refusing says so instead of answering.
    stripped = block.strip()
    if re.match(r"^DO\s+\$[A-Za-z0-9_]*\$", stripped, re.I) and re.search(
            r"\$[A-Za-z0-9_]*\$\s*;?\s*$", stripped):
        raise SqlBodyError("do_block_targets takes the payload content of a DO block, not a "
                           "wrapped `DO $tag$ ... $tag$;`: a wrapped block is a single "
                           "dollar-quoted string here, so any target list it produced would be "
                           "an artefact of the wrapper")

    code = _no_comments(block)
    literals = _literals(block)
    names = set()

    # A signature is credited where the code asks for a function, not where the text happens
    # to spell one. The reader sees the literal's region, so the test is positional.
    spans = _signature_spans(block)
    literals = [region for region in lex(block) if region.kind == STRING]
    for index, region in enumerate(literals):
        enclosing = [(start, end) for start, end in spans
                     if start <= region.start and region.end <= end]
        if not enclosing:
            continue
        try:
            value = unquote_string(region.text)
        except Exception:
            continue
        match = _SIGNATURE.match(value)
        if not match:
            continue
        # A SIGNATURE BUILT WITH || IS NOT THE LITERAL BESIDE IT. Crediting the nearest literal
        # here names a function the block does not touch, and a wrong credit is the one direction
        # a rule whose contract is to refuse when it cannot tell must never take: an uncredited
        # install lands on the blind list and is read, a wrongly credited one looks covered.
        split = _identifier_split(block, literals, index,
                                  min(start for start, _ in enclosing),
                                  max(end for _, end in enclosing))
        if split:
            raise SqlBodyError(
                "a signature in this block is built by concatenating literals and the split falls "
                "inside the identifier (%s), so the function it installs cannot be read; crediting "
                "the nearest literal would credit a function this block does not touch" % split)
        names.add(match.group(1).lower())

    for match in _CREATE_FN.finditer(block):
        names.add(match.group(1).lower())

    for match in _PRONAME_EQ.finditer(code):
        names.add(match.group(1).lower())

    # FOREACH v IN ARRAY <list> LOOP ... WHERE proname = v: the loop variable carries the names,
    # and the predicate only says which variable. The list is either an inline ARRAY['a','b'] or
    # a variable assigned one in the DECLARE block. 1171 patches five functions and 1235 two this
    # way; reading the predicate alone finds no name at all, which is how both went unseen.
    for loop in _FOREACH.finditer(code):
        loop_var, source = loop.group(1).lower(), loop.group(2)
        if not any(m.group(1).lower() == loop_var for m in _PRONAME_VAR.finditer(code)):
            continue
        if source.upper().startswith("ARRAY"):
            chunk = code[loop.start(2):]
            array = re.match(r"ARRAY\s*\[([^\]]*)\]", chunk, re.I | re.S)
            body = array.group(1) if array else ""
        else:
            assignment = re.search(r"\b%s\b[^;]*?ARRAY\s*\[([^\]]*)\]" % re.escape(source),
                                   code, re.I | re.S)
            body = assignment.group(1) if assignment else ""
        for literal in _STRING_IN.finditer(body):
            value = literal.group(1).strip()
            if re.match(r"^[A-Za-z_][A-Za-z0-9_]*$", value):
                names.add(value.lower())

    return tuple(sorted(names))


def _is_surgery(block: str, code: str) -> bool:
    """A block that rewrites a body out of pg_get_functiondef output and executes it.

    Reading pg_get_functiondef is not surgery: most uses are checks - an md5 against a pin,
    a position() that must be non-zero. A rewrite applies replace() to that text and EXECUTEs
    the result. Counting the checks as surgery is what refused _wallet_credit over a
    precondition at 1166:74 that only verifies the body it then replaces with a literal CREATE.
    """
    upper = code.upper()
    if "PG_GET_FUNCTIONDEF" not in upper or "EXECUTE" not in upper:
        return False
    if re.search(r"EXECUTE\s+REPLACE\s*\(", block, re.I):
        return True
    if "REGEXP_REPLACE(" in upper:
        return True
    try:
        if replace_pairs(block):
            return True
    except SqlBodyError:
        # A replace() this module cannot read is still a rewrite, and the honest reading of a
        # rewrite it cannot follow is that the body it produces is not in the file either.
        return True
    return False


def _is_execute_install(block: str, code: str) -> bool:
    """A block that EXECUTEs text containing CREATE ... FUNCTION. EXECUTE FUNCTION is a trigger.

    The verb is what makes it an install, not the name: `EXECUTE format('CREATE OR REPLACE
    FUNCTION public.%I() ...', 'f')` installs a body and the name arrives as a format argument.
    Reading only literals that already contain a name missed it and reported the previous body -
    which is the defect, one shape over from the pg_get_functiondef one.

    KNOWN LIMITATION, stated rather than papered over. The test is "the block EXECUTEs, and some
    literal in it carries the create verb", and that cannot tell an EXECUTEd create statement from
    a literal that is merely compared against a body's text - one predicate over from the 1246 near
    miss, where a block names a function to ASSERT a digest and installs nothing. Measured on
    2026-12-24: 21 blocks in the tree classify as EXECUTE installs, and no block is known to be a
    false positive, but nothing here proves there is none. Linking a literal to the EXECUTE that
    runs it needs the statement walk (as _values_span does), not a grep, so narrowing this is its
    own change. Until then the guard in _replay_into refuses an install it cannot name, which is
    the safe direction at the cost of refusing a chain a block could not affect.
    """
    if "EXECUTE" not in code.upper():
        return False
    literals = _literals(block)
    if any(_CREATE_FN_VERB.search(value) for value in literals):
        return True
    # 'CREATE ' || 'OR REPLACE FUNCTION public.f ...' is one statement and two literals.
    return bool(_CREATE_FN_VERB.search("".join(literals)))


def unclassified_blocks(text: str, helpers: frozenset = frozenset()) -> List[int]:
    """Offsets of DO blocks that touch EXECUTE or pg_get_functiondef and are not install events.

    This is the number that keeps an install count honest: it says how much of the tree the
    classifier looked at and did not classify. Most of these are GRANT, REVOKE and checks, and
    the point of printing the count is that "most" is not "all".
    """
    seen = {event.offset for event in installs(text, helpers=helpers)}
    out: List[int] = []
    toks = tokens(text)
    for index, token in enumerate(toks):
        if token.kind != LITERAL or index == 0:
            continue
        if not _is_word(toks[index - 1], "do"):
            continue
        upper = (token.value or "").upper()
        if ("EXECUTE" in upper or "PG_GET_FUNCTIONDEF" in upper) and token.start not in seen:
            out.append(token.start)
    return out


def installs(text: str, helpers: frozenset = frozenset()) -> List[Install]:
    """Every install or rewrite of a function body in a file, in the file's own order.

    Order is the file's, not the chain's: a file that installs a body and then rewrites it in
    a later DO block leaves the rewrite, and a reader that sorted these would lose that.
    """
    out: List[Install] = []
    for offset, kind, payload in _events(text):
        if kind in ("create", "drop"):
            name = payload.name
            body = payload.body.text if kind == "create" and payload.body is not None else None
            out.append(Install(offset, kind, (name,) if name else (),
                               "CREATE OR REPLACE" if kind == "create" else "DROP", body))
            continue
        block = payload.content or ""
        code = _code_only(block)
        if _is_surgery(block, code):
            out.append(Install(offset, "surgery", do_block_targets(block),
                               "pg_get_functiondef rewritten in a DO block"))
        elif _is_execute_install(block, code):
            out.append(Install(offset, "execute", do_block_targets(block),
                               "body built and EXECUTEd in a DO block"))
        elif _calls_helper(block, helpers):
            out.append(Install(offset, "surgery", helper_call_targets(block, helpers),
                               "calls a helper that rewrites pg_get_functiondef output"))
    return out


@dataclass
class Sweep:
    """What a directory of migrations turned out to contain, what was refused, and what it could
    not read.

    `blind` is the denominator's other half, counted per install rather than per file. A body that
    reaches the tree through pg_get_functiondef surgery or through EXECUTE inside a DO block has
    no text in any file, so it contributes nothing to the count of bodies and used to contribute
    nothing to any number here while the run exited 0. The unit matters: keyed on the file, a file
    that grew another unreadable install stayed green, and a file that gained one readable body
    dropped off the list while its unreadable installs stayed invisible. Keyed on the install, the
    first is a new entry and the second changes nothing.
    """

    files: int = 0
    bodies: int = 0
    blocks: int = 0
    pairs: int = 0
    anchors: int = 0
    refusals: List[Tuple[str, str]] = field(default_factory=list)
    blind: List[Tuple[str, str, str]] = field(default_factory=list)
    unclassified: int = 0

    def report(self) -> str:
        files = len({key.split(" | ")[0] for key, _, _ in self.blind})
        lines = ["sqlbody sweep: %d file(s) read, %d body/bodies, %d DO block(s), "
                 "%d replace pair(s), %d assert anchor(s), %d refusal(s), "
                 "%d install(s) with no file text in %d file(s), %d block(s) that touch EXECUTE "
                 "or pg_get_functiondef and are not installs this module recognises"
                 % (self.files, self.bodies, self.blocks, self.pairs, self.anchors,
                    len(self.refusals), len(self.blind), files, self.unclassified)]
        for key, where, why in self.blind:
            lines.append("  unseen: %s - %s, %s" % (key, where, why))
        return "\n".join(lines)


def blind_installs(path: str, text: str,
                   helpers: frozenset = frozenset()) -> List[Tuple[str, str, str]]:
    """[(key, where, why)] for every install in a file whose body no file text contains.

    The key is `file | kind | function | ordinal`, with `?` where the function cannot be named.
    A function name is an identity; a line number is not, because inserting a comment above a DO
    block moves every line below it and the ratchet would then fire on files whose installs did
    not change. Repeated installs of one function in one file are told apart by ordinal, and the
    line is carried beside the key so a reader can go and look.
    """
    out: List[Tuple[str, str, str]] = []
    seen = {}
    for event in installs(text, helpers=helpers):
        if event.visible:
            continue
        for target in (event.targets or ("?",)):
            ordinal = seen.get(target, 0) + 1
            seen[target] = ordinal
            key = "%s | %s | %s | %d" % (os.path.basename(path), event.kind, target, ordinal)
            out.append((key, "%s:%d" % (os.path.basename(path),
                                        text.count("\n", 0, event.offset) + 1),
                        event.mechanism))
    return out


def sweep(directory: str) -> Sweep:
    """Read every migration in `directory` and count what this module finds.

    The point is the denominator: a count of bodies with no count of installs whose body is not in
    any file says nothing about what this module could not read, and an unreadable install is the
    one outcome that must never be quiet. An empty directory is a failure, not a pass.
    """
    result = Sweep()
    paths = sorted(glob.glob("%s/*.sql" % directory.rstrip("/")))
    # A helper that installs bodies can be defined in one file and called from another, so the
    # set is read over the whole directory before any file is classified.
    helpers = frozenset()
    for _ in range(8):
        out = set()
        for path in paths:
            try:
                out |= set(helper_installers(read_text(path), helpers))
            except SqlBodyError:
                continue
        if frozenset(out) == helpers:
            break
        helpers = frozenset(out)
    for path in paths:
        result.files += 1
        try:
            text = read_text(path)
            result.bodies += sum(len(bodies) for bodies in function_bodies(text).values())
            result.blind.extend(blind_installs(path, text, helpers))
            result.unclassified += len(unclassified_blocks(text, helpers))
            toks = tokens(text)
            for index, token in enumerate(toks):
                if token.kind != LITERAL or index == 0:
                    continue
                if not _is_word(toks[index - 1], "do"):
                    continue
                result.blocks += 1
                result.pairs += len(replace_pairs(token.value))
                result.anchors += len(assert_anchors(token.value))
        except SqlBodyError as error:
            result.refusals.append((path, str(error)))
    return result


def read_text(path: str) -> str:
    """Read a file exactly: UTF-8, no newline translation, no BOM handling.

    The digest is over bytes, so a CRLF file must stay a CRLF string here.
    """
    with open(path, "rb") as handle:
        return handle.read().decode("utf-8")


def _main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="What Postgres stores as prosrc, and what a migration does to it.")
    sub = parser.add_subparsers(dest="command", required=True)

    body_cmd = sub.add_parser("body", help="the body a file installs for one function")
    body_cmd.add_argument("file")
    body_cmd.add_argument("function")

    pairs_cmd = sub.add_parser("pairs", help="the replace pairs in a file's DO blocks")
    pairs_cmd.add_argument("file")

    anchors_cmd = sub.add_parser("anchors", help="the ASSERT anchors in a file's DO blocks")
    anchors_cmd.add_argument("file")

    replay_cmd = sub.add_parser("replay", help="replay a file's operations on a body")
    replay_cmd.add_argument("file")
    replay_cmd.add_argument("function")
    replay_cmd.add_argument("--start", help="file whose installed body is the starting body")

    sweep_cmd = sub.add_parser("sweep", help="read every migration in a directory")
    sweep_cmd.add_argument("directory")
    sweep_cmd.add_argument("--baseline", default=os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "sqlbody_unseen_baseline.txt"),
        help="pinned list of files that cannot be parsed; the run fails when a new name appears")

    chain_cmd = sub.add_parser("chain", help="replay several files in order")
    chain_cmd.add_argument("files", nargs="+")
    chain_cmd.add_argument("--function", required=True)

    args = parser.parse_args(argv)

    if args.command == "body":
        body = installed_body(read_text(args.file), args.function)
        if body is None:
            print("%s: no installed body for %s" % (args.file, args.function))
            return 1
        print("%s: %s / %d (tag %s)" % (body.qualified, body.md5, body.length, body.tag))
        return 0

    if args.command == "pairs":
        count = 0
        for region in lex(read_text(args.file)):
            if region.kind != DOLLAR:
                continue
            for pair in replace_pairs(region.content or ""):
                count += 1
                print("pair %d: anchor %d chars -> %d chars, block %s"
                      % (count, len(pair.anchor), len(pair.replacement), region.tag))
        print("%d pair(s)" % count)
        return 0 if count else 1

    if args.command == "anchors":
        count = 0
        for region in lex(read_text(args.file)):
            if region.kind != DOLLAR:
                continue
            for anchor in assert_anchors(region.content or ""):
                count += 1
                print("anchor %d: %d chars, block %s"
                      % (count, len(anchor.anchor), region.tag))
        print("%d anchor(s)" % count)
        return 0

    if args.command == "sweep":
        result = sweep(args.directory)
        print(result.report())
        for path, message in result.refusals:
            print("refused: %s: %s" % (path, message))
        if not result.files:
            return 1
        # THE RATCHET, keyed on installs rather than files. Exit 0 at the pinned list. A new
        # install whose body no file text contains fails the run, and so does an entry that
        # disappeared: a file leaving the list is a change to what this sweep can read, and the
        # commit that changes it is the one that edits the baseline. Printing the improvement
        # and exiting 0 is what let a file gain one readable body, drop off the list, and keep
        # installing the body nobody can see.
        baseline = set()
        try:
            with open(args.baseline) as handle:
                baseline = {line.strip() for line in handle
                            if line.strip() and not line.startswith("#")}
        except OSError as error:
            print("sqlbody sweep: no baseline at %s (%s) - refusing to call an unbounded count a "
                  "pass" % (args.baseline, error))
            return 2
        unseen = {key for key, _, _ in result.blind}
        grown = sorted(unseen - baseline)
        gone = sorted(baseline - unseen)
        print("sqlbody sweep: installs with no file text %d, baseline %d, new %d, cleared %d"
              % (len(unseen), len(baseline), len(grown), len(gone)))
        for key in grown:
            print("  NEW UNSEEN: %s - an install whose body no file text contains, and not in the "
                  "baseline" % key)
        for key in gone:
            print("  CLEARED: %s - no longer unreadable or no longer here; tighten the baseline in "
                  "this commit" % key)
        if result.refusals or grown or gone:
            return 1
        return 0

    if args.command == "chain":
        print(replay_chain(args.files, args.function).report())
        return 0

    start = None
    if args.start:
        body = installed_body(read_text(args.start), args.function)
        if body is None:
            print("%s: no installed body for %s" % (args.start, args.function))
            return 1
        start = body.text
    print(replay(read_text(args.file), args.function, start=start,
                 label=os.path.basename(args.file)).report())
    return 0


if __name__ == "__main__":
    sys.exit(_main())
