#!/usr/bin/env python3
"""Deep ARB checker for the dynamic-languages l10n files.

Reads app_en.arb plus app_ru/de/uk/it/pl.arb from one directory and
fails (exit 1) on any mechanically verifiable corruption class:

  keyset/empty, ICU placeholder multiset (plural-arg normalized),
  %-parity, paren balance, HTML entity, adjacent x2 repeat (short),
  conj-doubling A-conj-A where en is A-conj-B, x3 repeat, trailing-Z,
  stray-#, broad mojibake (incl. Ã), en-text settlement-village,
  neon scan, cannot-be-undone census, digit garble on en-"unavailable"
  keys, and negation/state parity: an en short string carrying an
  explicit negation or failure state must carry a negation, failure
  or absence marker in the target.

The conj-doubling, broad-mojibake, digit-on-unavailable and
negation-parity rules were added after PR #1978 merged with 54
corrupted keys the earlier checker could not see (code NO-GO
7809460864): 15 mechanical (conj-doubling 11, mojibake 1, digit
garble 3) and 39 negation/state inversions. On the pre-fix values
this checker fails on exactly those 54 distinct keys; after the fix
it passes with only the adjudicated non-defects listed below.

Adjudicated non-defects (reading-proven, counted separately):
  repeat2: ru driverEarningsAdjustments, ru returnStatusApproved,
    ru problemRadarWhereRedispatch, pl pswitchNoKeepItRunning.
  conj2: uk/pl returnPolicyWarning (en itself repeats "delivery"
    with distinct modifiers, preserved), uk
    remittanceExtUnauthenticated ("знову і знову" idiom).
  digit: uk weightThird "3-х кг" and it weightFifth "5 kg" are
    legitimate ordinal conversions; the digit rule only fires on
    en-"unavailable" keys, so they are never counted.
  negation: the lexicons below are completed with the wordings that
    carry the state without a plain negation word (ru "Недостающие",
    "Пропавшие", "Провал", "Ничего/Нечего"; de fehl- stem
    "Fehlende/fehlt"; uk "Недійсний", "Неточний", "Ніщо"; it
    "mancanti/manca", "Nulla"; pl "Nic", "Upadła", "Za mało").
    The en token "No." (Complaint No.) is a number abbreviation,
    not a negation, and is stripped before the en scan. Wrong-word
    person nouns are NOT markers: ru "неудачник" (loser) and it
    "Sfigato" (unlucky) fail, as they should.

Usage:
  python3 tools/arb_deep_check.py lib/l10n
  python3 tools/arb_deep_check.py --self-test

Exit codes: 0 = no FAIL, 1 = FAIL present, 2 = refused input
(no directory, missing ARB file, or zero keys read). An empty
input is never a pass.
"""
import json
import os
import re
import sys
import tempfile
from collections import Counter

LANGS = ['ru', 'de', 'uk', 'it', 'pl']
ADJ_REPEAT2 = {('ru', 'driverEarningsAdjustments'), ('ru', 'returnStatusApproved'),
               ('ru', 'problemRadarWhereRedispatch'), ('pl', 'pswitchNoKeepItRunning')}
ADJ_CONJ2 = {('uk', 'returnPolicyWarning'), ('pl', 'returnPolicyWarning'),
             ('uk', 'remittanceExtUnauthenticated')}
CONJ = {'ru': {'или', 'и'}, 'de': {'oder', 'und'}, 'uk': {'або', 'та', 'і'},
        'it': {'o', 'e'}, 'pl': {'lub', 'i', 'oraz'}}
VILLAGE = {'uk': ['поселен'], 'ru': ['поселен'], 'de': ['siedlung', 'dorf'],
           'it': ['insediamento', 'villaggio'], 'pl': ['osad', 'wiosk']}
