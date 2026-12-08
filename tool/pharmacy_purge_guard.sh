#!/usr/bin/env bash
# Fails when a medicine-commerce trace appears in the four apps, or when the
# word pharmacy appears anywhere but the one surface it is lawful on.
#
# 2026-11-24: the owner removed pharmacy from the platform, and this guard
# forbade every pharmacy/medicine word in lib/, test/ and assets/. The reason
# recorded then was a Google Play requirement (an organization developer
# account is needed for pharmacy services). The apps now ship from GitHub, so
# Play is no longer the constraint. The constraint that still applies is
# Egyptian law: EDA states that no app may sell medicines, and a prescription
# image is sensitive health data under Law 151/2020.
#
# 2026-12-08: the owner settled the one lawful shape - a directory of nearby
# pharmacies with name and phone; the customer calls the pharmacy; the
# pharmacy prices and dispenses at its own counter and issues its own receipt;
# the platform carries a sealed package. So this guard now runs two scans:
#
#   1. MEDICINE_TERMS - a prescription, a drug catalogue, medicine pricing or
#      drug data - never lawful anywhere in lib/, test/ or assets/, including
#      inside the pharmacy feature itself.
#   2. PHARMACY_TERMS - the word pharmacy - lawful only in the pharmacy
#      directory feature and in the strings that name it. Everywhere else it
#      still fails, which is what keeps a pharmacy section from growing back
#      into the commerce surfaces (cart, checkout, product pages).
#
# Review-audited exceptions live in tool/pharmacy_purge_guard_allowlist.txt
# as `path:linenumber:sha1(line content):reason` entries (one per line). The
# reason is mandatory: an entry with no reason fails the guard, so a line
# cannot be silenced without saying what it is for. A hit is cleared by
# CONTENT: path plus sha1 of the line. The line number is for the
# human reading the file and is not part of the match, so adding a line above
# an audited one no longer breaks the guard (and no longer teaches people to
# re-pin without looking). Each entry clears one occurrence: N entries with
# the same path and sha1 clear N identical lines in that file, so a new copy
# of an audited line is still reported. Editing an audited line, or adding an
# unlisted hit, fails the guard until the allowlist is re-audited.
#
# --self-test builds a fixture tree and asserts the scanner catches planted
# traces, honors the allowlist, rejects a modified allowlisted line, exempts
# only the lawful pharmacy surface, and fails on scan errors (missing root,
# unreadable file).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ALLOWLIST="${ALLOWLIST:-$SCRIPT_DIR/pharmacy_purge_guard_allowlist.txt}"

# Log of the `path:sha1` keys that actually cleared a hit during this run.
# filtered_hits runs in a subshell (command substitution), so the record goes
# to a file rather than an in-memory map. The allowlist audit reads it to
# prove every entry still earns its place.
CONSUMED_LOG="$(mktemp)"
trap 'rm -f "$CONSUMED_LOG"' EXIT

# Medicine commerce: never lawful, no exemption.
MEDICINE_TERMS='prescription|drug|medicine|medication|dosage|active_ingredient|دواء|أدوية|دوائي'

# The word pharmacy itself. English and Arabic, deliberately wide.
PHARMACY_TERMS='pharmac|صيدل'

# The one lawful surface for PHARMACY_TERMS: the customer pharmacy directory
# (name, phone, call), its own tests, and the strings that name it. These are
# full repo-relative paths, not names: a directory or file that merely shares
# one of these names is not exempt. Nothing here is exempt from
# MEDICINE_TERMS.
PHARMACY_SURFACE_DIRS=(
  lib/features/customer/pharmacy
  test/features/customer/pharmacy
)
PHARMACY_SURFACE_FILES=(
  lib/l10n/app_ar.arb
  lib/l10n/app_en.arb
  lib/l10n/app_localizations.dart
  lib/l10n/app_localizations_ar.dart
  lib/l10n/app_localizations_en.dart
)

check_roots() {
  local root
  for root in "$@"; do
    if [ ! -e "$root" ]; then
      echo "pharmacy purge guard: scan root '$root' does not exist" >&2
      return 2
    fi
  done
}

