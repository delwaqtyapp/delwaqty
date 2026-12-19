#!/usr/bin/env bash
# Fails if a pharmacy/medicine trace appears anywhere in the Play-bound apps
# (customer, provider, driver, admin) outside the paths allowed to name it, and
# fails if a file that names pharmacy also does commerce.
#
# The rule, in one line: copy is not capability, but naming is not commerce
# either. A directory of pharmacy addresses is a directory; a pharmacy that
# prices, carts and orders is a store. The guard fails on what a file can do,
# and only the allowlist says what a file may be called.
#
# Three properties, and they are the whole design:
#
#   1. Medicine words are absolute. دواء, أدوية, دوائي, drug, medicine,
#      medication, dosage, prescription, active_ingredient fail ANYWHERE,
#      including inside an allowed path. No path allowance clears them. Only a
#      line audited in the allowlist, with its reason, can.
#
#   2. Naming is allowed where it is the product. A path may be allowed to
#      name pharmacies: the two licence-workflow files, and the home-services
#      directory of pharmacy names, addresses and phone numbers.
#
#   3. Commerce is what a path allowance never covers. A file that names
#      pharmacy may not carry a price, a cart, an order, a checkout, a
#      catalogue, a payment or stock wording. That holds inside an allowed
#      path too, because that is exactly where a directory could quietly
#      become a store.
#
# The ARB files are not word-scanned. Copy is not capability, and scanning it
# cost 360 allowlist entries nobody could review. Instead the keys are checked
# for USE: a pharmacy key in an ARB may only be referenced from an allowed
# path or from an allowlisted line, so a new screen cannot inherit the copy.
#
# What replaces the word scan of the generated localizations files is a CI
# step, not a scan here: the workflow regenerates l10n and fails if lib/l10n
# disagrees with the ARBs, so a generated file cannot carry a term its ARB does
# not have and still reach a green run. The Arabic register check
# (tool/check_ar_register.py) is a separate property and a separate step; it
# runs on its own and nothing in this file can clear it.
#
# An allowlist entry that matches nothing is a failure, not dead weight, so
# the list cannot rot into a rubber stamp. The generated localizations files
# (lib/l10n/app_localizations*.dart) are out of scope: they are produced from
# the ARBs, which the key-use rule covers. The Windows cashier (pos/) and the
# database (supabase/) are covered by their own removal work.
#
# The scan reads the tracked tree (git grep), never the working tree: a guard
# whose verdict depends on whether pub get or build_runner ran in that checkout
# is not measuring the commit.
#
# Allowlist entries are `path:linenumber:sha1(line content)  # why`, and the
# reason is required. A hit is cleared by CONTENT: path plus sha1 of the line.
# The line number is for the human reading the file and is not part of the
# match. Each entry clears one occurrence, so a new copy of an audited line is
# still reported.
#
# --self-test builds fixture trees and asserts: planted traces are caught,
# medicine words fail inside an allowed path, commerce fails inside a path that
# names pharmacy, an allowed path clears naming only, an audited line clears,
# a modified audited line does not, an entry without a reason is rejected, a
# stale entry is reported, a pharmacy ARB key used outside the allowed paths is
# caught, and scan errors never report clean.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ALLOWLIST="${ALLOWLIST:-$SCRIPT_DIR/pharmacy_purge_guard_allowlist.txt}"

# Property 1: absolute. No path allowance may clear these.
MEDICINE_TERMS='دواء|أدوية|دوائي|drug|medicine|medication|dosage|prescription|active_ingredient'

# Property 2: naming. Allowed only inside ALLOWED_NAME_PATHS.
PHARMACY_TERMS='pharmac|صيدل'

# Property 3: commerce. Never allowed in a file that names pharmacy.
COMMERCE_TERMS='cart|order|price|checkout|catalog|payment|invoice|stock|inventory|buy|sell|سعر|عربة|طلب|منتج|فاتورة'