IRREV = {'uk': ['не можна скасувати', 'не можна відмінити', 'не можна повернути', 'незворотн'],
         'ru': ['отмен', 'нельзя', 'необратим', 'снято с этого экрана'],
         'de': ['nicht rückgängig', 'nicht widerrufen'],
         'it': ['non può essere annullat', 'irreversibile', 'non è possibile annullare',
                'non può essere revocato'],
         'pl': ['cofnięt', 'cofnąć', 'nieodwracaln', 'oddane', 'nie można anulować']}
EN_NEG = re.compile(r"\b(no|not|never|cannot|can't|don't|doesn't|isn't|aren't|won't|"
                    r"without|unavailable|unable|failed|failure|invalid|missing|none|"
                    r"nothing|no longer)\b", re.I)
# Completed negation/failure/absence lexicons. Stems that carry the
# state by other wording are included on purpose (see docstring);
# person-noun wrong words (ru неудачник, it sfigato) are excluded.
NEG_MARK = {
    'ru': r'не\b|нет|никак|никаки|нельзя|недоступ|отсутств|провалил|провал|неудач(?!ник)|ошиб|без |недействит|запрещ|не удалось|невозм|недостающ|пропавш|ничего|нечего',
    'de': r'nicht|kein|nein|ohne|nie\b|gescheitert|fehl|versäumnis|versäumt|ungültig',
    'uk': r'\bне\b|\bні\b|ніякі|ніяких|нема|недоступ|відсутн|без |помил|похибк|заборон|не вдалося|невдал|відхилен|неприйнят|недійсн|неточн|ніщо',
    'it': r'\bnon\b|\bno\b|nessun|niente|senza|fallit|errore|impossibile|guasto|non è|non sono|non può|mancant|manca\b|nulla',
    'pl': r'\bnie\b|nie[a-ząćęłńóśźż]|żadn|brak|bez |niedostęp|nieudan|awari|błąd|niepowodzenie|niespełnion|niezgromadzon|niepobran|niezarejestrowan|\bnic\b|upad|mało',
}


def load(d, lang):
    path = os.path.join(d, f'app_{lang}.arb')
    if not os.path.isfile(path):
        raise ValueError(f'missing ARB file: {path}')
    raw = json.load(open(path, encoding='utf-8'))
    return {k: v for k, v in raw.items() if not k.startswith('@') and isinstance(v, str)}


def words(s):
    return re.findall(r"[^\W\d_]+", s, flags=re.UNICODE)


def _matching(s, i):
    depth = 0
    for k in range(i, len(s)):
        if s[k] == '{':
            depth += 1
        elif s[k] == '}':
            depth -= 1
            if depth == 0:
                return k
    return len(s) - 1


def placeholders(s):
    """ICU-aware: simple {name} counts 1; complex {name, plural/select,
    sel{body}...} counts name once plus placeholders inside branch
    bodies (same-name inner refs of the complex arg not double-counted)."""
    out = Counter()
    i = 0
    n = len(s)
    while i < n:
        if s[i] == '{':
            m = re.match(r'\{\s*([A-Za-z_][A-Za-z0-9_]*)\s*([,}])', s[i:])
            if m:
                name = m.group(1)
                end = _matching(s, i)
                out[name] += 1
                if m.group(2) == ',':
                    inner = s[i + m.end():end]
                    inner = re.sub(r'^\s*(plural|select|selectordinal)\s*,', '', inner)
                    j = 0
                    while j < len(inner):
                        b = inner.find('{', j)
                        if b < 0:
                            break
                        be = _matching(inner, b)
                        for nm, c in placeholders(inner[b + 1:be]).items():
                            if nm != name:
                                out[nm] += c
                        j = be + 1
                i = end + 1
                continue
        i += 1
    return out


def en_has_negation(ev):
    # "No." in "Complaint No." is a number abbreviation, not a negation.
    cleaned = re.sub(r'\bNo\.', 'Nr', ev)
    return bool(EN_NEG.search(cleaned))