# Prints `path:linenumber:content` for every hit of $1 under the given roots.
# grep exit 1 (no hits) is clean; exit >= 2 (missing root, unreadable file)
# aborts the guard: an incomplete scan must never report clean.
scan() {
  local terms="$1"
  shift
  local roots=("$@")
  local out rc errf
  check_roots "${roots[@]}" || return 2
  errf="$(mktemp)"
  set +e
  out="$(grep -rniE "$terms" "${roots[@]}" 2>"$errf")"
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

# Drops the hits that sit at the one lawful place, matched on the full
# repo-relative path: the pharmacy feature directory itself, and the five
# localisation files that must name it. An exemption keyed on a directory or
# file name would excuse any directory called pharmacy and any file called
# app_ar.arb, wherever someone creates it - the exemption has to name a
# place, not a shape.
drop_surface_hits() {
  local hits="$1" out="" line path f skip
  [ -z "$hits" ] && return 0
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    path="${line%%:*}"
    path="${path#./}"
    skip=0
    for f in "${PHARMACY_SURFACE_DIRS[@]}"; do
      case "$path" in
        "$f"/*)
          skip=1
          break
          ;;
      esac
    done
    [ "$skip" -eq 1 ] && continue
    for f in "${PHARMACY_SURFACE_FILES[@]}"; do
      if [ "$path" = "$f" ]; then
        skip=1
        break
      fi
    done
    [ "$skip" -eq 1 ] && continue
    out+="$line"$'\n'
  done <<< "$hits"
  printf '%s' "$out"
}

# The pharmacy-term scan, with the lawful surface removed afterwards by path.
scan_pharmacy() {
  local roots=("$@")
  local out rc errf
  check_roots "${roots[@]}" || return 2
  errf="$(mktemp)"
  set +e
  out="$(grep -rniE "$PHARMACY_TERMS" "${roots[@]}" 2>"$errf")"
  rc=$?
  set -e
  if [ "$rc" -ge 2 ]; then
    echo "pharmacy purge guard: scan error, refusing to report clean:" >&2
    cat "$errf" >&2
    rm -f "$errf"
    return 2
  fi
  rm -f "$errf"
  drop_surface_hits "$out"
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
  local out="" line key entry e_path e_line e_sha e_reason
  declare -A budget=()
  if [ -f "$ALLOWLIST" ]; then
    while IFS= read -r entry || [ -n "$entry" ]; do
      [ -z "$entry" ] && continue
      # path:linenumber:sha1:reason - the reason is mandatory (see header).
      IFS=':' read -r e_path e_line e_sha e_reason <<< "$entry"
      if [ -z "${e_sha:-}" ] || [ -z "${e_reason:-}" ]; then
        echo "pharmacy purge guard: allowlist entry without a reason: $entry" >&2
        return 2
      fi
      key="$e_path:$e_sha"                    # path:sha1, line dropped
      budget["$key"]=$(( ${budget["$key"]:-0} + 1 ))
    done < "$ALLOWLIST"
  fi
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    key="$(line_key "$line")"
    key="${key%%:*}:${key##*:}"               # path:sha1
    if [ "${budget["$key"]:-0}" -gt 0 ]; then
      budget["$key"]=$(( budget["$key"] - 1 ))
      printf '%s\n' "$key" >> "$CONSUMED_LOG"
      continue
    fi
    out+="$line"$'\n'
  done <<< "$hits"
  printf '%s' "$out"
}

audit_allowlist() {
  # Every entry must point at a file that exists and must clear at least one
  # real hit. An entry added "just in case", or left behind after the code it
  # described moved or changed, silently widens the guard, so it fails here
  # instead of sitting in the file looking audited.
  local status=0 entry e_path e_line e_sha e_reason key
  [ -f "$ALLOWLIST" ] || return 0
  declare -A seen=() consumed=()
  if [ -n "$CONSUMED_LOG" ] && [ -f "$CONSUMED_LOG" ]; then
    while IFS= read -r key; do
      [ -z "$key" ] && continue
      consumed["$key"]=$(( ${consumed["$key"]:-0} + 1 ))
    done < "$CONSUMED_LOG"
  fi
  while IFS= read -r entry || [ -n "$entry" ]; do
    [ -z "$entry" ] && continue
    IFS=':' read -r e_path e_line e_sha e_reason <<< "$entry"
    if [ ! -e "$e_path" ]; then
      echo "FAIL: allowlist entry points at a file that does not exist: $entry" >&2
      status=1
      continue
    fi
    key="$e_path:$e_sha"
    seen["$key"]=$(( ${seen["$key"]:-0} + 1 ))
    if [ "${seen["$key"]}" -gt "${consumed["$key"]:-0}" ]; then
      echo "FAIL: allowlist entry clears no real hit (stale or unjustified): $entry" >&2
      status=1
    fi
  done < "$ALLOWLIST"
  if [ "$status" -eq 0 ]; then
    echo "pharmacy purge guard: every allowlist entry clears a real hit"
  fi
  return "$status"
}

guard_medicine() {
  local roots=("$@")
  local hits
  # The guard functions run under `|| status=1`, where set -e cannot abort
  # them, so every step that can fail is checked explicitly. A scan that
  # aborts (missing root, unreadable file) must fail the guard, never leave
  # it reporting clean over a half-scanned tree.
  hits="$(scan "$MEDICINE_TERMS" "${roots[@]}")" || return 2
  hits="$(filtered_hits "$hits")" || return 2
  if [ -n "$hits" ]; then
    echo "FAIL: medicine commerce trace found in app sources:"
    echo "$hits"
    return 1
  fi
  echo "pharmacy purge guard: no medicine commerce trace"
}

guard_pharmacy() {
  local roots=("$@")
  local hits
  hits="$(scan_pharmacy "${roots[@]}")" || return 2
  hits="$(filtered_hits "$hits")" || return 2
  if [ -n "$hits" ]; then
    echo "FAIL: pharmacy trace outside the lawful directory surface:"
    echo "$hits"
    return 1
  fi
  echo "pharmacy purge guard: pharmacy appears only on the directory surface"
}

self_test() {
  local tmp here="$PWD"
  tmp="$(mktemp -d)"
  trap 'chmod -R u+r "$tmp" 2>/dev/null; rm -rf "$tmp"' RETURN
  mkdir -p "$tmp/lib" "$tmp/test" "$tmp/lib/features/customer/pharmacy"
  printf 'final x = 1;\n' > "$tmp/lib/clean.dart"
  printf 'final label = "medicine";\n' > "$tmp/lib/dirty.dart"
  printf '// دواء\n' > "$tmp/test/dirty_ar.txt"
  printf 'final pharmacy = 1;\n' > "$tmp/lib/features/customer/pharmacy/page.dart"
  printf 'final shop = "pharmacy";\n' > "$tmp/lib/shop.dart"

  if scan "$MEDICINE_TERMS" "$tmp/lib/clean.dart" | grep -q .; then
    echo "self-test FAIL: clean file reported a hit" >&2
    return 1
  fi
  if ! scan "$MEDICINE_TERMS" "$tmp/lib" | grep -q 'dirty.dart'; then
    echo "self-test FAIL: planted English medicine term not detected" >&2
    return 1
  fi
  if ! scan "$MEDICINE_TERMS" "$tmp/test" | grep -q 'dirty_ar.txt'; then
    echo "self-test FAIL: planted Arabic medicine term not detected" >&2
    return 1
  fi

  # The lawful surface is a place, so run these from the fixture root: the
  # hit paths then look exactly like the repo's.
  cd "$tmp"
  # The pharmacy word is caught outside the lawful surface ...
  if ! scan_pharmacy lib test | grep -q 'shop.dart'; then
    echo "self-test FAIL: pharmacy outside the directory surface not detected" >&2
    cd "$here"
    return 1
  fi
  # ... and exempt inside it.
  if scan_pharmacy lib test | grep -q 'features/customer/pharmacy'; then
    echo "self-test FAIL: the pharmacy directory surface was not exempted" >&2
    cd "$here"
    return 1
  fi
  # ... and exempt in the feature's own tests.
  mkdir -p test/features/customer/pharmacy
  printf 'final z = "pharmacy";\n' > test/features/customer/pharmacy/page_test.dart
  if scan_pharmacy lib test | grep -q 'pharmacy/page_test.dart'; then
    echo "self-test FAIL: the feature's own test directory was not exempted" >&2
    cd "$here"
    return 1
  fi
  # ... and not exempt in a directory that merely shares the name: a nested
  # pharmacy/ under commerce/ is a shape, not the place.
  mkdir -p lib/features/customer/commerce/pharmacy
  printf 'final x = "pharmacy";\n' > lib/features/customer/commerce/pharmacy/sneaky.dart
  if ! scan_pharmacy lib test | grep -q 'sneaky.dart'; then
    echo "self-test FAIL: a nested directory named pharmacy was exempted" >&2
    cd "$here"
    return 1
  fi
  # ... and not exempt for a file that merely shares a localisation name.
  mkdir -p lib/elsewhere
  printf 'final y = "pharmacy";\n' > lib/elsewhere/app_en.arb
  if ! scan_pharmacy lib test | grep -q 'elsewhere/app_en.arb'; then
    echo "self-test FAIL: a file named like an l10n file was exempted" >&2
    cd "$here"
    return 1
  fi
  cd "$here"
  # ... and the medicine terms are NOT exempt inside it.
  if ! scan "$MEDICINE_TERMS" "$tmp/lib" | grep -q 'dirty.dart'; then
    echo "self-test FAIL: medicine scan lost a file" >&2
    return 1
  fi

  # Allowlist must clear exactly the listed line content and nothing else.
  local allow="$tmp/allowlist.txt" remaining
  {
    line_key "$(scan "$MEDICINE_TERMS" "$tmp/lib" | grep 'dirty.dart' | head -1)"
    printf ':test fixture\n'
  } > "$allow"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan "$MEDICINE_TERMS" "$tmp/lib")")"
  if printf '%s' "$remaining" | grep -q 'dirty.dart'; then
    echo "self-test FAIL: allowlisted line still reported" >&2
    return 1
  fi
  # The line number is not part of the match: the same content at another
  # line is still cleared.
  printf '%s' "$(sed 's/^\([^:]*:\)[0-9]*/\1999/' "$allow")" > "$allow"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan "$MEDICINE_TERMS" "$tmp/lib")")"
  if printf '%s' "$remaining" | grep -q 'dirty.dart'; then
    echo "self-test FAIL: moving an audited line broke the allowlist" >&2
    return 1
  fi
  # One entry clears one occurrence: an extra identical line is reported.
  printf 'final label = "medicine";\n' >> "$tmp/lib/dirty.dart"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan "$MEDICINE_TERMS" "$tmp/lib")")"
  if ! printf '%s' "$remaining" | grep -q 'dirty.dart'; then
    echo "self-test FAIL: a second copy of an audited line was cleared" >&2
    return 1
  fi
  printf 'final label = "medicine";\n' > "$tmp/lib/dirty.dart"
  # Modified content on the same line must not clear the hit.
  printf 'final label = "medicine"; // changed\n' > "$tmp/lib/dirty.dart"
  {
    line_key "$(printf '%s:1:%s' "$tmp/lib/dirty.dart" 'final label = "medicine";')"
    printf ':test fixture\n'
  } > "$allow"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan "$MEDICINE_TERMS" "$tmp/lib")")"
  if ! printf '%s' "$remaining" | grep -q 'dirty.dart'; then
    echo "self-test FAIL: modified allowlisted line was cleared" >&2
    return 1
  fi

  # An allowlist entry with no reason must be refused: a guard with a list
  # that can grow silently is a guard that can be widened without anyone
  # noticing.
  printf '%s\n' "$(line_key "$(printf '%s:1:%s' "$tmp/lib/dirty.dart" 'final label = "medicine";')")" > "$allow"
  if ALLOWLIST="$allow" filtered_hits "$(scan "$MEDICINE_TERMS" "$tmp/lib")" 2>/dev/null; then
    echo "self-test FAIL: an allowlist entry with no reason was accepted" >&2
    return 1
  fi

  # An entry that clears nothing, or names a file that is gone, must fail the
  # audit: that is what stops the allowlist from growing without a reason.
  : > "$CONSUMED_LOG"
  printf '%s\n' "$tmp/lib/clean.dart:1:deadbeef:test fixture" > "$allow"
  ALLOWLIST="$allow" filtered_hits "$(scan "$MEDICINE_TERMS" "$tmp/lib")" > /dev/null
  if ALLOWLIST="$allow" audit_allowlist > /dev/null 2>&1; then
    echo "self-test FAIL: an allowlist entry that clears no hit passed the audit" >&2
    return 1
  fi
  : > "$CONSUMED_LOG"
  printf '%s\n' "$(line_key "$(scan "$MEDICINE_TERMS" "$tmp/lib" | grep 'dirty.dart' | head -1)"):test fixture" > "$allow"
  ALLOWLIST="$allow" filtered_hits "$(scan "$MEDICINE_TERMS" "$tmp/lib")" > /dev/null
  if ! ALLOWLIST="$allow" audit_allowlist > /dev/null 2>&1; then
    echo "self-test FAIL: an allowlist entry that clears a real hit failed the audit" >&2
    return 1
  fi
  : > "$CONSUMED_LOG"
  printf '%s\n' "$tmp/lib/gone.dart:1:deadbeef:test fixture" > "$allow"
  ALLOWLIST="$allow" filtered_hits "$(scan "$MEDICINE_TERMS" "$tmp/lib")" > /dev/null
  if ALLOWLIST="$allow" audit_allowlist > /dev/null 2>&1; then
    echo "self-test FAIL: an allowlist entry for a missing file passed the audit" >&2
    return 1
  fi
  : > "$CONSUMED_LOG"

  # A missing scan root must error, never report clean.
  if scan "$MEDICINE_TERMS" "$tmp/does-not-exist" 2>/dev/null; then
    echo "self-test FAIL: missing scan root did not error" >&2
    return 1
  fi
  # ... and must fail the GUARD, not only scan: the guard functions run under
  # `|| status=1`, where set -e cannot abort them, so a swallowed abort used
  # to report clean with a planted term sitting in lib/.
  mkdir -p "$tmp/gap/lib"
  printf 'final prescription = 1;\n' > "$tmp/gap/lib/planted.dart"
  if guard_medicine "$tmp/gap/lib" "$tmp/gap/test" > /dev/null 2>&1; then
    echo "self-test FAIL: guard_medicine reported clean with a scan root missing" >&2
    return 1
  fi
  mkdir -p "$tmp/gap2/lib"
  printf 'final shop = "pharmacy";\n' > "$tmp/gap2/lib/planted.dart"
  if guard_pharmacy "$tmp/gap2/lib" "$tmp/gap2/test" > /dev/null 2>&1; then
    echo "self-test FAIL: guard_pharmacy reported clean with a scan root missing" >&2
    return 1
  fi
  if scan_pharmacy "$tmp/does-not-exist" 2>/dev/null; then
    echo "self-test FAIL: missing scan root did not error (pharmacy)" >&2
    return 1
  fi
  # An unreadable FILE must error, never report clean.
  printf 'final y = 2;\n' > "$tmp/lib/unreadable.dart"
  chmod 000 "$tmp/lib/unreadable.dart"
  if scan "$MEDICINE_TERMS" "$tmp/lib" 2>/dev/null; then
    echo "self-test FAIL: unreadable file did not error" >&2
    return 1
  fi
  chmod 644 "$tmp/lib/unreadable.dart"

  echo "pharmacy purge guard: self-test passed"
}

case "${1:-}" in
  --self-test)
    self_test
    ;;
  "")
    cd "$SCRIPT_DIR/.."
    status=0
    med=0
    pharm=0
    guard_medicine lib test assets || med=$?
    guard_pharmacy lib test assets || pharm=$?
    [ "$med" -eq 0 ] || status=1
    [ "$pharm" -eq 0 ] || status=1
    # Audit the allowlist only when both scans actually completed: a scan that
    # aborted consumed nothing, so every entry would look stale and bury the
    # real failure in noise.
    if [ "$med" -eq 0 ] && [ "$pharm" -eq 0 ]; then
      audit_allowlist || status=1
    fi
    exit "$status"
    ;;
  *)
    echo "usage: $0 [--self-test]" >&2
    exit 2
    ;;
esac
