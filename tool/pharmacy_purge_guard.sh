#!/usr/bin/env bash
# Fails if any pharmacy/medicine trace remains in the four Play-bound apps
# (customer, provider, driver, admin): sources, tests, l10n and assets.
# The Windows cashier (pos/) and the database (supabase/) are covered by
# their own removal work and are out of scope here.
#
# Scope is sources, not derivatives. The seven generated localizations files
# (lib/l10n/app_localizations*.dart) are excluded on purpose: each is produced
# from its ARB, the ARBs are scanned, so a pharmacy term cannot reach one
# without passing the ARB scan first. The exclusion is that PATH, not that
# filename: a file named app_localizations_*.dart anywhere else in the tree is
# scanned like any other, because nothing there is generated from an ARB. Scanning the derivatives added nothing but
# hashes that broke on every copy change, and they taught people to re-pin
# without looking. 434 of the 1128 audited entries existed only for those files.
#
# What replaces that coverage is a CI step, not a scan here: the workflow
# regenerates l10n and fails if lib/l10n disagrees with the ARBs, so a generated
# file cannot carry a term its ARB does not have and still reach a green run.
#
# WHICH TREE IS SCANNED. The file list is the index (`git ls-files`), and the
# contents are read from the working tree for those files (`git grep`). So the
# verdict is about the commit, not about whatever a checkout happens to have
# generated: pub get and build_runner cannot change it. The consequence to
# know: an untracked file is out of scope until it is added (`git add -N` is
# enough to bring it in). CI commits everything, so CI sees everything.
# Ignored files (*.g.dart) are out of scope by construction, which is right:
# they are generated from tracked sources that are scanned.
#
# Exceptions live in tool/pharmacy_purge_guard_exceptions.txt, named and
# reasoned, in four kinds (file, line, arb, arb-live). This script holds no
# list of its own: what is not written there is reported. Two rules make that
# file honest rather than a blanket:
#
#   1. A `file` exception is void the moment that file reaches an ordering
#      surface. The guard scans every `file` target for one and fails on the
#      file, whatever the exception says.
#   2. An exception that stops describing the tree fails the guard: a `file`
#      target that no longer exists, a `line` fragment that matches no line, an
#      `arb` key no locale line carries, an `arb-live` rule that clears
#      nothing. Drift becomes a red run instead of a quiet widening.
#
# A pharmacy-named file outside the exceptions also fails, even if its contents
# say nothing about pharmacy: that is what a resurrected feature looks like
# before its first line of code.
#
# The check reads code, not prose or evidence: comment-only lines are skipped
# (a comment cannot reach money, and these comments tend to say what is absent)
# and files under test/ are not checked at all (a test can only assert).
#
# THE ORDERING-SURFACE CHECK IS A HEURISTIC, NOT A PROOF. It matches the words
# in ORDERING, and a term list can only catch the spellings on it. A catalogue
# reached through a name with none of those words - a `merchantListProvider`
# that happens to list products - passes. Read it as a tripwire on the obvious
# shapes (a price, a cart, an order, a catalogue, a wallet, a refund), which is
# what it is, and not as a guarantee that a licence page cannot take money.
#
# Exit codes: 0 clean, 1 a trace was found, 2 the scan or the exception file
# could not be read (never reported as clean).

set -uo pipefail

SELF="${BASH_SOURCE[0]}"
SCRIPT_DIR="$(cd "$(dirname "$SELF")" && pwd)"
EXCEPTIONS="${EXCEPTIONS:-$SCRIPT_DIR/pharmacy_purge_guard_exceptions.txt}"

# English and Arabic pharmacy/medicine terms. Kept deliberately wide: a false
# positive costs a review, a false negative ships a Play rejection. `drug` is
# left unbounded on purpose, so drug, drugs, drug_name, Drug, DRUGS, drugName,
# drugId and drugstore all match - in Dart camelCase is the idiomatic spelling.
# The price is that the Polish "drugi/drugiej" (second) in app_pl.arb matches
# too; those three lines are named in the exceptions file rather than narrowed
# away, because narrowing here traded English coverage for Polish quiet.
TERMS='pharmac|صيدل|دواء|أدوية|دوائي|drug|medicine|medication|dosage|prescription|active_ingredient'

# What a licence page must never reach: money. A price, a cart, an order, a
# product catalogue, a wallet, a refund, a commission, a fee. Checked on every
# `file` exception target, in two passes:
#
#   A. whole words, any case, optional plural - total, ORDERS, order_id,
#      merchantProducts, .price, sku:, fees.
#   B. camelCase continuations, case-sensitive - a stem followed by a capital,
#      so orderProvider, ordersProvider, cartProvider, productProvider,
#      productsProvider, menuProvider, totalsFor, productId and createOrder are
#      all money.
#
# Pass B is case-sensitive on purpose. Under -i the [A-Z] in that rule folds to
# any letter and the rule stops meaning anything - the same reason the drug
# term is handled with a named Polish exception instead of a narrowed pattern.
#
# Two stems are ordinary UI words as well as money words, so pass B stays
# quiet on a single innocent continuation word: menuItems is a popup menu and
# totalCount is a length, while menuProvider and totalsFor are money.
# ORDERING_UI holds single words only, so a longer name is money by this rule
# even when it reads as UI - menuItemBuilder, menuItemsList and totalRowCount
# all flag, and a reviewer who disagrees with one of them says so in the
# exceptions file rather than here.
ORDERING_MONEY='price|pricing|amount|cart|checkout|payment|paid|fee|invoice|payout|refund|wallet|balance|commission|discount|coupon|currency|sku|quantity|settlement|catalog|product|inventory|stock|revenue|ledger|transaction|voucher|credit|tip'
ORDERING_AMBIGUOUS='total|menu'
ORDERING_TOKENS='itemprice|unitprice|lineitem|orderitem|cartitem|subtotal|grandtotal|ordertotal|totalamount|productid|productname|productcatalog|merchantproducts|walletbalance|refundrequest|commissionrate|discountpercent|couponcode|currencycode|settlementid|orderid|createorder|placeorder|topup'
ORDERING_UI='Items|Item|Builder|Button|Count|Style|Entry|Anchor|Tile|Card|Sheet|Bar|Icon|Text|Title|Label|Widget|Child|Children|Row|Column|View|Page|Dialog|Avatar|Image|Chip|Badge|Panel|Overlay|Tooltip|Snack|Slider|Switch|Checkbox|Divider|Trailing|Leading|OnTap|Align|Color|Size|Spacing|Padding|Height|Width|List|Grid|Menu'

