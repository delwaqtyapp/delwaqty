#!/usr/bin/env bash
# Fails if any pharmacy/medicine trace remains in the four Play-bound apps
# (customer, provider, driver, admin): sources, tests, l10n and assets.
# The Windows cashier (pos/) and the database (supabase/) are covered by
# their own removal work and are out of scope here.
#
# Review-audited exceptions live in tool/pharmacy_purge_guard_allowlist.txt
# as `path:linenumber:sha1(line content)` entries (one per line). A hit is
# cleared by CONTENT: path plus sha1 of the line. The line number is for the
# human reading the file and is not part of the match, so adding a line above
# an audited one no longer breaks the guard (and no longer teaches people to
# re-pin without looking). Each entry clears one occurrence: N entries with
# the same path and sha1 clear N identical lines in that file, so a new copy
# of an audited line is still reported. Editing an audited line, or adding an
# unlisted hit, fails the guard until the allowlist is re-audited.
#
# --self-test builds a fixture tree and asserts the scanner catches planted
# traces, honors the allowlist, rejects a modified allowlisted line, and
# fails on scan errors (missing root, unreadable file).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ALLOWLIST="${ALLOWLIST:-$SCRIPT_DIR/pharmacy_purge_guard_allowlist.txt}"

# English and Arabic pharmacy/medicine terms. Kept deliberately wide: a
# false positive costs a review, a false negative ships a Play rejection.
TERMS='pharmac|صيدل|دواء|أدوية|دوائي|drug|medicine|medication|dosage|prescription|active_ingredient'

scan() {
  # Prints `path:linenumber:content` for every hit under the given roots.
  # grep exit 1 (no hits) is clean; exit >= 2 (missing root, unreadable
  # file) aborts the guard: an incomplete scan must never report clean.
  local roots=("$@")
  local root
  for root in "${roots[@]}"; do
    if [ ! -e "$root" ]; then
      echo "pharmacy purge guard: scan root '$root' does not exist" >&2
      return 2
    fi
  done
  local out rc errf
  errf="$(mktemp)"
  set +e
  out="$(grep -rniE "$TERMS" "${roots[@]}" 2>"$errf")"
  rc=$?
  set -e
  if [ "$rc" -ge 2 ]; then
    echo "pharmacy purge guard: scan error, refusing to report clean:" >&2
    cat "$errf" >&2
    rm -f "$errf"
    return 2
  fi
  rm -f "$errf"
  printf '%s' "$out"
}

allowlist_keys() {
  # One `path:sha1` per allowlist entry, sorted, so the digest depends on which
  # lines are audited and not on their order, their line numbers or their reasons.
  # The format is `path:linenumber:sha1` on master and
  # `path:linenumber:sha1:reason` in the branch that adds reasons, and both parse
  # the same way here: field 1 is the path, field 3 is the content hash.
  [ -f "$ALLOWLIST" ] || return 0
  awk -F: 'NF >= 3 && $1 !~ /^#/ { print $1 ":" $3 }' "$ALLOWLIST" | LC_ALL=C sort
}

allowlist_digest() {
  allowlist_keys | sha256sum | cut -d' ' -f1
}

line_key() {
  # Builds the allowlist key `path:linenumber:sha1(content)` for one
  # `path:linenumber:content` grep hit.
  local hit="$1" path lnum content
  path="$(printf '%s' "$hit" | cut -d: -f1)"
  lnum="$(printf '%s' "$hit" | cut -d: -f2)"
  content="$(printf '%s' "$hit" | cut -d: -f3-)"
  printf '%s:%s:%s' "$path" "$lnum" "$(printf '%s' "$content" | sha1sum | cut -d' ' -f1)"
}

filtered_hits() {
  # Drops hits whose `path:sha1(content)` is allowlisted. The line number is
  # ignored. Each allowlist entry clears one occurrence (see header), so a
  # hit beyond the audited count, or with changed content, is reported.
  local hits="$1"
  [ -z "$hits" ] && return 0
  local out="" line key entry rest
  declare -A budget=()
  if [ -f "$ALLOWLIST" ]; then
    while IFS= read -r entry || [ -n "$entry" ]; do
      [ -z "$entry" ] && continue
      rest="${entry#*:}"                      # drop path
      key="${entry%%:*}:${rest#*:}"           # path:sha1, line dropped
      budget["$key"]=$(( ${budget["$key"]:-0} + 1 ))
    done < "$ALLOWLIST"
  fi
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    key="$(line_key "$line")"
    key="${key%%:*}:${key##*:}"               # path:sha1
    if [ "${budget["$key"]:-0}" -gt 0 ]; then
      budget["$key"]=$(( budget["$key"] - 1 ))
      continue
    fi
    out+="$line"$'\n'
  done <<< "$hits"
  printf '%s' "$out"
}

guard() {
  local roots=("$@")
  local hits
  hits="$(scan "${roots[@]}")"
  hits="$(filtered_hits "$hits")"
  if [ -n "$hits" ]; then
    echo "FAIL: pharmacy trace found in Play-bound app sources:"
    echo "$hits"
    return 1
  fi
  echo "pharmacy purge guard: clean"
}

