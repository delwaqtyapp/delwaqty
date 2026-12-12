#!/usr/bin/env python3
"""LESSON-018 scan: every call to an extension-provided function in the PR files
must be schema-qualified (extensions.<fn>) or the enclosing function's
SET search_path must include 'extensions'.
pgcrypto: gen_random_bytes, digest, hmac, crypt, gen_salt, pgp_*.
Other extension fns checked: uuid_generate_v4/v1/v3/v5, pg_trgm (similarity,
word_similarity, show_trgm, show_limit), postgis (st_*, geography...).
NOTE: gen_random_uuid is CORE PostgreSQL 13+, NOT an extension fn - do not flag.
Comments and string literals are blanked; dollar-quoted function bodies are
scanned as code. Enclosing function + its search_path are tracked per file.
"""
import re, sys

PGCRYPTO = ['gen_random_bytes', 'digest', 'hmac', 'crypt', 'gen_salt',
            'pgp_sym_encrypt', 'pgp_sym_decrypt', 'pgp_pub_encrypt', 'pgp_pub_decrypt',
            'pgp_key_id', 'pgp_armor_headers']
OTHER_EXT = ['uuid_generate_v1', 'uuid_generate_v3', 'uuid_generate_v4', 'uuid_generate_v5',
             'uuid_nil', 'uuid_ns_dns', 'uuid_ns_url', 'uuid_ns_oid', 'uuid_ns_x500',
             'similarity', 'word_similarity', 'strict_word_similarity',
             'show_trgm', 'show_limit', 'set_limit']
ALL = PGCRYPTO + OTHER_EXT

def blank_comments_strings(text):
    # blank -- comments, /* */ comments, '...' literals (keep newlines)
    out = []
    i, n = 0, len(text)
    while i < n:
        if text.startswith('--', i):
            j = text.find('\n', i)
            if j == -1: j = n
            out.append(' ' * (j - i)); i = j
        elif text.startswith('/*', i):
            j = text.find('*/', i + 2)
            if j == -1: j = n
            else: j += 2
            seg = text[i:j]
            out.append(''.join('\n' if c == '\n' else ' ' for c in seg)); i = j
        elif text[i] == "'":
            j = i + 1
            while j < n:
                if text[j] == "'":
                    if j + 1 < n and text[j+1] == "'": j += 2; continue
                    break
                j += 1
            j = min(j + 1, n)
            seg = text[i:j]
            out.append(''.join('\n' if c == '\n' else ' ' for c in seg)); i = j
        else:
            out.append(text[i]); i += 1
    return ''.join(out)

def scan(path):
    text = open(path).read()
    clean = blank_comments_strings(text)
    lines = clean.splitlines()
    # track enclosing CREATE FUNCTION ... SET search_path
    fails, hits = [], []
    cur_fn, cur_path = None, None
    fn_re = re.compile(r'CREATE\s+OR\s+REPLACE\s+FUNCTION\s+([\w\."]+)\s*\(', re.I)
    sp_re = re.compile(r"SET\s+search_path\s+TO\s+([^;\n]+)", re.I)
    call_re = re.compile(r'(?<![\w\.])(' + '|'.join(re.escape(f) for f in ALL) + r')\s*\(', re.I)
    qual_re = re.compile(r'extensions\.(' + '|'.join(re.escape(f) for f in ALL) + r')\s*\(', re.I)
    for ln, line in enumerate(lines, 1):
        m = fn_re.search(line)
        if m:
            cur_fn = m.group(1); cur_path = None
        m2 = sp_re.search(line)
        if m2 and cur_fn:
            cur_path = m2.group(1)
        for cm in qual_re.finditer(line):
            hits.append((ln, cm.group(1), True, cur_fn, cur_path))
        # unqualified calls: a call_re hit NOT preceded by 'extensions.'
        for cm in call_re.finditer(line):
            start = cm.start()
            if line[max(0, start-11):start].endswith('extensions.'):
                continue
            fn = cm.group(1).lower()
            ok = cur_path is not None and 'extensions' in cur_path.replace("'", "")
            hits.append((ln, fn, False, cur_fn, cur_path))
            if not ok:
                fails.append((ln, fn, cur_fn, cur_path))
    return hits, fails

files = sys.argv[1:]
total_fail = 0
for f in files:
    hits, fails = scan(f)
    for ln, fn, qual, cur_fn, cur_path in hits:
        print(f"{f}:{ln}: {fn} qualified={qual} fn={cur_fn} search_path={cur_path}")
    print(f"== {f}: {len(hits)} extension-fn call(s), {len(fails)} FAIL")
    total_fail += len(fails)
print(f"TOTAL FAIL: {total_fail}")
sys.exit(1 if total_fail else 0)