# A stem counts when it stands on its own: at the start of the line or after a
# separator, and at the end of the line or before one. `_` is a separator here
# even though GNU \b counts it as a word character - the Supabase column and
# RPC-parameter spelling is snake_case, so order_id, p_order_id, unit_price,
# sub_total, total_amount, order_status, pharmacy_orders, price_usd,
# wallet_balance and select('order_id') are all money, and \b sees none of
# them.
ORDERING_LEFT='(^|[^A-Za-z0-9])'
ORDERING_RIGHT='([^A-Za-z0-9]|$)'

# Pass A: whole words, any case, plurals. One shape is not money and has to be
# exempt by name: the query builder's sort, `.order('created_at')`, where a dot
# is followed by order and then a paren. That exemption is the call and nothing
# wider - a bare member reference is how a Dart page holds an order
# (`widget.order`, `this.order`, `payload.order_id`, `notification.order`), so
# a dot alone must not exempt anything. Written without a lookahead, which ERE
# does not have: the third alternative takes a dotted `order` only when what
# follows is not a paren.
ORDERING_WORDS="($ORDERING_LEFT($ORDERING_MONEY|$ORDERING_AMBIGUOUS|$ORDERING_TOKENS)(s|es)?$ORDERING_RIGHT)|((^|[^A-Za-z0-9.])order(s|es)?$ORDERING_RIGHT)|(\.order(s|es)?([^A-Za-z0-9(]|$))"
# Pass B: camelCase continuations, case-sensitive, in two halves so the
# ambiguous stems can be filtered by continuation. Each stem is written with a
# first-letter case class ([Pp]rice) rather than relying on -i, because -i would
# fold the [A-Z] continuation test as well and the rule would stop meaning
# anything. That is what catches merchantProductsProvider as well as
# productProvider.
first_class() {
  # price -> [Pp]rice
  local w="$1" f="${1:0:1}" u
  u="$(printf '%s' "$f" | tr '[:lower:]' '[:upper:]')"
  printf '[%s%s]%s' "$f" "$u" "${w:1}"
}

camel_alternation() {
  # "price|cart" -> ([Pp]rice|[Cc]art)
  local list="$1" w out=""
  local IFS='|'
  for w in $list; do
    out+="${out:+|}$(first_class "$w")"
  done
  printf '%s' "$out"
}

capital_alternation() {
  # "price|cart" -> (Price|Cart), for the half of pass B that has to sit
  # inside a camelCase identifier (merchantProducts, walletBalance).
  local list="$1" w cap out=""
  local IFS='|'
  for w in $list; do
    cap="$(printf '%s' "${w:0:1}" | tr '[:lower:]' '[:upper:]')${w:1}"
    out+="${out:+|}$cap"
  done
  printf '%s' "$out"
}

# Pass B has two halves, because a stem can start a word (orderProvider) or
# sit inside an identifier (merchantProductsProvider). Requiring a non-letter
# before the stem keeps "borderRadius" out of it - the stem there is "order"
# inside a word - while the capital-first half still catches the identifier
# case, where the stem is preceded by a lowercase letter but begins a word.
ORDERING_CAMEL_MONEY="((^|[^A-Za-z])($(camel_alternation "$ORDERING_MONEY|order"))(s|es)?[A-Z])|([a-z]($(capital_alternation "$ORDERING_MONEY|order"))(s|es)?[A-Z])"
ORDERING_CAMEL_AMBIGUOUS="((^|[^A-Za-z])($(camel_alternation "$ORDERING_AMBIGUOUS"))(s|es)?[A-Z][A-Za-z]*)|([a-z]($(capital_alternation "$ORDERING_AMBIGUOUS"))(s|es)?[A-Z][A-Za-z]*)"
# The token itself, without the character that had to precede it: this is what
# the continuation filter reads, so "pMenuButton" arrives as "MenuButton" and
# " totalCount" as "totalCount".
ORDERING_AMBIGUOUS_TOKEN="($(camel_alternation "$ORDERING_AMBIGUOUS"))(s|es)?[A-Z][A-Za-z]*"

SCAN_ROOTS=(lib test assets)

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

is_git() {
  git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1
}