self_test() {
  local tmp
  tmp="$(mktemp -d)"
  trap 'chmod -R u+r "$tmp" 2>/dev/null; rm -rf "$tmp"' RETURN
  mkdir -p "$tmp/lib" "$tmp/test"
  printf 'final x = 1;\n' > "$tmp/lib/clean.dart"
  printf 'final label = "pharmacy";\n' > "$tmp/lib/dirty.dart"
  printf '// دواء\n' > "$tmp/test/dirty_ar.txt"

  if scan "$tmp/lib/clean.dart" | grep -q .; then
    echo "self-test FAIL: clean file reported a hit" >&2
    return 1
  fi
  if ! scan "$tmp/lib" | grep -q 'dirty.dart'; then
    echo "self-test FAIL: planted English term not detected" >&2
    return 1
  fi
  if ! scan "$tmp/test" | grep -q 'dirty_ar.txt'; then
    echo "self-test FAIL: planted Arabic term not detected" >&2
    return 1
  fi

  # Allowlist must clear exactly the listed line content and nothing else.
  local allow="$tmp/allowlist.txt" remaining
  line_key "$(scan "$tmp/lib" | head -1)" > "$allow"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan "$tmp/lib")")"
  if [ -n "$remaining" ]; then
    echo "self-test FAIL: allowlisted line still reported" >&2
    return 1
  fi
  # The line number is not part of the match: the same content at another
  # line is still cleared.
  printf '%s' "$(sed 's/^\([^:]*:\)[0-9]*/\1999/' "$allow")" > "$allow"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan "$tmp/lib")")"
  if [ -n "$remaining" ]; then
    echo "self-test FAIL: moving an audited line broke the allowlist" >&2
    return 1
  fi
  # One entry clears one occurrence: an extra identical line is reported.
  printf 'final label = "pharmacy";\n' >> "$tmp/lib/dirty.dart"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan "$tmp/lib")")"
  if [ -z "$remaining" ]; then
    echo "self-test FAIL: a second copy of an audited line was cleared" >&2
    return 1
  fi
  printf 'final label = "pharmacy";\n' > "$tmp/lib/dirty.dart"
  # Modified content on the same line must not clear the hit.
  printf 'final label = "pharmacy"; // changed\n' > "$tmp/lib/dirty.dart"
  line_key "$(printf '%s:1:%s' "$tmp/lib/dirty.dart" 'final label = "pharmacy";')" > "$allow"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan "$tmp/lib")")"
  if [ -z "$remaining" ]; then
    echo "self-test FAIL: modified allowlisted line was cleared" >&2
    return 1
  fi

  # A missing scan root must error, never report clean.
  if scan "$tmp/does-not-exist" 2>/dev/null; then
    echo "self-test FAIL: missing scan root did not error" >&2
    return 1
  fi
  # An unreadable FILE must error, never report clean.
  printf 'final y = 2;\n' > "$tmp/lib/unreadable.dart"
  chmod 000 "$tmp/lib/unreadable.dart"
  if scan "$tmp/lib" 2>/dev/null; then
    echo "self-test FAIL: unreadable file did not error" >&2
    return 1
  fi
  chmod 644 "$tmp/lib/unreadable.dart"

  # The real allowlist is pinned by a digest, and this is the only case that makes
  # an addition to it visible. Every other allowlist case below runs against a
  # fixture list, so before this one a new entry could be added with a real hash
  # and no test anywhere would fail: a list that grows by one plausible line is the
  # same shape as a guard that looks present and is not.
  local real_allowlist="$SCRIPT_DIR/pharmacy_purge_guard_allowlist.txt"
  local baseline="$SCRIPT_DIR/pharmacy_purge_guard_allowlist_baseline.txt"
  local want got
  if [ ! -f "$baseline" ]; then
    echo "self-test FAIL: the allowlist baseline is missing ($baseline)" >&2
    return 1
  fi
  want="$(grep -v '^#' "$baseline" | tr -d '[:space:]')"
  if [ -z "$want" ]; then
    echo "self-test FAIL: the allowlist baseline carries no digest" >&2
    return 1
  fi
  got="$(ALLOWLIST="$real_allowlist" allowlist_digest)"
  if [ "$want" != "$got" ]; then
    echo "self-test FAIL: the audited allowlist changed (now $got, baseline $want)." >&2
    echo "  Re-audit every new entry and update tool/pharmacy_purge_guard_allowlist_baseline.txt" >&2
    echo "  in the same commit, so the addition is a line in a diff rather than a silent widening." >&2
    return 1
  fi
  # And the check can fail: one added entry moves the digest. A pin nobody has
  # seen refuse is an assertion, not a check.
  cp "$real_allowlist" "$tmp/allowlist-grown.txt"
  printf '%s\n' 'lib/example.dart:1:0000000000000000000000000000000000000000:an entry nobody audited' >> "$tmp/allowlist-grown.txt"
  if [ "$(ALLOWLIST="$tmp/allowlist-grown.txt" allowlist_digest)" = "$want" ]; then
    echo "self-test FAIL: adding an entry did not move the allowlist digest" >&2
    return 1
  fi

  echo "pharmacy purge guard: self-test passed"
}

case "${1:-}" in
  --self-test)
    self_test
    ;;
  "")
    cd "$SCRIPT_DIR/.."
    guard lib test assets
    ;;
  *)
    echo "usage: $0 [--self-test]" >&2
    exit 2
    ;;
esac
