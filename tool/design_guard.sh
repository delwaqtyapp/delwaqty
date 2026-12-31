#!/usr/bin/env bash
# tool/design_guard.sh — ratchet guard for design-token adoption.
#
# Fails CI when the number of raw (non-token) style values INCREASES past the
# recorded baseline. Existing debt is grandfathered; new debt is blocked.
# Counts only decrease over time, which is the migration path.
#
# Usage:
#   bash tool/design_guard.sh            # check mode (per change): fail if counts grew
#   bash tool/design_guard.sh --slack    # master run: also fail if the baseline is ABOVE the
#                                        # measurement, i.e. the guard has stopped biting
#   bash tool/design_guard.sh --update   # write current counts as new baseline
#   bash tool/design_guard.sh --report   # print counts + top offending files
#
# Baseline lives in tool/design_guard_baseline.txt and is committed to git.
# Only regenerate it with --update when counts went DOWN (the script enforces
# this; use --force to override, e.g. after a big refactor that moves code).

set -euo pipefail
cd "$(dirname "$0")/.."

BASELINE_FILE="tool/design_guard_baseline.txt"

# Directories that ARE allowed to hold raw values: the token definitions
# themselves and the shared widget library that consumes them.
EXCLUDE_REGEX='^lib/(core/theme|shared/widgets)/'

count_pattern() {
  # $1 = ERE pattern matched against *.dart files under lib/
  grep -rE --include='*.dart' "$1" lib 2>/dev/null \
    | grep -vE "$EXCLUDE_REGEX" \
    | wc -l | tr -d ' '
}

current_raw_colors=$(count_pattern 'Color\(0x')
current_raw_radius=$(count_pattern 'BorderRadius\.circular\([0-9]')
current_raw_fontsize=$(count_pattern 'fontSize: [0-9]')

print_counts() {
  printf 'raw_colors=%s\n' "$current_raw_colors"
  printf 'raw_radius=%s\n' "$current_raw_radius"
  printf 'raw_fontsize=%s\n' "$current_raw_fontsize"
}

read_baseline() {
  # THE BASELINE IS DATA, NOT SHELL. It used to be sourced, so a future diff that is not only numbers
  # would execute in the runner. Every non-comment line must be one of the three expected assignments,
  # each exactly once, and anything else refuses the run rather than being ignored or evaluated.
  local bad line n=0
  if [ ! -f "$BASELINE_FILE" ]; then
    echo "design_guard: no baseline at $BASELINE_FILE" >&2
    exit 2
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case "$line" in
      ''|'#'*) continue ;;
    esac
    if ! printf '%s' "$line" | grep -qE '^(raw_colors|raw_radius|raw_fontsize)=[0-9]+$'; then
      echo "design_guard: $BASELINE_FILE line $n is not one of the three expected key=number assignments," >&2
      echo "design_guard: and this file is read as data rather than sourced: refusing to read it" >&2
      exit 2
    fi
  done < "$BASELINE_FILE"
  for k in raw_colors raw_radius raw_fontsize; do
    bad=$(grep -cE "^$k=[0-9]+$" "$BASELINE_FILE" || true)
    if [ "$bad" != "1" ]; then
      echo "design_guard: $BASELINE_FILE must carry $k exactly once and carries it $bad time(s): refusing" >&2
      exit 2
    fi
  done
  raw_colors=$(sed -n 's/^raw_colors=//p' "$BASELINE_FILE")
  raw_radius=$(sed -n 's/^raw_radius=//p' "$BASELINE_FILE")
  raw_fontsize=$(sed -n 's/^raw_fontsize=//p' "$BASELINE_FILE")
}

top_files() {
  # $1 = ERE pattern
  grep -rEc --include='*.dart' "$1" lib 2>/dev/null \
    | grep -vE "$EXCLUDE_REGEX" \
    | awk -F: '$2 > 0' \
    | sort -t: -k2 -rn \
    | head -10
}

case "${1:-}" in
  --update|--force)
    if [ -f "$BASELINE_FILE" ] && [ "${1:-}" != "--force" ]; then
      read_baseline
      failed=0
      if [ "$current_raw_colors" -gt "$raw_colors" ]; then failed=1; fi
      if [ "$current_raw_radius" -gt "$raw_radius" ]; then failed=1; fi
      if [ "$current_raw_fontsize" -gt "$raw_fontsize" ]; then failed=1; fi
      if [ "$failed" -eq 1 ]; then
        echo "design_guard: refusing --update, counts went UP. Use --force to override." >&2
        print_counts >&2
        exit 1
      fi
    fi
    print_counts > "$BASELINE_FILE"
    echo "design_guard: baseline written to $BASELINE_FILE"
    print_counts
    exit 0
    ;;
  --report)
    echo "== design guard report =="
    print_counts
    echo
    echo "-- top files: raw Color(0x...) --"
    top_files 'Color\(0x'
    echo
    echo "-- top files: BorderRadius.circular(<n>) --"
    top_files 'BorderRadius\.circular\([0-9]'
    echo
    echo "-- top files: fontSize: <n> --"
    top_files 'fontSize: [0-9]'
    exit 0
    ;;
esac

