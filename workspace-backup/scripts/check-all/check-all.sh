#!/bin/bash
# check-all — one command, every local pre-push check for a PR.
# Usage: ./check-all.sh --pr 611 [--head SHA] [--package {local,head}]
#        [--strict] [--skip-pilot] [--skip-dart] [--out-dir DIR]
#        [--repo-root PATH]
# See README.md for what it runs and what each result means.
set -u
exec python3 "$(dirname "$0")/check_all.py" "$@"