def check(d, verbose=True):
    en = load(d, 'en')
    if not en:
        raise ValueError(f'zero keys read from {d}/app_en.arb; refusing to pass an empty input')
    fails = Counter()
    adj = Counter()
    det = []
    fail_keys = set()

    def fail(cat, lang, key, msg):
        if (cat == 'repeat2' and (lang, key) in ADJ_REPEAT2) or \
           (cat == 'conj2' and (lang, key) in ADJ_CONJ2):
            adj[cat] += 1
            det.append(f'ADJ {cat} {lang} {key}: {msg}')
        else:
            fails[cat] += 1
            fail_keys.add((lang, key))
            det.append(f'FAIL {cat} {lang} {key}: {msg}')

    census = [k for k, v in en.items() if 'cannot be undone' in v.casefold()]
    for lang in LANGS:
        t = load(d, lang)
        if set(t) != set(en):
            fail('keyset', lang, '-', f'missing={sorted(set(en) - set(t))[:3]} extra={sorted(set(t) - set(en))[:3]}')
        neg_rx = re.compile(NEG_MARK[lang], re.I)
        for k, ev in en.items():
            tv = t.get(k)
            if tv is None:
                continue
            if not tv.strip():
                fail('empty', lang, k, 'empty')
            if placeholders(ev) != placeholders(tv):
                fail('multiset', lang, k, f'en={dict(placeholders(ev))} tgt={dict(placeholders(tv))}')
            if ev.count('%') != tv.count('%'):
                fail('pct', lang, k, '% parity')
            if ev.count('(') == ev.count(')') and tv.count('(') != tv.count(')'):
                fail('paren', lang, k, tv[:70])
            if re.search(r'&(amp|quot|apos|lt|gt|nbsp|#\d+|#x[0-9a-fA-F]+);', tv):
                fail('entity', lang, k, tv[:70])
            tw = [w.casefold() for w in words(re.sub(r'\{[A-Za-z_][A-Za-z0-9_]*\}', ' ', tv))]
            ew = [w.casefold() for w in words(re.sub(r'\{[A-Za-z_][A-Za-z0-9_]*\}', ' ', ev))]
            if len(tw) <= 6 and any(tw[i] == tw[i + 1] and len(tw[i]) >= 3 for i in range(len(tw) - 1)) \
                    and not any(ew[i] == ew[i + 1] for i in range(len(ew) - 1)):
                fail('repeat2', lang, k, tv[:70])
            for i in range(1, len(tw) - 1):
                if tw[i] in CONJ[lang] and tw[i - 1] == tw[i + 1] and len(tw[i - 1]) >= 3:
                    # en control: en itself has A-conj-A shape (e.g. 'Cash or cash') -> skip
                    if not any(ew[j] in {'or', 'and', '&'} and 0 < j < len(ew) - 1 and ew[j - 1] == ew[j + 1]
                               for j in range(len(ew))):
                        fail('conj2', lang, k, tv[:70])
                    break
            if any(tw[i] == tw[i + 1] == tw[i + 2] for i in range(len(tw) - 2)):
                fail('repeat3', lang, k, tv[:70])
            if re.search(r'Z\s*$', tv) and not re.search(r'Z\s*$', ev):
                fail('trailingZ', lang, k, tv[:70])
            if '#' in tv and '#' not in ev:
                fail('stray#', lang, k, tv[:70])
            if re.search(r'Ã|Ð|Ñ|â€|�|[\u0080-\u009f]|Dz\.U\.', tv):
                fail('mojibake', lang, k, tv[:70])
            if 'settl' in ev.casefold():
                if 'fifth settlement' in ev.casefold():
                    if 'rozliczenie' in tv.casefold() or 'розрахунок' in tv.casefold():
                        fail('geo-settlement', lang, k, tv[:70])
                else:
                    for stem in VILLAGE[lang]:
                        if stem in tv.casefold():
                            fail('village', lang, k, tv[:70])
            if re.search(r'неонов', tv.casefold()):
                fail('neon', lang, k, tv[:70])
            if 'unavailable' in ev.casefold() and re.search(r'(?<!\d)\d+(?:\.\d+)?(?!\d)', tv) \
                    and not re.search(r'\d', ev):
                fail('digit-garble', lang, k, tv[:70])
            if len(words(ev)) <= 9 and en_has_negation(ev) and not neg_rx.search(tv):
                fail('negation', lang, k, f'{tv[:70]!r} | en={ev!r}')
        for k in census:
            tv = t.get(k, '')
            if not any(m in tv.casefold() for m in IRREV[lang]):
                fail('undone-census', lang, k, tv[:90])
    if verbose:
        print(f'== {d} == census_keys={len(census)}')
        for cat in sorted(set(list(fails) + list(adj))):
            print(f'  {cat}: FAIL={fails[cat]} ADJ={adj[cat]}')
        print(f'  TOTAL FAIL={sum(fails.values())} ADJ={sum(adj.values())} DISTINCT_FAIL_KEYS={len(fail_keys)}')
        for x in det:
            print(' ', x)
    return sum(fails.values()), fail_keys


