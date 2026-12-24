#!/usr/bin/env bash
# tool/design_guard.sh — ratchet guard for design-token adoption.
#
# Fails CI when the number of raw (non-token) style values INCREASES past the
# recorded baseline. Existing debt is grandfathered; new debt is blocked.
# Counts only decrease over time, which is the migration path.
#
# Usage:
#   bash tool/design_guard.sh            # check mode (CI): fail if counts grew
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

# --- check mode ---
if [ ! -f "$BASELINE_FILE" ]; then
  echo "design_guard: no baseline at $BASELINE_FILE; run: bash tool/design_guard.sh --force" >&2
  exit 1
fi
read_baseline

fail=0
grew=0
fell=0
check() {
  # $1 label, $2 current, $3 baseline
  #
  # ANY DRIFT FAILS, in both directions. Failing only on growth let a baseline sit ABOVE the
  # measurement, print "improved ... run --update" and exit 0, so slack accumulated silently and the
  # ratchet tightened only when someone chose to run --update - a guard that passes by not firing.
  # Moving the baseline is now an explicit act in either direction.
  if [ "$2" -gt "$3" ]; then
    echo "design_guard FAIL: $1 grew $3 -> $2 (+$(( $2 - $3 )))" >&2
    fail=1
    grew=1
  elif [ "$2" -lt "$3" ]; then
    echo "design_guard FAIL: $1 fell $3 -> $2, and the baseline is above what the tree measures" >&2
    fail=1
    fell=1
  else
    echo "design_guard: $1 unchanged at $2"
  fi
}

check raw_colors   "$current_raw_colors"   "$raw_colors"
check raw_radius   "$current_raw_radius"   "$raw_radius"
check raw_fontsize "$current_raw_fontsize" "$raw_fontsize"
check_atomic_money_sites

if [ "$fail" -eq 1 ]; then
  echo >&2
  if [ "$grew" -eq 1 ]; then
    echo "New raw style values were added outside lib/core/theme and lib/shared/widgets," >&2
    echo "or a money call site stopped rendering its figure as atomic text." >&2
    echo "Use the design tokens instead: AppColors / colorScheme, AppSpacing, AppTextStyles." >&2
    echo "Run 'bash tool/design_guard.sh --report' to see the top offending files." >&2
  fi
  if [ "$fell" -eq 1 ]; then
    echo "The recorded baseline is above what the tree measures now, so this guard would pass" >&2
    echo "without checking anything. Ratchet it down in the same change that earned it:" >&2
    echo "  bash tool/design_guard.sh --update" >&2
  fi
  exit 1
fi

echo "design_guard: OK"
