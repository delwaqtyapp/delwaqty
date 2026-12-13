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
rewrites bodies that way, and replay() says so instead of pretending the file defines them.
And it does not know which body a database holds: every entry point takes the text it
works on, so the starting point of a replay is a body you pass in, not one it guesses.

Run it:
    python3 tool/sqlbody.py body   supabase/migrations/985_pos_credit_sale.sql _pos_void_core
    python3 tool/sqlbody.py pairs  supabase/migrations/1245_pos_void_core_stock_and_deferred.sql
    python3 tool/sqlbody.py replay supabase/migrations/1246_pos_void_restore_ledger.sql \
        _pos_void_core --start supabase/migrations/985_pos_credit_sale.sql
    python3 tool/sqlbody.py chain  supabase/migrations/985_pos_credit_sale.sql \
        supabase/migrations/1245_pos_void_core_stock_and_deferred.sql \
        supabase/migrations/1246_pos_void_restore_ledger.sql --function _pos_void_core
    python3 tool/sqlbody.py sweep  supabase/migrations

Fixtures: tool/test_sqlbody.py, ten groups, run by .github/workflows/sqlbody-fixtures.yml
on any pull request that touches supabase/migrations or this module.
"""

from __future__ import annotations

import argparse
import hashlib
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
        """NAME [type] := <expression>;  in the DECLARE section, by token span."""
        for i, token in enumerate(self.toks):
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
            elif token.kind == WORD:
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


def _statement_start(toks: Sequence[Token], index: int) -> int:
    """Index of the first token of the statement containing toks[index]."""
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
        i -= 1
    return i


def _rewrite_target(toks: Sequence[Token], call_open: int) -> Optional[str]:
    """The variable a replace() writes into, when the call is a rewrite and not a measure.

    1245 is why this exists. It rewrites the body twice and then measures the result twice
    with `length(replace(v_src, v_marker, ''))`. Those two calls are not rewrites: their
    result is a number, not a body. Pairing them as pairs - which "a pair comes from one
    call" invites - deletes the marker from the body on the way to a digest that then
    agrees with nothing.
    """
    start = _statement_start(toks, call_open)
    if not (toks[start].kind == WORD and start + 1 < len(toks)
            and toks[start + 1].kind == PUNCT and toks[start + 1].value == ":="):
        return None
    head = start + 2
    while head < len(toks) and _is_word(toks[head], "replace"):
        if head + 1 >= len(toks) or not (toks[head + 1].kind == PUNCT
                                         and toks[head + 1].value == "("):
            return None
        head = _match_paren(toks, head + 1) + 1
    if head < len(toks) and toks[head].kind == PUNCT and toks[head].value == ";":
        return toks[start].value.lower()
    return None


def _nested(toks: Sequence[Token], index: int, calls: Sequence[Tuple[int, int]]) -> bool:
    """True when the call at `index` sits inside another replace() call's arguments."""
    for open_index, close_index in calls:
        if open_index < index < close_index:
            return True
    return False


def _pairs_in_call(expr: "_Expression", toks: Sequence[Token],
                   open_index: int) -> List[Pair]:
    """Pairs from one replace() call, and from any replace() nested as its first argument."""
    args = _split_arguments(toks, open_index)
    if len(args) != 3:
        raise SqlBodyError("replace() takes three arguments, found %d (offset %d)"
                           % (len(args), toks[open_index].start))
    pairs: List[Pair] = []
    # A chain `replace(replace(body, a, b), c, d)` is two rewrites, in that order.
    first = args[0]
    if first[1] - first[0] >= 2 and _is_word(toks[first[0]], "replace") \
            and toks[first[0] + 1].kind == PUNCT and toks[first[0] + 1].value == "(":
        pairs.extend(_pairs_in_call(expr, toks, first[0] + 1))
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
        if _rewrite_target(toks, open_index) is None:
            continue
        pairs.extend(_pairs_in_call(expr, toks, open_index))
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
    """THE ONLY PLACE REWRITE PAIRS ARE APPLIED. resolve() calls this; it must not reimplement it.

    It is sequential by design: each pair is applied to the body the previous one produced and
    the result is re-scanned, because a replacement can reintroduce an anchor and a later anchor
    can depend on an earlier replacement. A pre-check that tests every anchor against the
    ORIGINAL body reads a chain of rewrites as "this block does not rewrite it" - measured on
    #1739, where the second of two chained replaces was dropped for exactly that reason. If a
    caller needs to know whether a block rewrites a given body, the test is the FIRST anchor;
    the rest is this function's business.
    """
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