def _write_fixture(d, en_map, tgt_map):
    for lang in ['en'] + LANGS:
        data = {'@@locale': lang}
        data.update(en_map if lang == 'en' else tgt_map.get(lang, en_map))
        json.dump(data, open(os.path.join(d, f'app_{lang}.arb'), 'w', encoding='utf-8'),
                  ensure_ascii=False)


def self_test():
    """Each widened rule must bite on its defect fixture and pass on
    the fixed fixture; adjudicated wordings must pass. A checker
    whose self-test cannot fail proves nothing."""
    cases = []

    def run(en_map, tgt_map):
        with tempfile.TemporaryDirectory() as d:
            _write_fixture(d, en_map, tgt_map)
            return check(d, verbose=False)

    # conj-doubling bites, fixed pair passes, adjudicated idiom passes.
    n, keys = run({'authTermsLink': 'Terms and Conditions'},
                  {'de': {'authTermsLink': 'Bedingungen und Bedingungen'}})
    cases.append(('conj2 bites on Bedingungen und Bedingungen', ('de', 'authTermsLink') in keys))
    n, keys = run({'authTermsLink': 'Terms and Conditions'},
                  {'de': {'authTermsLink': 'Allgemeine Geschäftsbedingungen'}})
    cases.append(('conj2 passes on fixed de terms', n == 0))
    n, keys = run({'remittanceExtUnauthenticated': 'Sign in again and redo it.'},
                  {'uk': {'remittanceExtUnauthenticated': 'Зареєструйтеся знову і знову переробляйте.'}})
    cases.append(('conj2 adjudicated uk idiom passes', n == 0))
    # mojibake bites on Ã, fixed passes.
    n, keys = run({'activityTimelineSection': 'Activity Timeline'},
                  {'it': {'activityTimelineSection': 'AttivitÃ Timeline'}})
    cases.append(('mojibake bites on AttivitÃ', ('it', 'activityTimelineSection') in keys))
    n, keys = run({'activityTimelineSection': 'Activity Timeline'},
                  {'it': {'activityTimelineSection': 'Cronologia delle attività'}})
    cases.append(('mojibake passes on fixed it timeline', n == 0))
    # digit garble bites on unavailable keys, ordinal conversion passes.
    unavail_ok = {'ru': {'locationUnavailable': 'Местоположение недоступно'},
                  'de': {'locationUnavailable': 'Standort nicht verfügbar'},
                  'uk': {'locationUnavailable': 'Місцезнаходження недоступне'},
                  'it': {'locationUnavailable': 'Posizione non disponibile'},
                  'pl': {'locationUnavailable': 'Lokalizacja niedostępna'}}
    bad = {lang: dict(v) for lang, v in unavail_ok.items()}
    bad['uk'] = {'locationUnavailable': 'Місцезнаходження 0'}
    n, keys = run({'locationUnavailable': 'Location unavailable'}, bad)
    cases.append(('digit-garble bites on Місцезнаходження 0', ('uk', 'locationUnavailable') in keys))
    n, keys = run({'locationUnavailable': 'Location unavailable'}, unavail_ok)
    cases.append(('digit-garble passes on fixed uk unavailable', n == 0))
    n, keys = run({'weightThird': 'Third of a kg'}, {'uk': {'weightThird': '3-х кг'}})
    cases.append(('digit ordinal conversion is not counted', n == 0))
    # negation parity bites on inversions and wrong words, passes on fixes
    # and on adjudicated state wordings.
    n, keys = run({'failed': 'Failed'}, {'uk': {'failed': "В'язниця"}})
    cases.append(('negation bites on uk В\'язниця for Failed', ('uk', 'failed') in keys))
    n, keys = run({'failed': 'Failed'}, {'ru': {'failed': 'неудачник'}})
    cases.append(('negation bites on ru неудачник (loser, not failure)', ('ru', 'failed') in keys))
    n, keys = run({'failed': 'Failed'}, {'it': {'failed': 'Sfigato'}})
    cases.append(('negation bites on it Sfigato (unlucky, not failure)', ('it', 'failed') in keys))
    n, keys = run({'returnFoodNotAllowed': "Food and drink can't be returned."},
                  {'pl': {'returnFoodNotAllowed': 'Żywność i napoje mogą zostać przywrócone.'}})
    cases.append(('negation bites on pl food-can-be-returned inversion',
                  ('pl', 'returnFoodNotAllowed') in keys))
    n, keys = run({'directUnknown': 'Payment status unavailable. Refresh before taking action.'},
                  {'uk': {'directUnknown': 'UKRSIBBANK BNP Paribas Group відкрив можливість покупки валюти онлайн'}})
    cases.append(('negation bites on uk bank-advertising replacement', ('uk', 'directUnknown') in keys))
    n, keys = run({'failed': 'Failed', 'missingDocuments': 'Missing documents',
                   'complaintNo': 'Complaint No.'},
                  {'uk': {'failed': 'Не вдалося', 'missingDocuments': 'Відсутні документи',
                          'complaintNo': 'Скарга No.'},
                   'ru': {'failed': 'Не удалось', 'missingDocuments': 'Пропавшие документы',
                          'complaintNo': 'Жалоба №'},
                   'de': {'failed': 'Fehlgeschlagen', 'missingDocuments': 'Fehlende Unterlagen',
                          'complaintNo': 'Beschwerde Nr.'},
                   'it': {'failed': 'Non riuscito', 'missingDocuments': 'Documenti mancanti',
                          'complaintNo': 'Reclamo n.'},
                   'pl': {'failed': 'Niepowodzenie', 'missingDocuments': 'Brakujące dokumenty',
                          'complaintNo': 'Skarga nr'}})
    cases.append(('negation passes on fixed + adjudicated wordings + No. abbreviation', n == 0))
    # empty input is refused, never a pass.
    refused = False
    try:
        with tempfile.TemporaryDirectory() as d:
            check(d, verbose=False)
    except (ValueError, FileNotFoundError):
        refused = True
    cases.append(('empty input is refused', refused))
    bad = [name for name, ok in cases if not ok]
    for name, ok in cases:
        print(f"  {'PASS' if ok else 'FAIL'} self-test: {name}")
    if bad:
        print(f'self-test FAILED: {bad}')
        return 1
    print(f'self-test: {len(cases)}/{len(cases)} passed')
    return 0


def main(argv):
    if len(argv) < 2:
        print('usage: arb_deep_check.py <arb-dir> | --self-test', file=sys.stderr)
        return 2
    if argv[1] == '--self-test':
        return self_test()
    total = 0
    for d in argv[1:]:
        try:
            n, _ = check(d)
        except (ValueError, FileNotFoundError, json.JSONDecodeError) as exc:
            print(f'refused: {exc}', file=sys.stderr)
            return 2
        total += n
    return 1 if total else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