# collect_hits ROOT [PATHS...] -> `path:line:content` for every TERMS hit.
# Prints nothing when there is no hit. Returns 2 on a scan error (a missing
# root, an unreadable file): an incomplete scan must never report clean.
collect_hits() {
  local root="$1"; shift
  local -a paths=("$@")
  local p errf out rc
  for p in "${paths[@]}"; do
    if [ ! -e "$root/$p" ]; then
      echo "pharmacy purge guard: scan root '$p' does not exist" >&2
      return 2
    fi
  done
  errf="$(mktemp)"
  if is_git "$root"; then
    out="$(cd "$root" && git grep -nHiE "$TERMS" -- "${paths[@]}" 2>"$errf")"
    rc=$?
  else
    out="$(cd "$root" && grep -rniE "$TERMS" "${paths[@]}" 2>"$errf")"
    rc=$?
  fi
  if [ "$rc" -ge 2 ]; then
    echo "pharmacy purge guard: scan error, refusing to report clean:" >&2
    cat "$errf" >&2
    rm -f "$errf"
    return 2
  fi
  rm -f "$errf"
  printf '%s' "$out"
}

# pattern_hits ROOT PATTERN PATH [i|s] -> hits for one file, same contract.
# The third argument picks case-insensitive (default) or case-sensitive.
pattern_hits() {
  local root="$1" pattern="$2" path="$3" cs="${4:-i}"
  local flag="-nHE"
  local errf out rc
  [ "$cs" = "i" ] && flag="-nHiE"
  errf="$(mktemp)"
  if is_git "$root"; then
    out="$(cd "$root" && git grep $flag "$pattern" -- "$path" 2>"$errf")"
    rc=$?
  else
    out="$(cd "$root" && grep $flag "$pattern" "$path" 2>"$errf")"
    rc=$?
  fi
  if [ "$rc" -ge 2 ]; then
    echo "pharmacy purge guard: scan error on '$path', refusing to report clean:" >&2
    cat "$errf" >&2
    rm -f "$errf"
    return 2
  fi
  rm -f "$errf"
  printf '%s' "$out"
}

# ordering_hits ROOT PATH -> the ordering surface in one file, both passes.
# A line survives when it matches pass A, or pass B for a money stem, or pass B
# for an ambiguous stem with a continuation that is not ordinary UI.
ordering_hits() {
  local root="$1" path="$2"
  local raw line content tok cont keep
  raw="$(pattern_hits "$root" "$ORDERING_WORDS" "$path" i)" || return 2
  local camel
  camel="$(pattern_hits "$root" "$ORDERING_CAMEL_MONEY|$ORDERING_CAMEL_AMBIGUOUS" "$path" s)" || return 2
  [ -n "$camel" ] && raw="$raw"$'\n'"$camel"
  [ -z "$raw" ] && return 0
  # A line can match pass A and pass B, so the raw list can carry it twice;
  # awk keeps the first of each, in order.
  {
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    content="${line#*:}"
    content="${content#*:}"
    # A comment cannot reach money, and the comments around these surfaces
    # tend to say what is absent ("no products and no prices"). The check is
    # about code paths, so comment-only lines are not a surface.
    # Known and accepted false negative: a line that begins with // inside a
    # multi-line string literal is skipped as if it were a comment. It is a
    # string and not a code path, so the surface is still absent; telling the
    # two apart means parsing Dart, which is a different tool and a worse guard.
    case "$(trim "$content")" in
      '//'*) continue ;;
    esac
    if grep -qiE "$ORDERING_WORDS" <<< "$content"; then
      printf '%s\n' "$line"
      continue
    fi
    if grep -qE "$ORDERING_CAMEL_MONEY" <<< "$content"; then
      printf '%s\n' "$line"
      continue
    fi
    keep=0
    while IFS= read -r tok; do
      [ -z "$tok" ] && continue
      cont="$tok"
      case "$cont" in
        [Tt]otal*) cont="${cont#[Tt]otal}" ;;
        [Mm]enu*) cont="${cont#[Mm]enu}" ;;
      esac
      cont="${cont#s}"
      if ! grep -qE "^($ORDERING_UI)$" <<< "$cont"; then
        keep=1
        break
      fi
    done < <(grep -oE "$ORDERING_AMBIGUOUS_TOKEN" <<< "$content")
    [ "$keep" -eq 1 ] && printf '%s\n' "$line"
  done <<< "$raw"
  } | awk '!seen[$0]++'
  return 0
}

# list_paths ROOT -> every tracked (or present) path under the scan roots.
list_paths() {
  local root="$1"; shift
  if is_git "$root"; then
    (cd "$root" && git ls-files -- "$@")
  else
    (cd "$root" && find "$@" -type f 2>/dev/null | sed 's|^\./||' | sort)
  fi
}

drop_derived() {
  # Drops hits inside the generated localizations files. See the header: the
  # ARB is the source and is scanned; these files are derived from it.
  #
  # The path is matched, not the basename. Matching the basename meant a file
  # called app_localizations_something.dart anywhere in the tree - a test
  # fixture, an asset, a page under another directory - was dropped from the
  # hits as if it were generated, and nothing said so. The exclusion belongs to
  # the directory the generator writes to, and to nothing else.
  local hits="$1" line out=""
  [ -z "$hits" ] && return 0
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    case "${line%%:*}" in
      lib/l10n/app_localizations*.dart) continue ;;
    esac
    out+="$line"$'\n'
  done <<< "$hits"
  printf '%s' "$out"
}

# --- exception file -----------------------------------------------------------

FILE_EXC=()
FILE_SEEN=()
LINE_PATH=()
LINE_FRAG=()
LINE_NEED=()
LINE_SEEN=()
ARB_KEY=()
ARB_SEEN=()
ARB_RE=()