def _function_named_by(do_block: str) -> Optional[str]:
    """The function a DO block operates on, from its to_regprocedure/regprocedure argument."""
    for region in lex(do_block):
        if region.kind != STRING:
            continue
        value = unquote_string(region.text)
        match = re.match(r"\s*(?:public\.)?([A-Za-z_][A-Za-z0-9_]*)\s*\(", value)
        if match:
            return match.group(1).lower()
    return None


def _signature_named_by(block: str) -> Tuple[Optional[str], Optional[int]]:
    """(name, argument count) a DO block names, from its quoted regprocedure string.

    `_function_named_by` answers the name question and is blind to the signature, which is
    enough for a function that has one form and wrong for one that has two: 907 rewrites
    merchant_stop_remittance(uuid,numeric,text,text,uuid) while the only literal CREATE in the
    tree installs the four-argument form, and a resolver that matched on the name alone
    returned the four-argument body for the five-argument question.
    """
    for region in lex(block):
        if region.kind != STRING:
            continue
        value = unquote_string(region.text)
        match = re.match(r"\s*(?:public\.)?([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)", value)
        if match:
            arguments = [part for part in match.group(2).split(",") if part.strip()]
            return match.group(1).lower(), len(arguments)
    return None, None


def _executes(text: str) -> bool:
    """True when a DO block runs an EXECUTE.

    A block with no readable replace() pair is not necessarily a block that does nothing:
    `EXECUTE v_fn || ...` rewrites a body through a value assembled at runtime, and there
    is no anchor argument to read. Treating "no pairs" as "no rewrite" is how a resolver
    certifies a body it has just been told may have changed.
    """
    toks = tokens(text)
    return any(token.kind == WORD and _is_word(token, "execute") for token in toks)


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


def replay(text: str, name: str, start: Optional[str] = None) -> Replay:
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
    _replay_into(result, text, bare, start, label="")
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
# the resolver: what the tree leaves installed, and by which mechanism
# --------------------------------------------------------------------------------------

@dataclass
class Provenance:
    """Where the winning statement is, and what kind of statement it was."""

    path: str
    line: str
    mechanism: str

    def __str__(self) -> str:
        return "%s at %s:%s" % (self.mechanism, self.path, self.line)


@dataclass
class Resolution:
    """The answer to "what body does this tree leave installed for one function".

    `proven` is False whenever something in the tree could have changed the body and this
    module cannot read it - a DO block that rewrites a function it computes at runtime. An
    unproven answer is still printed, because a reader needs to see what was found, but the
    exit status is a refusal and no caller may treat it as the body.
    """

    name: str
    directory: str
    files_examined: int = 0
    files_touching: int = 0
    events: int = 0
    creates: int = 0
    drops: int = 0
    rewrites: int = 0
    md5: Optional[str] = None
    length: Optional[int] = None
    provenance: Optional[Provenance] = None
    dropped: bool = False
    unattributable: List[Tuple[str, str]] = field(default_factory=list)
    unproven_reasons: List[str] = field(default_factory=list)
    skipped_files: List[str] = field(default_factory=list)
    notes: List[str] = field(default_factory=list)
    arity: Optional[int] = None
    arities: List[int] = field(default_factory=list)
    created_arities: List[int] = field(default_factory=list)

    @property
    def found(self) -> bool:
        return self.md5 is not None or self.dropped

    @property
    def proven(self) -> bool:
        return self.found and not self.unproven_reasons

    def report(self) -> str:
        lines = ["%s: %d file(s) examined, %d touch it, %d event(s) "
                 "(create %d, drop %d, rewrite %d)"
                 % (self.name, self.files_examined, self.files_touching, self.events,
                    self.creates, self.drops, self.rewrites)]
        if self.provenance is not None:
            lines.append("installed by: %s" % self.provenance)
        # The caveat goes on the same line as the value. A digest printed above its own
        # "unproven:" lines reads as an answer, and the only thing that stops a person
        # copying it is the word sitting where the number is.
        caveat = "  (UNPROVEN - see below)" if self.unproven_reasons else ""
        if self.dropped:
            lines.append("leaves installed: nothing - the last statement that touched it "
                         "drops it%s" % caveat)
        elif self.md5 is not None:
            lines.append("leaves installed: %s / %d%s" % (self.md5, self.length, caveat))
        else:
            lines.append("leaves installed: nothing - no file in this tree creates it%s"
                         % caveat)
        for path, line in self.unattributable:
            lines.append("cannot read: %s:%s rewrites a function it computes at runtime"
                         % (path, line))
        for reason in self.unproven_reasons:
            lines.append("unproven: %s" % reason)
        for note in self.notes:
            lines.append("note: %s" % note)
        for base in self.skipped_files:
            lines.append("skipped: %s does not match the chain's filename rule, so the "
                         "chain never applies it" % base)
        return "\n".join(lines)


