#!/usr/bin/env bash
# Run dart analyze on a machine too small for the default setup.
#
# Why this exists: with the riverpod_lint plugin enabled, the analysis server
# peaks around 1.8 GB on this project and a 2 GB box kills it (exit -9, "the
# analysis server shut down unexpectedly"). Removing the plugin for the length
# of the run brings the same whole-project analyze down to about 1.2 GB. The
# plugin is removed from analysis_options.yaml and put back by a trap, so an
# interrupted run cannot leave it removed.
#
# What is covered: errors, warnings and every rule from flutter_lints.
# What is not: riverpod_lint's own diagnostics. The only honest fix for that
# is a bigger machine or the CI runner, not a workaround here.
#
# Two more things this does that a bare `dart analyze` does not:
#   - runs `flutter gen-l10n` first, because the committed
#     lib/l10n/app_localizations*.dart trail the .arb files and the analyzer
#     otherwise reports phantom undefined_getter errors that CI never sees
#     (CI regenerates before it analyzes);
#   - prints the peak resident memory of the analyze, so the next person
#     knows how much room the box actually needed.
#
# Usage: tool/analyze_offline.sh [path]      (default: the whole project)
# Exit status is dart analyze's own: 0 clean, non-zero when it found something.
set -euo pipefail

TARGET="${1:-.}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

OPTIONS="analysis_options.yaml"
if [ ! -f "$OPTIONS" ]; then
  echo "analyze_offline: no $OPTIONS in $ROOT" >&2
  exit 2
fi

BACKUP="$(mktemp)"
OUTPUT="$(mktemp)"
cp "$OPTIONS" "$BACKUP"

restore() {
  cp "$BACKUP" "$OPTIONS"
  rm -f "$BACKUP" "$OUTPUT"
}
trap restore EXIT INT TERM

# Drop the plugins block, keep everything else in the file untouched.
python3 - "$OPTIONS" <<'PY'
import sys

path = sys.argv[1]
with open(path) as handle:
    source = handle.read()

start = source.find('plugins:')
if start < 0:
    sys.exit(0)
end = source.find('analyzer:')
if end < start:
    sys.exit(0)

with open(path, 'w') as handle:
    handle.write(source[:start] + source[end:])
PY

if command -v flutter >/dev/null 2>&1; then
  flutter gen-l10n >/dev/null 2>&1 || echo "analyze_offline: flutter gen-l10n failed, analyzing the committed l10n as-is" >&2
else
  echo "analyze_offline: flutter not on PATH, analyzing the committed l10n as-is" >&2
fi

dart analyze "$TARGET" >"$OUTPUT" 2>&1 &
analyze_pid=$!

# Sample the resident size of every dart process while it runs. The sum is an
# over-estimate when something else is analyzing at the same time, which is
# the safe direction for a memory budget.
peak_kb=0
while kill -0 "$analyze_pid" 2>/dev/null; do
  rss_kb="$(ps -eo rss=,args= 2>/dev/null | grep -E 'dart|analysis_server' | grep -v grep | awk '{total += $1} END {print total + 0}')"
  if [ "${rss_kb:-0}" -gt "$peak_kb" ]; then
    peak_kb="$rss_kb"
  fi
  sleep 0.2
done

status=0
wait "$analyze_pid" || status=$?

errors="$(grep -c ' error - ' "$OUTPUT" || true)"
warnings="$(grep -c ' warning - ' "$OUTPUT" || true)"
infos="$(grep -c ' info - ' "$OUTPUT" || true)"

cat "$OUTPUT"
echo
echo "analyze_offline: ${errors} error(s), ${warnings} warning(s), ${infos} info(s), peak RSS $((peak_kb / 1024)) MB"
echo "analyze_offline: riverpod_lint diagnostics are NOT included in this run"

if command -v git >/dev/null 2>&1 && [ -n "$(git status --porcelain -- lib/l10n 2>/dev/null)" ]; then
  echo "analyze_offline: flutter gen-l10n rewrote tracked files under lib/l10n; discard or commit them on purpose" >&2
fi

exit "$status"
