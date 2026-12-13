#!/usr/bin/env python3
r"""Fail on invisible Unicode characters in user-facing strings.

Characters: U+200B ZWSP, U+200E LRM, U+200F RLM, U+202A-202E bidi controls,
U+2066-2069 isolates, U+FEFF BOM. Scans .arb values and .dart files under
the given roots (default: lib test). Matches raw characters and \uXXXX /
\u{XXXX} escapes. A hit is exempt only if a // comment on the same line or
the line above names the code point and why (Dart), or the @key description
within 5 lines below names the code point and why (.arb). Generated l10n
output (lib/l10n/app_localizations*.dart) is skipped: its source is the
.arb, which is scanned. Usage: check_invisible_characters.py [--self-test]
[roots...]. Refuses an empty input (R10)."""
import os, re, sys

NAMES = {0x200B: "ZERO WIDTH SPACE", 0x200E: "LEFT-TO-RIGHT MARK",
         0x200F: "RIGHT-TO-LEFT MARK", 0x202A: "LEFT-TO-RIGHT EMBEDDING",
         0x202B: "RIGHT-TO-LEFT EMBEDDING", 0x202C: "POP DIRECTIONAL FORMATTING",
         0x202D: "LEFT-TO-RIGHT OVERRIDE", 0x202E: "RIGHT-TO-LEFT OVERRIDE",
         0x2066: "LEFT-TO-RIGHT ISOLATE", 0x2067: "RIGHT-TO-LEFT ISOLATE",
         0x2068: "FIRST STRONG ISOLATE", 0x2069: "POP DIRECTIONAL ISOLATE",
         0xFEFF: "ZERO WIDTH NO-BREAK SPACE"}
CHARS = NAMES.keys()
HEX = "|".join("%04X" % c for c in CHARS)
# Raw chars, or a \uXXXX / \u{XXXX} escape. The backslash is built with
# chr(92) twice (a regex \\ for a literal backslash) so this file holds
# no invisible byte and no literal backslash-u sequence.
PAT = re.compile("[" + "".join(chr(c) for c in CHARS) + "]|" + chr(92) + chr(92) +
                 "u[{]?(" + HEX + ")[}]?", re.I)


def exempt(lines, i, code, is_arb):
    if is_arb:
        return any("description" in lines[j] and code in lines[j]
                   for j in range(i + 1, min(i + 6, len(lines))))
    return any("//" in lines[j] and code in lines[j]
               for j in (i, i - 1) if 0 <= j < len(lines))


def scan(root):
    hits, files = [], 0
    for dp, _, fns in os.walk(root):
        for fn in sorted(fns):
            if not (fn.endswith(".arb") or fn.endswith(".dart")):
                continue
            if fn.startswith("app_localizations") and "l10n" in dp.split(os.sep):
                continue  # generated l10n output; its source is the .arb
            p = os.path.join(dp, fn)
            files += 1
            lines = open(p, encoding="utf-8", errors="replace").read().splitlines()
            is_arb = fn.endswith(".arb")
            for i, line in enumerate(lines):
                for m in PAT.finditer(line):
                    raw = m.group(0)
                    code = "%04X" % (ord(raw[0]) if len(raw) == 1
                                     else int(m.group(1), 16))
                    if not exempt(lines, i, code, is_arb):
                        hits.append("%s:%d: U+%s %s" % (p, i + 1, code, NAMES[int(code, 16)]))
    return hits, files


def _self_test():
    import tempfile, pathlib
    B = chr(92)  # backslash, so this file holds no literal backslash-u

    def case(name, files, want):
        with tempfile.TemporaryDirectory() as td:
            for rel, text in files:
                p = pathlib.Path(td) / rel
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text(text, encoding="utf-8")
            hits, _ = scan(td)
            assert len(hits) == want, "%s: got %d, want %d: %s" % (name, len(hits), want, hits)

    case("dart escape, no comment", [("x.dart", "String s = 'a" + B + "u200Bb';\n")], 1)
    case("arb raw, no metadata", [("x.arb", '{"k": "a' + chr(0x200B) + 'b"}\n')], 1)
    case("dart escape + comment", [("x.dart", "// U+200B ZERO WIDTH SPACE: break after @\nString s = 'a" + B + "u200Bb';\n")], 0)
    case("arb escape + @key description", [("x.arb", '{\n  "k": "a' + B + 'u200eb",\n  "@k": {\n    "description": "U+200E LRM: isolate the number"\n  }\n}\n')], 0)
    case("generated l10n skipped", [("lib/l10n/app_localizations_ar.dart", "String s = 'a" + B + "u200Bb';\n")], 0)
    with tempfile.TemporaryDirectory() as td:
        assert main([td]) == 2, "empty input must refuse with exit 2"
    print("check_invisible_characters --self-test: 6 case(s), all as expected")
    return 0


def main(argv):
    if argv and argv[0] == "--self-test":
        return _self_test()
    roots = argv or ["lib", "test"]
    hits, files = [], 0
    for r in roots:
        h, f = scan(r)
        hits += h
        files += f
    if files == 0:
        print("invisible-character check: no .arb or .dart files under %s -- refusing an empty input" % " ".join(roots), file=sys.stderr)
        return 2
    if hits:
        print("\n".join(hits))
        print("invisible-character check: FAIL %d hit(s) (%d file(s))" % (len(hits), files), file=sys.stderr)
        return 1
    print("invisible-character check: PASS (%d file(s))" % files)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