def migration_paths(directory: str) -> Tuple[List[Tuple[str, str]], List[str]]:
    """([(basename, path)] in the order the chain applies them, [skipped names]).

    The order is `tool/apply_migration_chain.py`'s own: files matching
    `^(\d+)_[^/]*\.sql$` sorted by (number, name), and everything else skipped rather
    than applied. Copying that rule exactly is the whole point of this function - the
    chain is what installs bodies, so a resolver with its own idea of the order would
    answer a question about the chain with an answer about the alphabet. A file the
    chain skips is named in the answer, because a body that looks stale is explained by
    a skip and by nothing else.
    """
    import glob
    import os
    import re

    applied = []
    skipped = []
    for path in sorted(glob.glob("%s/*.sql" % directory.rstrip("/"))):
        base = os.path.basename(path)
        match = re.match(r"^(\d+)_[^/]*\.sql$", base)
        if match:
            applied.append((int(match.group(1)), base, path))
        else:
            skipped.append(base)
    if not applied:
        raise SqlBodyError("%s holds no .sql file the chain would apply; an empty chain is a "
                           "failure, not a pass" % directory)
    applied.sort(key=lambda row: (row[0], row[1]))
    for number in sorted({row[0] for row in applied}):
        sharing = [row[1] for row in applied if row[0] == number]
        if len(sharing) > 1:
            raise SqlBodyError(
                "%s share the number %d; which one the chain applies second is not something "
                "this module can decide" % (" and ".join(sharing), number))
    return [(base, path) for _, base, path in applied], skipped


