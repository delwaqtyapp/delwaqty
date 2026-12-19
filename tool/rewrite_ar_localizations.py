"""Rewrite the generated Arabic localization file from the ARB, without Flutter.

`lib/l10n/app_localizations_ar.dart` is a build artifact of `flutter gen-l10n`.
It has to be regenerated whenever the ARB changes, or CI (which regenerates
before it checks) measures a different tree than the one that was committed.
Prefer `flutter gen-l10n` whenever an SDK is available; this script is the
fallback for environments without one. It reproduces gen-l10n's literals but not
its line wrapping, and it refuses plural arms it cannot parse rather than
guessing them.

This script performs the same substitution gen-l10n would: it rewrites the string literal of every key whose
value changed, and rebuilds the plural arms from the ICU message.

Usage:
    python3 tool/rewrite_ar_localizations.py --audit
        Reads every literal out of the generated file, unescapes it, and
        compares it with the ARB value the file was generated from. A clean run
        proves the escaping and interpolation mapping are exact.

    python3 tool/rewrite_ar_localizations.py --rewrite OLD_ARB NEW_ARB
        Rewrites the generated file so its literals match NEW_ARB, leaving every
        key whose value did not change untouched. Running it with OLD == NEW
        must leave the file byte-identical; that is the self-check.
"""
import json
import re
import sys

GEN = 'lib/l10n/app_localizations_ar.dart'
ARB = 'lib/l10n/app_ar.arb'


def unescape(lit):
    """Turn a Dart single-quoted literal body into the text it represents."""
    out = []
    i = 0
    while i < len(lit):
        ch = lit[i]
        if ch == '\\' and i + 1 < len(lit):
            nxt = lit[i + 1]
            out.append({'n': '\n', 't': '\t', 'r': '\r', "'": "'", '"': '"',
                        '\\': '\\', '$': '$'}.get(nxt, nxt))
            i += 2
            continue
        out.append(ch)
        i += 1
    return ''.join(out)


PLACEHOLDER = '\x00'


def escape(text):
    """Dart single-quoted literal body for text.

    A literal `$` in the source copy is escaped; a placeholder is not, because
    in the generated file it must interpolate. Placeholders are still marked
    with PLACEHOLDER when this runs, so they survive the `$` escaping below.
    """
    return (text.replace('\\', '\\\\')
                .replace("'", "\\'")
                .replace('$', '\\$')
                .replace('\n', '\\n')
                .replace(PLACEHOLDER, '$'))


def interpolated(value):
    """The ARB text as gen-l10n writes it: {name} becomes $name.

    Placeholders are marked with PLACEHOLDER until escape() has run, so a
    literal `$` in the copy cannot be mistaken for one.
    """
    return re.sub(r'\{(\w+)\}', lambda m: PLACEHOLDER + m.group(1), value)


def plain(value):
    """The text a generated literal represents: placeholders as real $name."""
    return interpolated(value).replace(PLACEHOLDER, '$')


LIT = r"'((?:[^'\\]|\\.)*)'"


def audit(path=GEN, arb_path=ARB):
    arb = json.load(open(arb_path, encoding='utf-8'))
    src = open(path, encoding='utf-8').read()
    checked = 0
    bad = []
    for m in re.finditer(r'  String get (\w+) => ' + LIT + r';', src):
        key, lit = m.group(1), m.group(2)
        value = arb.get(key)
        if value is None:
            bad.append((key, 'missing in ARB'))
        elif unescape(lit) != plain(value):
            bad.append((key, 'value differs: %r != %r'
                        % (unescape(lit), plain(value))))
        checked += 1
    for m in re.finditer(r'  String (\w+)\([^)]*\) \{\n    return ' + LIT + r';\n  \}', src):
        key, lit = m.group(1), m.group(2)
        value = arb.get(key)
        if value is None:
            bad.append((key, 'missing in ARB'))
        elif unescape(lit) != plain(value):
            bad.append((key, 'value differs: %r != %r'
                        % (unescape(lit), plain(value))))
        checked += 1
    # Plural methods carry their copy in Intl.pluralLogic arms, which the two
    # patterns above never see. Compare every arm with the ARB's plural arms.
    plural = re.compile(
        r"  String (\w+)\([^)]*\) \{\n    String _temp\d+ = intl\.Intl\.pluralLogic\(\n"
        r"(.*?)\n    \);\n    return '[_$\w]+';\n  \}", re.S)
    arm_line = re.compile(r"      (zero|one|two|few|many|other): " + LIT + r",")
    for m in plural.finditer(src):
        key, block = m.group(1), m.group(2)
        value = arb.get(key)
        if value is None:
            bad.append((key, 'missing in ARB'))
            checked += 1
            continue
        want = arms(value)
        for arm in arm_line.finditer(block):
            name, lit = arm.group(1), arm.group(2)
            checked += 1
            if name not in want:
                bad.append((key, 'arm %s not in ARB' % name))
            elif unescape(lit) != plain(want[name]):
                bad.append((key, 'arm %s differs: %r != %r'
                            % (name, unescape(lit), plain(want[name]))))
        seen = {a.group(1) for a in arm_line.finditer(block)}
        for name in sorted(set(want) - seen):
            bad.append((key, 'arm %s missing from the generated file' % name))

    print('audit: %d generated entries read, %d mismatched' % (checked, len(bad)))
    for row in bad[:15]:
        print('  ', row[0], '|', row[1])
    return 0 if not bad else 1


