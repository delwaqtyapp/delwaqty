#!/usr/bin/env python3
"""Refuse Arabic copy that drifted back into formal written Arabic.

Why this exists: the Arabic set is being rewritten into spoken Egyptian
(docs/l10n/ar-style-guide.md). A rewrite of 4,376 strings is not a fact that
stays true on its own - the next feature copies the tone of whatever is beside
it, and the strings that were rewritten first are the oldest code in the file.
This guard is the part that keeps the register from decaying after the rewrite.

What it enforces, and what it does not. It fails the run on a formal marker
from docs/l10n/ar-terms.json (يرجى، تم، تعذر، جارٍ، سيتم، يمكنك، يجب، غير متاح،
حالياً، نأسف...), on a banned token, and on placeholder drift against
lib/l10n/app_en.arb, ICU plural and select included.

A banned synonym for a fixed product noun (أوردر، ديسكاونت، السائق، رسوم التوصيل)
is printed as a review line and does NOT fail the run. Context decides whether a
synonym is wrong: «السائق» in a sentence about a bus driver is fine, and a guard
that fails on it teaches people to add exceptions instead of reading. Every rule
marked review works the same way.
It does NOT enforce the register itself. "نأسف للإزعاج" contains none of the
markers above and still reads wrong; only a reader catches that. A green run
here means the copy has no forbidden word in it, never that the copy is right.

The sentence-shape families that the rewrite had to fix by hand - لا يوجد/لا توجد
to مفيش, هذا/هذه to ده/دي, الذي/التي to اللي, جميع/كافة to كل, لم يعد to مابقاش -
are banned rules now, so the next string in one of those families is caught even
though the guard cannot judge a whole sentence. One family stays review-only:
"بعد" at the end of a sentence, where "لسه" may or may not be what is meant.
Every review-only rule is printed by name on every run, hit or no hit, so a
reviewer can see what they are expected to read.

Exceptions are named, never inferred: keys matching `exceptions.keyPatterns` in
the terms file are legal/financial text, admin labels, tables and reports, which
stay in short clear MSA on purpose.

Usage:
    python3 tool/check_ar_register.py [--root DIR] [--arb PATH] [--terms PATH]
    python3 tool/check_ar_register.py --self-test

Exit codes:
    0  no formal marker or banned term outside the exceptions
    1  at least one violation, or nothing to check at all
"""
import argparse
import json
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ARABIC = '\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF'


def token_pattern(token):
    """A bare token matches only as a whole Arabic word; a phrase matches as text."""
    # Whole-word matching for single words and phrases alike: "تأكد من" must not
    # fire inside "اتأكد من" or "نتأكد من". The definite article is allowed in
    # front, so الأوردر is the same banned word as أوردر.
    return re.compile(r'(?<![%s])(?:ال)?%s(?![%s])' % (ARABIC, re.escape(token), ARABIC))


def load_terms(path):
    with open(path, encoding='utf-8') as fh:
        return json.load(fh)
ICU_ARM = re.compile(r'(?<![\w}])(?:zero|one|two|few|many|other|=\d+)\s*\{')
ICU_PREFIX = re.compile(r'\{\s*[A-Za-z_]\w*\s*,\s*(?:plural|select|selectordinal)\s*,')
ICU_VAR = re.compile(r'\{\s*([A-Za-z_]\w*)\s*,\s*(?:plural|select|selectordinal)\b')
BRACED = re.compile(r'\{([^{}]*)\}')


def _take_name(match, names):
    inner = match.group(1).strip()
    if re.fullmatch(r'[A-Za-z_]\w*', inner):
        names.add(inner)
    # A sentinel, not an empty string: blanking an inner group would leave the
    # enclosing text looking like a placeholder of its own ("{count} orders"
    # would read as a variable called "orders").
    return '\x00'


def placeholders(text):
    """The {names} a message interpolates, ICU plural and select included.

    An arm body is brace-delimited text, not a placeholder: one{No orders} must
    not read as a variable named "No". The arms are unwrapped first, the ICU
    variable is collected on its own, and only a bare identifier in braces
    counts as an interpolation.
    """
    names = set(ICU_VAR.findall(text))
    body = ICU_PREFIX.sub('{', ICU_ARM.sub('{', text))
    for _ in range(50):
        body, count = BRACED.subn(lambda m: _take_name(m, names), body)
        if not count:
            break
    return names