def resolve(directory: str, name: str, arity: Optional[int] = None) -> Resolution:
    """Walk the tree in order and report the last body installed for `name`.

    This is the question every lane has been answering by hand: not "what does this file
    contain" but "what does the chain leave installed, and what put it there". The body is
    carried forward the same way `replay_chain` carries it, and the provenance names the
    winning statement so a wrong middle step reads as a wrong middle step.
    """
    bare = name.split(".")[-1].lower()
    result = Resolution(name=bare, directory=directory, arity=arity)
    paths, skipped = migration_paths(directory)
    result.files_examined = len(paths)
    result.skipped_files = skipped
    current: Optional[str] = None
    winner: Optional[Tuple[int, int]] = None
    dropped_at: Optional[Tuple[int, int]] = None
    unattributable_keys: List[Tuple[Tuple[int, int], str, str]] = []

    for index, (base, path) in enumerate(paths):
        text = read_text(path)
        relevant = []
        for offset, kind, payload in _events(text):
            if kind in ("create", "drop"):
                if payload.name != bare:
                    continue
                # A statement about another overload is not a statement about this function.
                # Without this, f(uuid,integer)'s DROP reads as f(uuid)'s drop and the
                # resolver reports a function gone that the tree still installs.
                if arity is not None and payload.arity >= 0 and payload.arity != arity:
                    continue
                if payload.arity >= 0:
                    result.arities.append(payload.arity)
                    if kind == "create" and payload.body is not None:
                        result.created_arities.append(payload.arity)
                relevant.append((offset, kind, payload))
            else:
                pairs = replace_pairs(payload.content or "")
                if not pairs:
                    # No readable rewrite. If the block still executes something, it may
                    # have changed a body through a value this module cannot read - that is
                    # a fact about the answer, not a block to drop.
                    if _executes(payload.content or ""):
                        owner, block_arity = _signature_named_by(payload.content or "")
                        if owner == bare:
                            relevant.append((offset, "opaque", payload, block_arity))
                        elif owner is None:
                            result.unattributable.append((path, _line_col(text, payload.start)))
                            unattributable_keys.append(((index, payload.start), path,
                                                        _line_col(text, payload.start)))
                    continue
                owner, block_arity = _signature_named_by(payload.content or "")
                if owner == bare:
                    if block_arity is not None:
                        result.arities.append(block_arity)
                    relevant.append((offset, "do", payload, block_arity))
                elif owner is None:
                    result.unattributable.append((path, _line_col(text, payload.start)))
                    unattributable_keys.append(((index, payload.start), path,
                                                _line_col(text, payload.start)))
        if not relevant:
            continue
        result.files_touching += 1
        result.events += len(relevant)

        for item in relevant:
            offset, kind, payload = item[0], item[1], item[2]
            key = (index, offset)
            where = _line_col(text, offset)
            if kind == "opaque":
                result.unproven_reasons.append(
                    "%s:%s executes a statement this module cannot read as a rewrite of %s, "
                    "so the body it leaves installed is unknown" % (path, where, bare))
                winner = key
                continue
            if kind == "create":
                if payload.body is None:
                    continue
                current = payload.body.text
                # A complete replacement is the one event that ends an earlier uncertainty:
                # whatever an unreadable block did to the previous body, that body is gone.
                del result.unproven_reasons[:]
                result.creates += 1
                result.dropped = False
                if dropped_at is not None:
                    result.provenance = Provenance(
                        path, where,
                        "CREATE FUNCTION after the DROP at %s:%s"
                        % (paths[dropped_at[0]][0], dropped_at[1]))
                else:
                    result.provenance = Provenance(path, where, "CREATE FUNCTION")
                dropped_at = None
                winner = key
            elif kind == "drop":
                current = None
                result.drops += 1
                result.dropped = True
                result.provenance = Provenance(path, where, "DROP FUNCTION")
                dropped_at = key
                winner = key
            else:
                pairs = replace_pairs(payload.content or "")
                if current is None:
                    result.rewrites += 1
                    result.unproven_reasons.append(
                        "%s:%s rewrites it before any file in this tree installs a body "
                        "for it" % (path, where))
                    winner = key
                    continue
                # A block can name a function it does not rewrite - a to_regprocedure
                # guard, a grant, a pin - and attributing those would install a body the
                # chain never installs. The test is the FIRST anchor, because that is the
                # one a rewrite of this body has to match. The rest are applied in order to
                # the body the earlier ones produce: a later pair whose anchor only exists
                # after the first ran is a chain, not a mismatch, and testing every anchor
                # against the original body reads a chain as "does not rewrite it".
                # The application below is apply(), which is the only place pairs are
                # applied - see the note on _apply_stages. Do not add a second copy of the
                # loop here: two implementations of the same rewrite is how the chain case
                # went wrong in the first place.
                if pairs[0].anchor not in current:
                    result.notes.append(
                        "%s:%s names it but its first anchor is not in the body, so it does "
                        "not rewrite it" % (path, where))
                    continue
                try:
                    rewritten = apply(current, pairs)
                except SqlBodyError as exc:
                    result.unproven_reasons.append(
                        "%s:%s rewrites it but a later anchor does not match the body the "
                        "earlier ones produce: %s" % (path, where, exc))
                    winner = key
                    continue
                result.rewrites += 1
                current = rewritten
                result.dropped = False
                result.provenance = Provenance(
                    path, where, "anchor rewrite in a DO block")
                winner = key

    result.arities = sorted(set(result.arities))

    # THE ARITY GATE. A name with more than one signature cannot be answered without being told
    # which one: the two bodies are different functions, and returning either one silently is the
    # failure mode this gate exists to remove.
    if arity is None and len(result.arities) > 1:
        result.unproven_reasons.append(
            "this tree carries %d signature(s) for %s - %s - so the answer depends on which one "
            "is meant; pass arity=N. It refuses rather than picking one, because a resolver that "
            "answers confidently and wrongly is worse than one that declines"
            % (len(result.arities), bare, ", ".join(str(a) for a in result.arities)))
        result.md5 = None
        result.length = None
        return result
    if arity is not None and result.arities and arity not in result.arities:
        result.unproven_reasons.append(
            "no statement in this tree names %s with %d argument(s); the arities present are %s"
            % (bare, arity, ", ".join(str(a) for a in result.arities)))
        result.md5 = None
        result.length = None
        return result

    # A REQUESTED ARITY THAT NO CREATE INSTALLS IS A REFUSAL, NOT AN ANSWER. 907 builds the
    # five-argument body by replacing the signature string inside pg_get_functiondef's output, so
    # the tree contains a literal CREATE for the four-argument form only. Printing that body under
    # a request for the five-argument one is the confident-and-wrong answer this gate exists to
    # prevent, so the digest is withheld and the reason names the file that reshapes it.
    if arity is not None and result.provenance is not None \
            and result.provenance.mechanism.startswith("CREATE FUNCTION") \
            and result.created_arities and arity not in result.created_arities:
        result.unproven_reasons.append(
            "no CREATE in this tree installs %s with %d argument(s); the bodies it installs have %s. "
            "The %d-argument body is produced by a rewrite that changes the signature, which this "
            "module does not follow - read the rewriting file and the applied database's "
            "pg_get_functiondef instead"
            % (bare, arity, ", ".join(str(a) for a in result.created_arities), arity))
        result.md5 = None
        result.length = None
        return result

    if current is not None:
        result.md5 = md5_of(current)
        result.length = len(current)

    # An unattributable rewrite only matters if it comes after the winning statement: a
    # later CREATE overwrites whatever an earlier unreadable block did.
    for key, path, line in unattributable_keys:
        if winner is None or key > winner:
            result.unproven_reasons.append(
                "%s:%s comes after the winning statement and rewrites a function it "
                "computes at runtime, so this tree cannot be read as proof of the body "
                "above" % (path, line))

    return result