# Paths allowed to name pharmacy, each with the reason. A trailing / makes the
# entry a prefix, so a whole directory can be allowed in one line.
ALLOWED_NAME_PATHS=(
  "lib/features/provider/merchant/presentation/pages/merchant_pharmacy_license_page.dart|the merchant uploads a licence proof and submits it; a verification door, no price, cart, order or catalogue"
  "lib/features/admin/presentation/pages/admin_pharmacy_licenses_page.dart|the admin approves, rejects or revokes that licence; a verification door, no price, cart, order or catalogue"
  "test/features/provider/merchant/pharmacy_license_doors_test.dart|tests those two doors and nothing else"
  "lib/features/customer/home_services/|a directory of pharmacy names, addresses and phone numbers is the product; naming is not commerce, and property 3 still applies inside it"
  "test/features/customer/home_services/|tests for that directory"
)

STALE_ENTRIES=""

scan_terms() {
  # Prints `path:linenumber:content` for every hit of the given pattern.
  # grep exit 1 (no hits) is clean; exit >= 2 (missing root, unreadable file)
  # aborts: an incomplete scan must never report clean.
  local terms="$1"; shift
  local roots=("$@")
  local root out rc errf
  for root in "${roots[@]}"; do
    if [ ! -e "$root" ]; then
      echo "pharmacy purge guard: scan root '$root' does not exist" >&2
      return 2
    fi
  done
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

tracked_scan_terms() {
  # The same contract over the tracked tree: the file list is the index, so the
  # verdict does not depend on what has been generated into this checkout.
  local terms="$1"; shift
  local roots=("$@")
  local root out rc errf
  for root in "${roots[@]}"; do
    if [ ! -e "$root" ]; then
      echo "pharmacy purge guard: scan root '$root' does not exist" >&2
      return 2
    fi
  done
  errf="$(mktemp)"
  set +e
  out="$(git grep -nHiE "$terms" -- "${roots[@]}" 2>"$errf")"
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

scan_file_terms() {
  # Same contract, one file.
  local terms="$1" file="$2"
  [ -e "$file" ] || { echo "pharmacy purge guard: '$file' does not exist" >&2; return 2; }
  local out rc
  set +e
  out="$(grep -nHiE "$terms" "$file" 2>/dev/null)"
  rc=$?
  set -e
  [ "$rc" -ge 2 ] && { echo "pharmacy purge guard: scan error on '$file'" >&2; return 2; }
  printf '%s' "$out"
}

line_key() {
  # Builds `path:linenumber:sha1(content)` for one `path:linenumber:content` hit.
  local hit="$1" path lnum content
  path="$(printf '%s' "$hit" | cut -d: -f1)"
  lnum="$(printf '%s' "$hit" | cut -d: -f2)"
  content="$(printf '%s' "$hit" | cut -d: -f3-)"
  printf '%s:%s:%s' "$path" "$lnum" "$(printf '%s' "$content" | sha1sum | cut -d' ' -f1)"
}

path_allowed_to_name() {
  # Exact match, or prefix match for an entry ending in /.
  local path="$1" entry target
  for entry in "${ALLOWED_NAME_PATHS[@]}"; do
    target="${entry%%|*}"
    case "$target" in
      */) case "$path" in "$target"*) return 0 ;; esac ;;
      *) [ "$path" = "$target" ] && return 0 ;;
    esac
  done
  return 1
}