load_exceptions() {
  local f="$1" line kind rest left frag path cnt
  if [ ! -f "$f" ]; then
    echo "pharmacy purge guard: exception file '$f' does not exist" >&2
    return 2
  fi
  FILE_EXC=(); FILE_SEEN=(); LINE_PATH=(); LINE_FRAG=(); LINE_NEED=(); LINE_SEEN=()
  ARB_KEY=(); ARB_SEEN=(); ARB_RE=()
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      ''|'#'*) continue ;;
    esac
    kind="${line%% *}"
    rest="$(trim "${line#* }")"
    case "$kind" in
      file)
        FILE_EXC+=("$rest")
        FILE_SEEN+=("0")
        ;;
      arb)
        ARB_KEY+=(""$rest"")
        ARB_SEEN+=("0")
        ;;
      arb-live)
        ARB_RE+=("$rest")
        ;;
      line)
        if [[ "$rest" != *' :: '* ]]; then
          echo "pharmacy purge guard: malformed line entry (needs 'path [xN] :: fragment'): $line" >&2
          return 2
        fi
        left="$(trim "${rest%% :: *}")"
        frag="${rest#* :: }"
        path="${left%% *}"
        cnt=1
        if [ "$left" != "$path" ]; then
          cnt="$(trim "${left#* }")"
          cnt="${cnt#x}"
          case "$cnt" in
            ''|*[!0-9]*)
              echo "pharmacy purge guard: malformed count in line entry: $line" >&2
              return 2
              ;;
          esac
        fi
        LINE_PATH+=("$path")
        LINE_FRAG+=("$frag")
        LINE_NEED+=("$cnt")
        LINE_SEEN+=("0")
        ;;
      *)
        echo "pharmacy purge guard: unknown exception kind '$kind': $line" >&2
        return 2
        ;;
    esac
  done < "$f"
}

# file_exc_index PATH -> the index of PATH in FILE_EXC, or -1. The index is
# what carries FILE_SEEN, so a `file` entry that cleared nothing can be named.
file_exc_index() {
  local p="$1" i
  for i in "${!FILE_EXC[@]}"; do
    [ "${FILE_EXC[$i]}" = "$p" ] && { printf '%s' "$i"; return 0; }
  done
  printf '%s' "-1"
}

# The identifiers a wholesale-excepted file reaches by member access:
# `l10n.pharmacyLicenseTitle` contributes pharmacyLicenseTitle. Only `file`
# targets count - wiring files are line-excepted one line at a time, and a
# licence key mentioned in one of them is not evidence that the copy is used.
build_member_access_words() {
  local root="$1" f
  while IFS= read -r f; do
    [ -z "$f" ] && continue
    [ -f "$root/$f" ] && grep -oE '\.[A-Za-z0-9_]+' "$root/$f"
  done < <(printf '%s\n' ${FILE_EXC[@]+"${FILE_EXC[@]}"}) \
    | sed 's/^\.//' \
    | sort -u
}

arb_key_of() {
  # `  "pharmacyLicenseTitle": "…",` -> pharmacyLicenseTitle (a leading @ is
  # dropped: @key is the metadata line of key).
  printf '%s' "$1" | sed -nE 's/^[[:space:]]*"@?([A-Za-z0-9_]+)".*/\1/p'
}

# --- the guard ----------------------------------------------------------------