# --- atomic money call sites ---
# A money string is atomic: it shrinks to fit, it is never clipped and never
# wrapped onto a second line. Every call site that renders money through
# ReadableFitText must set atomic: true. This list is the contract, by path, so
# a call site that loses the flag goes red with its own path in the message
# instead of shipping a figure broken at the decimal point ("12345." over
# "75 \u062c.\u0645"). Counts are per file: order_tracking_page has two.
ATOMIC_MONEY_SITES=(
  "lib/features/provider/merchant/presentation/pages/merchant_dashboard_page.dart:1"
  "lib/features/provider/merchant/presentation/pages/merchant_orders_page.dart:1"
  "lib/features/admin/presentation/pages/admin_analytics_page.dart:1"
  "lib/features/customer/delivery/presentation/pages/delivery_tracking_page.dart:1"
  "lib/features/customer/commerce/presentation/pages/order_tracking_page.dart:2"
)
ATOMIC_MONEY_TOTAL=6

check_atomic_money_sites() {
  local total=0 entry path want got
  for entry in "${ATOMIC_MONEY_SITES[@]}"; do
    path="${entry%:*}"
    want="${entry##*:}"
    got=$(grep -c 'atomic: true' "$path" 2>/dev/null || true)
    got="${got:-0}"
    total=$(( total + got ))
    if [ "$got" -ne "$want" ]; then
      echo "design_guard FAIL: atomic money call site $path has $got 'atomic: true', expected $want" >&2
      fail=1
    fi
  done
  if [ "$total" -ne "$ATOMIC_MONEY_TOTAL" ]; then
    echo "design_guard FAIL: atomic money call sites total $total, expected $ATOMIC_MONEY_TOTAL" >&2
    fail=1
  else
    echo "design_guard: atomic money call sites unchanged at $total"
  fi
}

# --- narrow-screen essential-text regression tests ---
# Keep the reviewed 320dp text-visibility cases in the test suite. The widget
# tests assert real layout bounds and goldens at 1x/2x; this guard prevents the
# named contracts from disappearing silently during later refactors.
NARROW_TEXT_TESTS=(
  'test/features/profile/presentation/pages/profile_page_test.dart:keeps the phone above the wallet card'
  'test/features/settings/presentation/pages/privacy/fingerprint_login_page_test.dart:keeps the fingerprint app-bar title whole'
  'test/ui/narrow_arabic_layout_test.dart:ServiceBookingPage essential field hints'
  'test/features/text_scale/text_scale_layouts_test.dart:map picker at 2.0: acquiring state'
  'test/features/text_scale/text_scale_layouts_test.dart:map picker at 2.0: resolved state'
  'test/features/text_scale/text_scale_layouts_test.dart:_expectMapPickerScrollCue'
)

check_narrow_text_regression_tests() {
  local total=0 entry path marker
  for entry in "${NARROW_TEXT_TESTS[@]}"; do
    path="${entry%%:*}"
    marker="${entry#*:}"
    if [ ! -f "$path" ] || ! grep -Fq -- "$marker" "$path"; then
      echo "design_guard FAIL: missing narrow-text regression contract '$marker' in $path" >&2
      fail=1
    else
      total=$((total + 1))
    fi
  done
  echo "design_guard: narrow-text regression contracts present at $total/${#NARROW_TEXT_TESTS[@]}"
}

# --- check mode ---
if [ ! -f "$BASELINE_FILE" ]; then
  echo "design_guard: no baseline at $BASELINE_FILE; run: bash tool/design_guard.sh --force" >&2
  exit 1
fi
read_baseline

# TWO RULES, TWO RUNS. GROWTH is the per-change question and it fails every run: a pull request that
# adds raw style values must not merge. SLACK - the baseline sitting ABOVE what the tree measures - is a
# question about master, not about a change: tokenizing a colour or deleting a page that carried four of
# them lowers the count, which is the migration path this guard exists to encourage, and making that red
# would charge a UI cleanup a baseline edit plus a signature. So slack fails only on the master run
# (--slack), where it cannot survive a day, and per change it is printed as information. The guard still
# cannot pass by not firing: the master run fails on it.
MODE="${1:-}"
fail=0
grew=0
slack=0
check() {
  # $1 label, $2 current, $3 baseline
  if [ "$2" -gt "$3" ]; then
    echo "design_guard FAIL: $1 grew $3 -> $2 (+$(( $2 - $3 )))" >&2
    fail=1
    grew=1
  elif [ "$2" -lt "$3" ]; then
    if [ "$MODE" = "--slack" ]; then
      echo "design_guard FAIL: $1 fell $3 -> $2 and this is the master run, so the baseline is above" >&2
      echo "design_guard: what the tree measures and would pass without checking anything" >&2
      fail=1
      slack=1
    else
      echo "design_guard: $1 fell $3 -> $2 below the baseline; the master run ratchets it, this change does not"
    fi
  else
    echo "design_guard: $1 unchanged at $2"
  fi
}

check raw_colors   "$current_raw_colors"   "$raw_colors"
check raw_radius   "$current_raw_radius"   "$raw_radius"
check raw_fontsize "$current_raw_fontsize" "$raw_fontsize"
check_atomic_money_sites
check_narrow_text_regression_tests

if [ "$fail" -eq 1 ]; then
  echo >&2
  if [ "$grew" -eq 1 ]; then
    echo "New raw style values were added outside lib/core/theme and lib/shared/widgets," >&2
    echo "or a money call site stopped rendering its figure as atomic text." >&2
    echo "Use the design tokens instead: AppColors / colorScheme, AppSpacing, AppTextStyles." >&2
    echo "Run 'bash tool/design_guard.sh --report' to see the top offending files." >&2
  fi
  if [ "$slack" -eq 1 ]; then
    echo "The recorded baseline is above what the tree measures, so this guard would pass without" >&2
    echo "checking anything. Ratchet it down on master: bash tool/design_guard.sh --update" >&2
  fi
  exit 1
fi

echo "design_guard: OK"