drop_derived() {
  # Drops hits inside the generated localizations files and inside the ARBs:
  # the first are derivatives of the second, and the second are covered by the
  # key-use rule rather than by a word scan.
  local hits="$1" line out=""
  [ -z "$hits" ] && return 0
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    case "${line%%:*}" in
      *lib/l10n/app_localizations*.dart|*lib/l10n/*.arb) continue ;;
    esac
    out+="$line"$'\n'
  done <<< "$hits"
  printf '%s' "$out"
}

drop_allowed_names() {
  # Drops naming hits inside paths allowed to name pharmacy. Medicine words
  # never pass through here; that is property 1.
  local hits="$1" line out=""
  [ -z "$hits" ] && return 0
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    path_allowed_to_name "${line%%:*}" && continue
    out+="$line"$'\n'
  done <<< "$hits"
  printf '%s' "$out"
}

allowlist_entries() {
  # Prints `path:line:sha1` per entry, dropping the `# why` column and refusing
  # an entry that carries no reason.
  local entry body why
  [ -f "$ALLOWLIST" ] || return 0
  while IFS= read -r entry || [ -n "$entry" ]; do
    [ -z "$entry" ] && continue
    case "$entry" in \#*) continue ;; esac
    why=""
    case "$entry" in
      *"  # "*) why="${entry##*  # }"; body="${entry%%  # *}" ;;
      *) echo "pharmacy purge guard: allowlist entry without a reason: $entry" >&2; return 2 ;;
    esac
    [ -z "$why" ] && { echo "pharmacy purge guard: allowlist entry without a reason: $entry" >&2; return 2; }
    printf '%s\n' "$body"
  done < "$ALLOWLIST"
}

filtered_hits() {
  # Drops hits whose `path:sha1(content)` is allowlisted. Each entry clears one
  # occurrence. Entries that clear nothing land in STALE_ENTRIES.
  local hits="$1"
  local out="" line key entry rest
  declare -A budget=()
  while IFS= read -r entry; do
    [ -z "$entry" ] && continue
    rest="${entry#*:}"
    key="${entry%%:*}:${rest#*:}"
    budget["$key"]=$(( ${budget["$key"]:-0} + 1 ))
  done <<< "$(allowlist_entries)"
  if [ -n "$hits" ]; then
    while IFS= read -r line; do
      [ -z "$line" ] && continue
      key="$(line_key "$line")"
      key="${key%%:*}:${key##*:}"
      if [ "${budget["$key"]:-0}" -gt 0 ]; then
        budget["$key"]=$(( budget["$key"] - 1 ))
        continue
      fi
      out+="$line"$'\n'
    done <<< "$hits"
  fi
  local k
  for k in "${!budget[@]}"; do
    [ "${budget["$k"]}" -gt 0 ] && STALE_ENTRIES+="$k x${budget["$k"]}"$'\n'
  done
  printf '%s' "$out"
}

pharmacy_copy_check() {
  # Property 2, extended to copy: a pharmacy key may only be used from an
  # allowed path or an allowlisted line.
  local arb="$SCRIPT_DIR/../lib/l10n/app_en.arb" keys key paths path bad=""
  [ -f "$arb" ] || { echo "pharmacy purge guard: $arb is missing" >&2; return 2; }
  keys="$(grep -oE '"pharmac[A-Za-z0-9_]*"' "$arb" | tr -d '"' | sort -u)"
  [ -z "$keys" ] && return 0
  local allow_paths
  allow_paths="$(allowlist_entries | cut -d: -f1 | sort -u)"
  while IFS= read -r key; do
    [ -z "$key" ] && continue
    paths="$(git grep -lwE "$key" -- lib test 2>/dev/null | grep -v '^lib/l10n/' || true)"
    while IFS= read -r path; do
      [ -z "$path" ] && continue
      path_allowed_to_name "$path" && continue
      printf '%s\n' "$allow_paths" | grep -qxF "$path" && continue
      bad+="  $key used in $path"$'\n'
    done <<< "$paths"
  done <<< "$keys"
  if [ -n "$bad" ]; then
    echo "FAIL: pharmacy copy used outside a path allowed to name it:"
    printf '%s' "$bad"
    return 1
  fi
  return 0
}

guard() {
  local roots=("$@")
  local rc=0 scan=scan_terms
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    scan=tracked_scan_terms
  fi

  # Property 1: medicine words, absolute. No path allowance clears them.
  local med
  med="$(filtered_hits "$(drop_derived "$("$scan" "$MEDICINE_TERMS" "${roots[@]}")")")"
  if [ -n "$med" ]; then
    echo "FAIL: medicine wording found (no path allowance clears these):"
    echo "$med"
    rc=1
  fi

  # Property 2: naming, allowed only in the named paths.
  local naming
  naming="$(filtered_hits "$(drop_allowed_names "$(drop_derived "$("$scan" "$PHARMACY_TERMS" "${roots[@]}")")")")"
  if [ -n "$naming" ]; then
    echo "FAIL: pharmacy wording found outside a path allowed to name it:"
    echo "$naming"
    rc=1
  fi

  # Property 3: commerce inside a file that names pharmacy, allowed path or not.
  local naming_files file commerce
  naming_files="$(drop_derived "$("$scan" "$PHARMACY_TERMS" "${roots[@]}")" | cut -d: -f1 | sort -u)"
  while IFS= read -r file; do
    [ -z "$file" ] && continue
    path_allowed_to_name "$file" || continue
    commerce="$(filtered_hits "$(scan_file_terms "$COMMERCE_TERMS" "$file")")"
    if [ -n "$commerce" ]; then
      echo "FAIL: a file that names pharmacy also carries commerce wording ($file):"
      echo "$commerce"
      rc=1
    fi
  done <<< "$naming_files"

  if [ -n "$STALE_ENTRIES" ]; then
    echo "FAIL: allowlist entries that match nothing (delete or re-audit them):"
    printf '%s' "$STALE_ENTRIES"
    rc=1
  fi
  pharmacy_copy_check || rc=1
  [ "$rc" -eq 0 ] && echo "pharmacy purge guard: clean"
  return "$rc"
}

self_test() {
  local tmp
  tmp="$(mktemp -d)"
  trap 'chmod -R u+r "$tmp" 2>/dev/null; rm -rf "$tmp"' RETURN
  mkdir -p "$tmp/lib" "$tmp/test" "$tmp/lib/l10n"
  printf 'final x = 1;\n' > "$tmp/lib/clean.dart"
  printf 'final label = "pharmacy";\n' > "$tmp/lib/dirty.dart"
  printf '// دواء\n' > "$tmp/test/dirty_ar.txt"

  if scan_terms 'pharmac|صيدل' "$tmp/lib/clean.dart" | grep -q .; then
    echo "self-test FAIL: clean file reported a hit" >&2
    return 1
  fi
  if ! scan_terms 'pharmac|صيدل' "$tmp/lib" | grep -q 'dirty.dart'; then
    echo "self-test FAIL: planted English term not detected" >&2
    return 1
  fi
  if ! scan_terms "$MEDICINE_TERMS" "$tmp/test" | grep -q 'dirty_ar.txt'; then
    echo "self-test FAIL: planted Arabic medicine term not detected" >&2
    return 1
  fi

  # Property 2: an allowed path clears naming, and its neighbour is still hit.
  local hits cleared
  hits="$(scan_terms "$PHARMACY_TERMS" "$tmp/lib")"
  ALLOWED_NAME_PATHS=("$tmp/lib/dirty.dart|fixture allowed path")
  cleared="$(drop_allowed_names "$hits")"
  if printf '%s' "$cleared" | grep -q 'dirty.dart'; then
    echo "self-test FAIL: an allowed path did not clear naming" >&2
    return 1
  fi
  printf 'final label = "pharmacy";\n' > "$tmp/lib/neighbour.dart"
  cleared="$(drop_allowed_names "$(scan_terms "$PHARMACY_TERMS" "$tmp/lib")")"
  if ! printf '%s' "$cleared" | grep -q 'neighbour.dart'; then
    echo "self-test FAIL: allowing one path cleared another" >&2
    return 1
  fi
  rm -f "$tmp/lib/neighbour.dart"

  # Property 1: a medicine word inside an allowed path is still a hit.
  printf 'final label = "pharmacy"; // medicine\n' > "$tmp/lib/dirty.dart"
  if ! drop_derived "$(scan_terms "$MEDICINE_TERMS" "$tmp/lib")" | grep -q 'dirty.dart'; then
    echo "self-test FAIL: a medicine word in an allowed path was cleared" >&2
    return 1
  fi
  printf 'final label = "pharmacy";\n' > "$tmp/lib/dirty.dart"

  # Property 3: commerce inside a path that names pharmacy is a hit, and the
  # same commerce in a file that does not name pharmacy is not.
  printf 'final label = "pharmacy";\nfinal cart = 1;\n' > "$tmp/lib/dirty.dart"
  if ! scan_file_terms "$COMMERCE_TERMS" "$tmp/lib/dirty.dart" | grep -q 'cart'; then
    echo "self-test FAIL: commerce inside a pharmacy-naming file was not detected" >&2
    return 1
  fi
  printf 'final cart = 1;\n' > "$tmp/lib/clean.dart"
  local naming_files
  naming_files="$(drop_derived "$(scan_terms "$PHARMACY_TERMS" "$tmp/lib")" | cut -d: -f1 | sort -u)"
  if printf '%s' "$naming_files" | grep -q 'clean.dart'; then
    echo "self-test FAIL: a file that does not name pharmacy entered the commerce check" >&2
    return 1
  fi
  if ! printf '%s' "$naming_files" | grep -q 'dirty.dart'; then
    echo "self-test FAIL: a file that names pharmacy was left out of the commerce check" >&2
    return 1
  fi
  printf 'final label = "pharmacy";\n' > "$tmp/lib/dirty.dart"

  # Allowlist clears exactly the listed content, by content not line number.
  local allow="$tmp/allowlist.txt" remaining
  printf '%s  # fixture reason\n' "$(line_key "$(scan_terms "$PHARMACY_TERMS" "$tmp/lib" | grep dirty.dart | head -1)")" > "$allow"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan_terms "$PHARMACY_TERMS" "$tmp/lib" | grep dirty.dart)")"
  if [ -n "$remaining" ]; then
    echo "self-test FAIL: allowlisted line still reported" >&2
    return 1
  fi
  printf '%s  # fixture reason\n' "$(sed 's/^\([^:]*:\)[0-9]*/\1999/' "${allow%%  # *}")" > "$allow"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan_terms "$PHARMACY_TERMS" "$tmp/lib" | grep dirty.dart)")"
  if [ -n "$remaining" ]; then
    echo "self-test FAIL: moving an audited line broke the allowlist" >&2
    return 1
  fi
  printf 'final label = "pharmacy";\n' >> "$tmp/lib/dirty.dart"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan_terms "$PHARMACY_TERMS" "$tmp/lib" | grep dirty.dart)")"
  if [ -z "$remaining" ]; then
    echo "self-test FAIL: a second copy of an audited line was cleared" >&2
    return 1
  fi
  printf 'final label = "pharmacy";\n' > "$tmp/lib/dirty.dart"
  printf 'final label = "pharmacy"; // changed\n' > "$tmp/lib/dirty.dart"
  remaining="$(ALLOWLIST="$allow" filtered_hits "$(scan_terms "$PHARMACY_TERMS" "$tmp/lib" | grep dirty.dart)")"
  if [ -z "$remaining" ]; then
    echo "self-test FAIL: modified allowlisted line was cleared" >&2
    return 1
  fi
  printf 'final label = "pharmacy";\n' > "$tmp/lib/dirty.dart"

  # A reason is required on every entry.
  printf '%s\n' "$(line_key "$(scan_terms "$PHARMACY_TERMS" "$tmp/lib" | grep dirty.dart | head -1)")" > "$allow"
  if ALLOWLIST="$allow" allowlist_entries >/dev/null 2>&1; then
    echo "self-test FAIL: an entry without a reason was accepted" >&2
    return 1
  fi

  # An entry that clears nothing is stale and must be reported.
  printf 'lib/gone.dart:1:0000000000000000000000000000000000000000  # fixture reason\n' > "$allow"
  STALE_ENTRIES=""
  ALLOWLIST="$allow" filtered_hits "$(scan_terms "$PHARMACY_TERMS" "$tmp/lib" | grep dirty.dart)" >/dev/null
  if [ -z "$STALE_ENTRIES" ]; then
    echo "self-test FAIL: a stale allowlist entry was not reported" >&2
    return 1
  fi
  STALE_ENTRIES=""

  # The ARBs and the generated files are not word-scanned; a source file beside
  # them still is.
  printf '  String get pharmacyX => "صيدلية";\n' > "$tmp/lib/l10n/app_localizations_ar.dart"
  printf '{ "pharmacyX": "صيدلية" }\n' > "$tmp/lib/l10n/app_en.arb"
  printf 'final pharmacyLabel = "pharmacy";\n' > "$tmp/lib/l10n/source.dart"
  local derived_hits
  derived_hits="$(drop_derived "$(scan_terms "$PHARMACY_TERMS" "$tmp/lib/l10n")")"
  if printf '%s' "$derived_hits" | grep -q 'app_localizations_ar.dart\|app_en.arb'; then
    echo "self-test FAIL: a generated file or an ARB was word-scanned" >&2
    return 1
  fi
  if ! printf '%s' "$derived_hits" | grep -q 'source.dart'; then
    echo "self-test FAIL: dropping the derived files also dropped a source file" >&2
    return 1
  fi

  # A missing scan root must error, never report clean.
  if scan_terms 'pharmac' "$tmp/does-not-exist" 2>/dev/null; then
    echo "self-test FAIL: missing scan root did not error" >&2
    return 1
  fi
  printf 'final y = 2;\n' > "$tmp/lib/unreadable.dart"
  chmod 000 "$tmp/lib/unreadable.dart"
  if scan_terms 'pharmac' "$tmp/lib" 2>/dev/null; then
    echo "self-test FAIL: unreadable file did not error" >&2
    return 1
  fi
  chmod 644 "$tmp/lib/unreadable.dart"

  # The copy rule: a pharmacy ARB key used outside an allowed path fails, and
  # the same key used inside one does not.
  local repo="$tmp/repo"
  mkdir -p "$repo/lib/l10n" "$repo/lib/features" "$repo/lib/features/customer/home_services" "$repo/tool"
  printf '{ "pharmacyLicenseTitle": "x" }\n' > "$repo/lib/l10n/app_en.arb"
  printf 'class W { final t = l10n.pharmacyLicenseTitle; }\n' > "$repo/lib/features/customer/home_services/pharmacy_list.dart"
  printf 'class S { final t = l10n.pharmacyLicenseTitle; }\n' > "$repo/lib/features/sale.dart"
  printf '' > "$repo/tool/pharmacy_purge_guard_allowlist.txt"
  ( cd "$repo" && git init -q . && git add -A && git -c user.email=t@t -c user.name=t commit -qm fixture ) >/dev/null 2>&1
  local copy_out
  copy_out="$( cd "$repo" && export SCRIPT_DIR="$repo/tool" && export ALLOWLIST="$repo/tool/pharmacy_purge_guard_allowlist.txt" && ALLOWED_NAME_PATHS=("lib/features/customer/home_services/|fixture allowed directory") && pharmacy_copy_check 2>&1 )" || true
  if ! printf '%s' "$copy_out" | grep -q 'sale.dart'; then
    echo "self-test FAIL: a pharmacy ARB key used outside an allowed path was not reported" >&2
    return 1
  fi
  if printf '%s' "$copy_out" | grep -q 'pharmacy_list.dart'; then
    echo "self-test FAIL: the allowed directory was reported by the copy check" >&2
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
