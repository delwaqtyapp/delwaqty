#!/bin/sh
# TEST 1b — live smoke: an unauthenticated call to the DEPLOYED maps-proxy
# must be rejected with 401 by verify_jwt (gateway), before the function
# ever runs. This proves the rejection live; it does not assume the config.
#
# CANNOT run yet — the function is not deployed (deploy is the office's,
# step 2). Runs at deploy/smoke time (step 4).
#
# Usage:
#   MAPS_PROXY_URL=https://<project-ref>.supabase.co/functions/v1/maps-proxy sh smoke_noauth.sh
# No Authorization header is sent on purpose. No key is used anywhere here.
set -eu

URL="${MAPS_PROXY_URL:?set MAPS_PROXY_URL to the deployed function URL}"
body_file="$(mktemp)"
trap 'rm -f "$body_file"' EXIT

code="$(curl -s -o "$body_file" -w "%{http_code}" -X POST "$URL" \
  -H "Content-Type: application/json" \
  -d '{"kind":"autocomplete","params":{"input":"cai"}}')"
echo "no-auth POST -> HTTP $code"
cat "$body_file"; echo
if [ "$code" != "401" ]; then
  echo "FAIL: expected 401 for a call without Authorization, got $code"
  exit 1
fi
echo "PASS: unauthenticated call rejected (401)"