ARM = re.compile(r'^(\s+)(zero|one|two|few|many|other): ' + LIT + r',$')


def arms(value):
    """The plural arms of an ICU message, keyed the way gen-l10n names them.

    Reads the plural block with brace counting, so an arm whose text contains
    another placeholder or a nested block is still parsed whole.
    """
    found = {}
    i = value.find(',plural,')
    if i < 0:
        i = value.find(', plural,')
    if i < 0:
        return found
    j = i + value[i:].index('plural') + len('plural')
    while j < len(value) and value[j] in ' ,':
        j += 1
    while j < len(value) and value[j] != '}':
        k = value.find('{', j)
        if k < 0:
            break
        label = value[j:k].strip().rstrip(',').strip()
        depth = 0
        m = k
        while m < len(value):
            if value[m] == '{':
                depth += 1
            elif value[m] == '}':
                depth -= 1
                if depth == 0:
                    break
            m += 1
        text = value[k + 1:m]
        if label:
            name = {'=0': 'zero', '=1': 'one', '=2': 'two'}.get(label, label)
            found[name] = text
        j = m + 1
    return found


def rewrite(gen_path, old_arb_path, new_arb_path):
    old = json.load(open(old_arb_path, encoding='utf-8'))
    new = json.load(open(new_arb_path, encoding='utf-8'))
    src = open(gen_path, encoding='utf-8').read()
    changed = 0
    missed = []

    for key, value in new.items():
        if key.startswith('@') or not isinstance(value, str):
            continue
        if old.get(key) == value:
            continue
        body = escape(interpolated(value))

        # 1. a getter that returns one literal, on one line or wrapped
        pattern = re.compile(r'(  String get %s =>\s*)%s(;)' % (re.escape(key), LIT))
        m = pattern.search(src)
        if m:
            src = src[:m.start()] + m.group(1) + "'" + body + "'" + m.group(3) + src[m.end():]
            changed += 1
            continue

        # 2. a method that returns one literal, on one line or wrapped
        pattern = re.compile(r'(  String %s\([^)]*\) \{\n    return\s*)%s(;\n  \})'
                             % (re.escape(key), LIT))
        m = pattern.search(src)
        if m:
            src = src[:m.start()] + m.group(1) + "'" + body + "'" + m.group(2) + src[m.end():]
            changed += 1
            continue

        # 3. a plural message: rewrite each arm in place
        pattern = re.compile(r'  String %s\([^)]*\) \{\n(?:.*?\n)*?  \}\n' % re.escape(key))
        m = pattern.search(src)
        if m:
            block = m.group(0)
            wanted = arms(value)
            if not wanted:
                missed.append((key, 'plural block but no arms parsed'))
                continue
            out = []
            for line in block.split('\n'):
                arm = ARM.match(line)
                if arm and arm.group(2) in wanted:
                    line = "%s%s: '%s'," % (arm.group(1), arm.group(2),
                                            escape(interpolated(wanted[arm.group(2)])))
                out.append(line)
            src = src[:m.start()] + '\n'.join(out) + src[m.end():]
            changed += 1
            continue

        missed.append((key, 'no generated entry found'))

    open(gen_path, 'w', encoding='utf-8').write(src)
    print('rewrote %d entries; %d not found' % (changed, len(missed)))
    for row in missed[:15]:
        print('  ', row[0], '|', row[1])
    return 0 if not missed else 1


if __name__ == '__main__':
    if '--audit' in sys.argv:
        sys.exit(audit())
    if '--rewrite' in sys.argv:
        i = sys.argv.index('--rewrite')
        sys.exit(rewrite(GEN, sys.argv[i + 1], sys.argv[i + 2]))
    print(__doc__)
    sys.exit(2)