def scan(arb, terms, en=None, limit=25):
    """Return (errors, reviews, exempt_count, checked_count)."""
    messages = {k: v for k, v in arb.items()
                if not k.startswith('@') and isinstance(v, str)}
    if not messages:
        raise SystemExit('nothing to check: the Arabic ARB holds no messages')

    exceptions = terms.get('exceptions', {})
    exempt = [re.compile(p) for p in exceptions.get('keyPatterns', [])]
    token_allow = {tok: [re.compile(p) for p in pats]
                   for tok, pats in exceptions.get('tokenAllow', {}).items()}
    banned = []
    for item in terms.get('banned', []):
        rx = re.compile(item['regex']) if item.get('regex') else token_pattern(item['token'])
        banned.append((item['token'], item.get('kind', 'msa'), item.get('why', ''), rx))
    synonyms = []
    for concept, spec in terms.get('fixed', {}).items():
        for word in spec.get('ban', []):
            synonyms.append((concept, word, token_pattern(word)))

    errors, reviews, exempt_count = [], [], 0
    for key, value in sorted(messages.items()):
        if any(p.search(key) for p in exempt):
            exempt_count += 1
            continue
        for token, kind, why, rx in banned:
            if token in token_allow and any(p.search(key) for p in token_allow[token]):
                continue
            if rx.search(value):
                if kind == 'review':
                    reviews.append((key, 'register', token, value))
                else:
                    errors.append((key, kind, token, why, value))
        for concept, word, rx in synonyms:
            if rx.search(value):
                reviews.append((key, concept, word, value))
        # Length is a review rule, not a failure: a character count cannot tell
        # a cramped label from a line that wraps twice on purpose. It flags the
        # strings that could not fit 320dp at system font 2.0.
        for tier in terms.get('lengthBudget', {}).get('tiers', []):
            if len(value) <= tier['maxChars']:
                continue
            if any(re.search(pat, key) for pat in tier['keyPatterns']):
                reviews.append((key, 'length:%s' % tier['name'],
                                '%d/%d' % (len(value), tier['maxChars']), value))
    if en is not None:
        # Placeholder drift is a crash, not a style question, so it applies to
        # exempt keys too and it fails the run.
        for key, value in sorted(messages.items()):
            english = en.get(key)
            if not isinstance(english, str):
                continue
            arabic_names, english_names = placeholders(value), placeholders(english)
            if arabic_names != english_names:
                errors.append((key, 'placeholder', 'variables',
                               'العربي %s / الإنجليزي %s'
                               % (sorted(arabic_names), sorted(english_names)),
                               value))
    return errors, reviews, exempt_count, len(messages)


def review_rules(terms):
    """The rules a person is expected to read by hand, named one by one.

    A count of zero teaches a reviewer nothing. These are printed on every run,
    hit or no hit, so the reviewer can see the set of judgements the machine
    deliberately leaves to them.
    """
    rules = []
    for item in terms.get('banned', []):
        if item.get('kind') == 'review':
            rules.append((item['token'], item.get('why', '')))
    for concept, spec in terms.get('fixed', {}).items():
        for word in spec.get('ban', []):
            rules.append(('%s != %s' % (concept, word), 'مرادف ممنوع لمصطلح ثابت'))
    for tier in terms.get('lengthBudget', {}).get('tiers', []):
        rules.append(('length:%s' % tier['name'],
                      'أطول من %d حرف على 320dp بحجم خط 2.0' % tier['maxChars']))
    return rules


def report(errors, reviews, exempt_count, checked_count, limit, rules=()):
    print('checked %d messages (%d exempt by key pattern)' % (checked_count, exempt_count))
    print('formal markers / banned terms: %d' % len(errors))
    for key, kind, token, why, value in errors[:limit]:
        print('  ERROR %-38s [%s] %-14s %s | %s' % (key, kind, token, why, value[:70]))
    print('review-only rules, read by a person, never failed by CI: %d' % len(rules))
    for name, why in rules:
        print('  RULE  %-26s %s' % (name, why))
    print('synonym/term review (not a failure): %d' % len(reviews))
    for key, concept, word, value in reviews[:limit]:
        print('  REVIEW %-37s %s=%s | %s' % (key, concept, word, value[:70]))