# --------------------------------------------------------------------------------------
# files and the command line
# --------------------------------------------------------------------------------------

@dataclass
class Sweep:
    """What a directory of migrations turned out to contain, and what was refused."""

    files: int = 0
    bodies: int = 0
    blocks: int = 0
    pairs: int = 0
    anchors: int = 0
    refusals: List[Tuple[str, str]] = field(default_factory=list)

    def report(self) -> str:
        return ("sqlbody sweep: %d file(s) read, %d body/bodies, %d DO block(s), "
                "%d replace pair(s), %d assert anchor(s), %d refusal(s)"
                % (self.files, self.bodies, self.blocks, self.pairs, self.anchors,
                   len(self.refusals)))


def sweep(directory: str) -> Sweep:
    """Read every migration in `directory` and count what this module finds.

    The point is the denominator: a count of bodies with no count of files examined says
    nothing about the files this module refused, and a refusal is the one outcome that
    must never be quiet. An empty directory is a failure, not a pass.
    """
    import glob

    result = Sweep()
    for path in sorted(glob.glob("%s/*.sql" % directory.rstrip("/"))):
        result.files += 1
        try:
            text = read_text(path)
            result.bodies += sum(len(bodies) for bodies in function_bodies(text).values())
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

    chain_cmd = sub.add_parser("chain", help="replay several files in order")
    chain_cmd.add_argument("files", nargs="+")
    chain_cmd.add_argument("--function", required=True)

    resolve_cmd = sub.add_parser(
        "resolve", help="the body the tree leaves installed for one function, and what "
                        "put it there")
    resolve_cmd.add_argument("directory")
    resolve_cmd.add_argument("function")
    resolve_cmd.add_argument("--arity", type=int, default=None,
                             help="which overload, when the tree carries more than one")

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
        return 0 if result.files and not result.refusals else 1

    if args.command == "chain":
        print(replay_chain(args.files, args.function).report())
        return 0

    if args.command == "resolve":
        resolution = resolve(args.directory, args.function, arity=args.arity)
        print(resolution.report())
        if not resolution.found and not resolution.unproven_reasons:
            return 1
        return 0 if resolution.proven else 2

    start = None
    if args.start:
        body = installed_body(read_text(args.start), args.function)
        if body is None:
            print("%s: no installed body for %s" % (args.start, args.function))
            return 1
        start = body.text
    print(replay(read_text(args.file), args.function, start=start).report())
    return 0


if __name__ == "__main__":
    sys.exit(_main())