run_guard() {
  local root="$1" exc="$2"
  local hits line path content key re i e matched fidx
  local -a problems=()
  local cleared_file=0 cleared_line=0 cleared_arb=0

  load_exceptions "$exc" || return 2
  hits="$(collect_hits "$root" "${SCAN_ROOTS[@]}")" || return 2
  hits="$(drop_derived "$hits")"

  local members
  members="$(mktemp)"
  build_member_access_words "$root" > "$members"

  # 1. A pharmacy-named file outside the reviewed exceptions. This catches a
  #    resurrected feature by its file name, before its contents matter.
  local p fidx
  while IFS= read -r p; do
    [ -z "$p" ] && continue
    if grep -qiE "$TERMS" <<< "$p"; then
      fidx="$(file_exc_index "$p")"
      if [ "$fidx" -lt 0 ]; then
        problems+=("pharmacy-named file outside the reviewed exceptions: $p")
      else
        FILE_SEEN[$fidx]=$(( ${FILE_SEEN[$fidx]} + 1 ))
      fi
    fi
  done < <(list_paths "$root" "${SCAN_ROOTS[@]}")

  # 2. Every term hit: cleared by a named exception, or reported.
  if [ -n "$hits" ]; then
    while IFS= read -r line; do
      [ -z "$line" ] && continue
      path="${line%%:*}"
      content="${line#*:}"
      content="${content#*:}"

      if [ "$(file_exc_index "$path")" -ge 0 ]; then
        fidx="$(file_exc_index "$path")"
        FILE_SEEN[$fidx]=$(( ${FILE_SEEN[$fidx]} + 1 ))
        cleared_file=$((cleared_file + 1))
        continue
      fi

      if [[ "$path" == lib/l10n/*.arb ]]; then
        key="$(arb_key_of "$content")"
        if [ -n "$key" ]; then
          # An explicit key: the copy is used somewhere other than a file
          # exception, and the entry says where.
          for i in "${!ARB_KEY[@]}"; do
            if [ "$key" = "${ARB_KEY[$i]}" ]; then
              ARB_SEEN[$i]=$(( ${ARB_SEEN[$i]} + 1 ))
              cleared_arb=$((cleared_arb + 1))
              continue 2
            fi
          done
          # A licence-workflow key that a wholesale-excepted file reaches by
          # member access: copy in use, not copy left behind.
          for re in ${ARB_RE[@]+"${ARB_RE[@]}"}; do
            if grep -qE "$re" <<< "$key"; then
              if grep -qxF -- "$key" "$members" 2>/dev/null; then
                cleared_arb=$((cleared_arb + 1))
                continue 2
              fi
            fi
          done
        fi
      fi

      matched=0
      for i in "${!LINE_PATH[@]}"; do
        [ "${LINE_PATH[$i]}" = "$path" ] || continue
        if [[ "$content" == *"${LINE_FRAG[$i]}"* ]]; then
          if [ "${LINE_SEEN[$i]}" -lt "${LINE_NEED[$i]}" ]; then
            LINE_SEEN[$i]=$(( ${LINE_SEEN[$i]} + 1 ))
            cleared_line=$((cleared_line + 1))
            matched=1
            break
          fi
        fi
      done
      [ "$matched" -eq 1 ] && continue

      problems+=("unreviewed pharmacy term: $line")
    done <<< "$hits"
  fi

  # 3. Exceptions that no longer describe the tree.
  for i in "${!FILE_EXC[@]}"; do
    e="${FILE_EXC[$i]}"
    if [ ! -f "$root/$e" ]; then
      problems+=("stale exception: file '$e' does not exist (delete the entry, or restore the file)")
    elif [ "${FILE_SEEN[$i]}" -eq 0 ]; then
      problems+=("stale exception: file '$e' cleared nothing - it holds no pharmacy term and its name has none, so the entry grants nothing (delete it)")
    fi
  done
  for i in "${!LINE_PATH[@]}"; do
    if [ "${LINE_SEEN[$i]}" -ne "${LINE_NEED[$i]}" ]; then
      problems+=("stale exception: '${LINE_FRAG[$i]}' matched ${LINE_SEEN[$i]}/${LINE_NEED[$i]} line(s) in ${LINE_PATH[$i]} (the line changed or went away)")
    fi
  done
  for i in "${!ARB_KEY[@]}"; do
    if [ "${ARB_SEEN[$i]}" -eq 0 ]; then
      problems+=("stale exception: arb key '${ARB_KEY[$i]}' is on no locale line (delete the entry)")
    fi
  done
  if [ "${#ARB_RE[@]}" -gt 0 ] && [ "$cleared_arb" -eq 0 ]; then
    problems+=("stale exception: arb-live rule(s) cleared nothing")
  fi

  # 4. The ordering-surface check: a `file` exception is void the moment the
  #    file it covers can price, cart, order, list a product or move money.
  local found
  for e in ${FILE_EXC[@]+"${FILE_EXC[@]}"}; do
    [ -f "$root/$e" ] || continue
    # A test cannot take money; it can only assert. The model shape test names
    # price, product_id, stock and cart precisely to prove the model carries
    # none of them, and a tripwire that fires on that evidence would punish
    # the proof instead of the defect.
    case "$e" in
      test/*) continue ;;
    esac
    found="$(ordering_hits "$root" "$e")" || { rm -f "$members"; return 2; }
    if [ -n "$found" ]; then
      problems+=("ordering surface in an excepted licence file - the exception is void: $e")
      while IFS= read -r line; do
        [ -z "$line" ] && continue
        problems+=("    $line")
      done <<< "$found"
    fi
  done

  rm -f "$members"

  if [ "${#problems[@]}" -gt 0 ]; then
    echo "FAIL: pharmacy purge guard found problems:"
    local q
    for q in "${problems[@]}"; do
      echo "  $q"
    done
    echo
    echo "  A licence page that can take money is not a licence page. A new pharmacy"
    echo "  ordering surface is the thing this guard exists to stop."
    echo "  Reviewed exceptions live in $(basename "$exc"); see its header before editing."
    return 1
  fi

  echo "pharmacy purge guard: clean"
  echo "  ${cleared_file} hit(s) inside ${#FILE_EXC[@]} named file exception(s) (no ordering surface found in the files checked - test/ entries are skipped, because a test can only assert)"
  echo "  ${cleared_line} hit(s) on named wiring lines"
  echo "  ${cleared_arb} locale line(s) of pharmacy copy (${#ARB_KEY[@]} named key(s), ${#ARB_RE[@]} live-copy rule(s))"
  echo "  $((${#FILE_EXC[@]} + ${#LINE_PATH[@]} + ${#ARB_KEY[@]} + ${#ARB_RE[@]})) exception(s), each with a reason"
  return 0
}

# --- self-test ----------------------------------------------------------------
#
# Builds fixture trees and runs this same script against them, so the cases
# exercise the real path (scan, exception file, ordering check, stale checks)
# rather than a helper that might agree with itself. One case is a real git
# repository, so the git grep / git ls-files path is covered too.

# NOTE for anyone editing this file: the script runs under `set -o pipefail`,
# so `printf ... | grep -q` is a race - grep exits on the first match, printf
# takes SIGPIPE, and the pipeline reports 141 although the pattern was found.
# Use a herestring (`grep -q pattern <<< "$value"`) or a case match instead.
ST_FAILED=0
st_case() { printf '  - %s\n' "$1"; }
st_ok() { printf '    ok: %s\n' "$1"; }
st_fail() {
  printf '    FAIL: %s\n' "$1" >&2
  printf '%s\n' "$2" | sed 's/^/      /' >&2
  ST_FAILED=1
}

# st_run ROOT EXC -> sets ST_OUT, ST_RC
st_run() {
  ST_OUT="$(bash "$SELF" --root "$1" --exceptions "$2" 2>&1)"
  ST_RC=$?
}

# st_expect NAME EXPECTED_RC ROOT EXC [SUBSTRING...]
st_expect() {
  local name="$1" want="$2" root="$3" exc="$4"; shift 4
  st_case "$name"
  st_run "$root" "$exc"
  if [ "$ST_RC" -ne "$want" ]; then
    st_fail "$name: exit $ST_RC, wanted $want" "$ST_OUT"
    return 1
  fi
  local s
  for s in "$@"; do
    case "$ST_OUT" in
      *"$s"*) ;;
      *)
        st_fail "$name: output does not mention '$s'" "$ST_OUT"
        return 1
        ;;
    esac
  done
  st_ok "$name"
  return 0
}

self_test() {
  local tmp tree exc
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "chmod -R u+rwx '$tmp' 2>/dev/null; rm -rf '$tmp'" EXIT

  tree="$tmp/tree"
  exc="$tmp/exceptions.txt"
  mkdir -p "$tree/lib/features/provider/merchant/presentation/pages" \
           "$tree/lib/features/admin/presentation/pages" \
           "$tree/lib/features/admin" \
           "$tree/lib/l10n" \
           "$tree/test/features/provider/merchant" \
           "$tree/assets"

  local mpage="$tree/lib/features/provider/merchant/presentation/pages/merchant_pharmacy_license_page.dart"
  local apage="$tree/lib/features/admin/presentation/pages/admin_pharmacy_licenses_page.dart"
  local tfile="$tree/test/features/provider/merchant/pharmacy_license_doors_test.dart"

  printf '%s\n' \
    "// The shop submits its pharmacy licence proof for review." \
    "const title = 'Pharmacy license';" \
    "Future<void> submit() => client.rpc('submit_pharmacy_license');" \
    "final t = l10n.pharmacyLicenseTitle;" \
    > "$mpage"
  printf '%s\n' \
    "// Admin review of submitted pharmacy licences." \
    "const label = 'مراجعة تراخيص الصيدليات';" \
    "Future<void> decide() => client.rpc('decide_pharmacy_license');" \
    > "$apage"
  printf '%s\n' \
    "// Doors test for the pharmacy licence pages." \
    "void main() { test('submits a pharmacy licence', () {}); }" \
    > "$tfile"
  printf '%s\n' \
    "// admin shell" \
    "        path: '/admin/pharmacy-licenses'," \
    "        icon: Icons.local_pharmacy_rounded," \
    > "$tree/lib/features/admin/admin_shell.dart"
  printf '%s\n' \
    "{" \
    '  "pharmacyLicenseTitle": "عنوان ترخيص الصيدلية",' \
    '  "@pharmacyLicenseTitle": {"description": "title"},' \
    '  "pharmacyLicenseOpen": "افتح ترخيص الصيدلية",' \
    '  "unrelatedCopy": "شكرا",' \
    "}" \
    > "$tree/lib/l10n/app_ar.arb"
  # Polish "drugi/drugiej" (second) is not a pharmacy term: one named line.
  printf '%s\n' \
    "{" \
    '  "handoffWaitingOther": "Czekam na potwierdzenie drugiej strony.",' \
    "}" \
    > "$tree/lib/l10n/app_pl.arb"

  printf '%s\n' \
    "# fixture exceptions" \
    "file lib/features/provider/merchant/presentation/pages/merchant_pharmacy_license_page.dart" \
    "file lib/features/admin/presentation/pages/admin_pharmacy_licenses_page.dart" \
    "file test/features/provider/merchant/pharmacy_license_doors_test.dart" \
    "line lib/features/admin/admin_shell.dart :: path: '/admin/pharmacy-licenses'," \
    "line lib/features/admin/admin_shell.dart :: icon: Icons.local_pharmacy_rounded," \
    "line lib/l10n/app_pl.arb :: \"handoffWaitingOther\"" \
    "arb pharmacyLicenseOpen" \
    "arb-live ^@?(pharmacyLicense[A-Za-z0-9]+)\$" \
    > "$exc"

  echo "pharmacy purge guard: self-test"

  # --- the baseline: the reviewed licence workflow is clean -----------------
  st_expect "reviewed licence pages, wiring and Polish line are clean" 0 "$tree" "$exc"

  # --- the ordering surface: the whole point of the file exceptions ---------
  local -a surfaces=(
    "final o = widget.order;"
    "final o = this.order;"
    "final o = payload.order;"
    "final o = booking.order;"
    "final id = payload.order_id;"
    "final o = x.order;"
    "final price = row['price'] as num;"
    "final cart = <String>[]; addToCart(item);"
    "await client.from('orders').insert(orderRow);"
    "ref.watch(merchantProductsProvider);"
    "final total = checkout.payment.amount;"
    "final w = ref.watch(walletBalanceProvider);"
    "final r = ref.watch(refundRequestProvider);"
    "final c = commissionRate * discountPercent;"
    "final code = couponCode; final cur = currencyCode;"
    "final s = sku; final q = quantity; final x = settlementId;"
    "ref.watch(orderProvider);"
    "ref.watch(ordersProvider);"
    "ref.watch(cartProvider);"
    "ref.watch(productProvider);"
    "ref.watch(productsProvider);"
    "ref.watch(menuProvider);"
    "totalsFor(items);"
    "await createOrder(row);"
    "final id = productId;"
  )
  local s n=0
  for s in "${surfaces[@]}"; do
    n=$((n + 1))
    printf '%s\n' "$s" >> "$mpage"
    st_expect "money surface #$n in an excepted licence page fails: $s" 1 "$tree" "$exc" \
      "ordering surface" "$(basename "$mpage")"
    sed -i '$d' "$mpage"
  done

  # --- the snake_case spellings: Supabase columns and RPC parameters -------
  # A whole-word rule with \b counts `_` as a word character, so every one of
  # these is invisible to it. They are the spellings the query strings in this
  # repo actually use.
  local -a snake=(
    "final id = row['order_id'];"
    "final id = row['p_order_id'];"
    "final p = unit_price;"
    "final t = sub_total;"
    "final t = total_amount;"
    "final s = order_status;"
    "final p = price_usd;"
    "final b = wallet_balance;"
    "await client.from('pharmacy_orders').select('order_id');"
  )
  n=0
  for s in "${snake[@]}"; do
    n=$((n + 1))
    printf '%s\n' "$s" >> "$mpage"
    st_expect "snake_case money #$n in an excepted licence page fails: $s" 1 "$tree" "$exc" \
      "ordering surface" "$(basename "$mpage")"
    sed -i '$d' "$mpage"
  done

  # --- and the false positives that would otherwise widen the exception -----
  local -a innocent=(
    "ListView.builder(itemBuilder: (c, i) => Text('\$i'), itemCount: 3);"
    "PopupMenuButton<String>(itemBuilder: (c) => const []);"
    "menuItems: const [],"
    "await client.from('pharmacy_licenses').select().order('submitted_at');"
    "final rows = await repo.orders(limit: 5);"
    "final rows = await repo.orders();"
    "final totalCount = rows.length;"
    "borderRadius: BorderRadius.circular(12),"
    "final border = const BorderSide.none;"
  )
  for s in "${innocent[@]}"; do
    printf '%s\n' "$s" >> "$mpage"
    st_expect "not money, stays clean: $s" 0 "$tree" "$exc"
    sed -i '$d' "$mpage"
  done

  # --- a comment or a test naming money is evidence, not a surface ---------
  printf '%s\n' '  // prices and ordering stay with the pharmacy, not here' >> "$mpage"
  st_expect "a comment naming prices in an excepted page stays clean" 0 "$tree" "$exc"
  sed -i '$d' "$mpage"

  printf '%s\n' \
    "  final row = {'price': 12.5, 'product_id': 'x', 'cart': <dynamic>[]};" \
    >> "$tfile"
  st_expect "a test naming price, product_id and cart stays clean" 0 "$tree" "$exc"
  sed -i '$d' "$tfile"

  # --- copy nothing uses is dead copy, and dead copy fails -------------------
  sed -i 's|  "unrelatedCopy"|  "pharmacyLicenseOrphan": "نص قديم",\n  "unrelatedCopy"|' \
    "$tree/lib/l10n/app_ar.arb"
  st_expect "a licence key no excepted file reaches is reported, not cleared" 1 "$tree" "$exc" \
    "pharmacyLicenseOrphan"
  sed -i '/pharmacyLicenseOrphan/d' "$tree/lib/l10n/app_ar.arb"

  # --- an explicit arb key that is on no line is stale ----------------------
  sed -i '/"pharmacyLicenseOpen"/d' "$tree/lib/l10n/app_ar.arb"
  st_expect "a named arb key that left the locale files is stale" 1 "$tree" "$exc" \
    "stale exception: arb key"
  sed -i 's|  "unrelatedCopy"|  "pharmacyLicenseOpen": "افتح",\n  "unrelatedCopy"|' \
    "$tree/lib/l10n/app_ar.arb"

  # --- camelCase and the words a bounded drug pattern lost ------------------
  mkdir -p "$tree/lib/features/customer"
  printf '%s\n' "final drugName = 'amoxicillin';" > "$tree/lib/features/customer/notes_page.dart"
  st_expect "drugName in an unreviewed file is reported" 1 "$tree" "$exc" "notes_page.dart"
  printf '%s\n' "final store = 'drugstore';" > "$tree/lib/features/customer/notes_page.dart"
  st_expect "drugstore in an unreviewed file is reported" 1 "$tree" "$exc" "notes_page.dart"
  rm -f "$tree/lib/features/customer/notes_page.dart"

  # --- a pharmacy ordering surface in a brand-new file ----------------------
  mkdir -p "$tree/lib/features/customer/pharmacy"
  printf '%s\n' "final x = 1;" > "$tree/lib/features/customer/pharmacy/checkout_page.dart"
  st_expect "a new pharmacy-named page fails even with innocent contents" 1 "$tree" "$exc" \
    "pharmacy-named file outside the reviewed exceptions" "checkout_page.dart"
  rm -rf "$tree/lib/features/customer/pharmacy"

  printf '%s\n' "// pharmacy ordering, resurrected" > "$tree/lib/features/customer/promo_page.dart"
  st_expect "a new pharmacy term in an unreviewed file is reported" 1 "$tree" "$exc" \
    "unreviewed pharmacy term" "promo_page.dart"
  rm -f "$tree/lib/features/customer/promo_page.dart"

  # --- a pharmacy word in a file that is only line-excepted -----------------
  printf '%s\n' "// pharmacy stock screen" >> "$tree/lib/features/admin/admin_shell.dart"
  st_expect "a line-excepted file cannot smuggle a new pharmacy line" 1 "$tree" "$exc" \
    "unreviewed pharmacy term" "admin_shell.dart"
  sed -i '$d' "$tree/lib/features/admin/admin_shell.dart"

  # --- stale exceptions -----------------------------------------------------
  sed -i "s|path: '/admin/pharmacy-licenses',|path: '/admin/licences',|" \
    "$tree/lib/features/admin/admin_shell.dart"
  st_expect "editing a reviewed wiring line makes its entry stale" 1 "$tree" "$exc" \
    "stale exception"
  sed -i "s|path: '/admin/licences',|path: '/admin/pharmacy-licenses',|" \
    "$tree/lib/features/admin/admin_shell.dart"

  printf '%s\n' "file lib/features/admin/gone_page.dart" >> "$exc"
  st_expect "an exception naming a deleted file is stale" 1 "$tree" "$exc" "stale exception"
  sed -i '/gone_page.dart/d' "$exc"

  # --- a file exception that clears nothing grants nothing ------------------
  # The plantable case: an entry for a real file with no pharmacy term in it
  # and no pharmacy word in its name. It cannot false-fail, because such an
  # entry grants nothing - it only waits for a term to arrive.
  printf '%s\n' "final x = 1;" > "$tree/lib/features/customer/places_page.dart"
  printf '%s\n' "file lib/features/customer/places_page.dart" >> "$exc"
  st_expect "a file exception that cleared nothing is stale" 1 "$tree" "$exc" \
    "cleared nothing" "places_page.dart"
  sed -i '/places_page.dart/d' "$exc"

  # The same file, pharmacy-named: the entry clears the name, so it stands.
  mv "$tree/lib/features/customer/places_page.dart" \
     "$tree/lib/features/customer/pharmacy_places_page.dart"
  printf '%s\n' "file lib/features/customer/pharmacy_places_page.dart" >> "$exc"
  st_expect "a pharmacy-named file with innocent contents is cleared by its entry" 0 "$tree" "$exc"
  sed -i '/pharmacy_places_page.dart/d' "$exc"
  rm -f "$tree/lib/features/customer/pharmacy_places_page.dart"

  # --- generated localizations stay out of scope ---------------------------
  printf '%s\n' '  String get pharmacyTitle => "صيدلية";' \
    > "$tree/lib/l10n/app_localizations_ar.dart"
  st_expect "a generated localizations file is still skipped" 0 "$tree" "$exc"
  rm -f "$tree/lib/l10n/app_localizations_ar.dart"

  # --- the exclusion is the path, not the filename -------------------------
  mkdir -p "$tree/test/features/admin"
  printf '%s\n' '  String get pharmacyTitle => "صيدلية";' \
    > "$tree/test/features/admin/app_localizations_fixture.dart"
  st_expect "a file named like a generated one outside lib/l10n is scanned" 1 "$tree" "$exc" \
    "app_localizations_fixture.dart"
  rm -f "$tree/test/features/admin/app_localizations_fixture.dart"

  # --- an incomplete scan is never clean -----------------------------------
  mv "$tree/lib" "$tree/lib.away"
  st_expect "a missing scan root errors instead of reporting clean" 2 "$tree" "$exc" \
    "does not exist"
  mv "$tree/lib.away" "$tree/lib"

  printf '%s\n' "final y = 2;" > "$tree/assets/unreadable.txt"
  chmod 000 "$tree/assets/unreadable.txt"
  st_expect "an unreadable file errors instead of reporting clean" 2 "$tree" "$exc" \
    "refusing to report clean"
  chmod 644 "$tree/assets/unreadable.txt"
  rm -f "$tree/assets/unreadable.txt"

  st_expect "a missing exception file errors instead of reporting clean" 2 "$tree" "$tmp/nope.txt" \
    "does not exist"

  # --- the git path: index file list, working-tree contents -----------------
  local gtree="$tmp/git-tree"
  cp -a "$tree" "$gtree"
  (
    cd "$gtree" &&
    git init -q &&
    git add -A &&
    git -c user.name=guard -c user.email=guard@example.invalid commit -qm fixture
  )
  st_expect "a committed tree scans clean through git grep" 0 "$gtree" "$exc"
  printf '%s\n' "// pharmacy cart, resurrected" \
    > "$gtree/lib/features/customer/pharmacy_cart_page.dart"
  st_expect "an untracked pharmacy page is out of scope until it is added" 0 "$gtree" "$exc"
  ( cd "$gtree" && git add -N lib/features/customer/pharmacy_cart_page.dart )
  st_expect "the same page fails as soon as the index knows about it" 1 "$gtree" "$exc" \
    "pharmacy-named file outside the reviewed exceptions"

  if [ "$ST_FAILED" -ne 0 ]; then
    echo "pharmacy purge guard: self-test FAILED" >&2
    return 1
  fi
  echo "pharmacy purge guard: self-test passed"
}

# --- entry point --------------------------------------------------------------

ROOT=""
EXC="$EXCEPTIONS"
MODE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --self-test) MODE="self-test"; shift ;;
    --root) ROOT="$2"; shift 2 ;;
    --exceptions) EXC="$2"; shift 2 ;;
    *)
      echo "usage: $0 [--self-test] [--root DIR] [--exceptions FILE]" >&2
      exit 2
      ;;
  esac
done

if [ "$MODE" = "self-test" ]; then
  self_test
  exit $?
fi

if [ -z "$ROOT" ]; then
  ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
fi

run_guard "$ROOT" "$EXC"
exit $?