def self_test():
    terms = {
        'fixed': {'order': {'ban': ['أوردر']}, 'captain': {'ban': ['السائق']}},
        'banned': [
            {'token': 'يرجى', 'kind': 'msa', 'why': 'x'},
            {'token': 'تم', 'kind': 'msa', 'why': 'x', 'regex': '(?<![%s])تم(?![%s])' % (ARABIC, ARABIC)},
        ],
        'exceptions': {'keyPatterns': ['^terms']},
    }
    arb = {
        'good': 'اطلب من المحل',
        'msa': 'يرجى تسجيل الدخول',
        'passive': 'تم حفظ العنوان',
        'notaword': 'متمم الطلب',
        'synonym': 'الأوردر وصل',
        'termsBody': 'يرجى قراءة الشروط',
        '@meta': 'not a message',
    }
    plural_ar = '{count, plural, =0{مفيش طلبات} one{طلب واحد} other{{count} طلب}}'
    plural_en = '{count, plural, =0{No orders} one{One order} other{{count} orders}}'
    terms['lengthBudget'] = {'tiers': [
        {'name': 'label', 'maxChars': 5, 'keyPatterns': ['(?i)button$']},
    ]}
    arb['longButton'] = 'زر طويل جدا جدا'
    arb['pluralOk'] = plural_ar
    arb['pluralBroken'] = 'طلب من غير متغير'
    en = {'pluralOk': plural_en, 'pluralBroken': plural_en, 'msa': 'please sign in'}
    assert placeholders(plural_en) == {'count'}, placeholders(plural_en)
    errors, reviews, exempt_count, checked = scan(arb, terms, en)
    keys = {e[0] for e in errors}
    assert checked == 9, checked
    assert exempt_count == 1, exempt_count
    assert 'msa' in keys and 'passive' in keys, keys
    assert 'good' not in keys and 'notaword' not in keys, keys
    assert 'termsBody' not in keys, keys
    assert {r[0] for r in reviews} == {'synonym', 'longButton'}, reviews
    assert 'longButton' not in keys, 'a long label must report, never fail'
    assert 'pluralOk' not in keys, keys
    assert 'pluralBroken' in keys, keys
    print('self-test ok: %d errors, %d reviews, %d exempt' % (len(errors), len(reviews), exempt_count))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--root', default=ROOT)
    ap.add_argument('--arb')
    ap.add_argument('--terms')
    ap.add_argument('--en-arb')
    ap.add_argument('--limit', type=int, default=25)
    ap.add_argument('--self-test', action='store_true')
    args = ap.parse_args()
    if args.self_test:
        self_test()
        return 0
    arb_path = args.arb or os.path.join(args.root, 'lib/l10n/app_ar.arb')
    terms_path = args.terms or os.path.join(args.root, 'docs/l10n/ar-terms.json')
    en_path = args.en_arb or os.path.join(os.path.dirname(arb_path), 'app_en.arb')
    if not os.path.isfile(arb_path):
        print('nothing to check: no Arabic ARB at %s' % arb_path)
        return 1
    if not os.path.isfile(en_path):
        print('nothing to check: no English ARB at %s, so placeholder drift '
              'cannot be checked' % en_path)
        return 1
    if not os.path.isfile(terms_path):
        print('cannot check: no terms file at %s' % terms_path)
        return 1
    try:
        with open(arb_path, encoding='utf-8') as fh:
            arb = json.load(fh)
    except json.JSONDecodeError as exc:
        print('cannot check: the Arabic ARB is not valid JSON (%s)' % exc)
        return 1
    terms = load_terms(terms_path)
    try:
        with open(en_path, encoding='utf-8') as fh:
            english = json.load(fh)
    except json.JSONDecodeError as exc:
        print('cannot check: the English ARB is not valid JSON (%s)' % exc)
        return 1
    if not any(not k.startswith('@') and isinstance(v, str)
               for k, v in english.items()):
        print('nothing to check: the English ARB holds no messages')
        return 1
    errors, reviews, exempt_count, checked = scan(arb, terms, english)
    report(errors, reviews, exempt_count, checked, args.limit, review_rules(terms))
    return 1 if errors else 0


if __name__ == '__main__':
    sys.exit(main())
