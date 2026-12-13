#!/usr/bin/env bash
# start-harness.sh — bring the client-path staging harness up (idempotent).
#
# What it starts (all state lives under /home/hatch, which survives reboot;
# NOTHING here depends on /tmp, /usr or /etc, which the VM wipes on reboot):
#   1. Chrome (reinstalled from the saved .deb if missing)
#   2. Local CONNECT proxy on 127.0.0.1:3129 (local-proxy.py)
#   3. HTTP server on 127.0.0.1:8123 serving build/web
#   4. Headless Chrome on CDP 127.0.0.1:9222 (profile /home/hatch/cprof)
#
# Idempotent: each step checks whether its service already answers and
# starts it only if it does not. Safe to run after every reboot, and safe
# to run on a schedule as a watchdog.
#
# Network / update.googleapis.com — what leaves this machine:
#   * This script itself NEVER contacts update.googleapis.com and sends it
#     nothing. There is no reference to it anywhere in this file.
#   * Chrome (launched below, headless) contains its own updater, which may
#     contact update.googleapis.com to check for a newer Chrome version.
#     That check is a version lookup (read): it sends only Chrome's own
#     version, OS and architecture. It carries NO Delwaqty project data —
#     no staging key, no app data, no URLs, no user data.
#   * All Chrome traffic (including any update check) goes through the local
#     proxy on 127.0.0.1:3129, which forwards it to the egress proxy.
#     The proxy does not log CONNECT targets, so the exact request is not
#     visible in logs/proxy.log.
#
# Usage: bash start-harness.sh
# Logs: ~/workspace/delwaqty-staging-build/logs/
set -u
BASE="$HOME/workspace/delwaqty-staging-build"
GOAL="$HOME/workspace/goals/client-path-staging-run"
LOGDIR="$BASE/logs"
DEB="$HOME/workspace/tools/google-chrome-stable_current_amd64.deb"
mkdir -p "$LOGDIR"

say() { echo "[$(date '+%H:%M:%S')] $*"; }

# --- 1. Chrome -------------------------------------------------------------
if ! command -v google-chrome >/dev/null 2>&1; then
  say "Chrome missing - installing from saved .deb"
  dpkg -i "$DEB" >/dev/null 2>&1 || apt-get install -f -y >/dev/null 2>&1
fi
if command -v google-chrome >/dev/null 2>&1; then
  say "Chrome: $(google-chrome --version)"
else
  say "ERROR: Chrome install failed"; exit 1
fi

# --- 2. Local proxy on 3129 ------------------------------------------------
if ! (exec 3<>/dev/tcp/127.0.0.1/3129) 2>/dev/null; then
  say "starting local proxy on 3129"
  nohup python3 "$GOAL/hidden_files/local-proxy.py" >>"$LOGDIR/proxy.log" 2>&1 &
else
  exec 3<&-; exec 3>&-
  say "proxy already listening on 3129"
fi

# --- 3. HTTP server on 8123 -------------------------------------------------
if ! curl -sf -o /dev/null --max-time 3 http://127.0.0.1:8123/ ; then
  say "starting http server on 8123 (build/web)"
  cd "$BASE/worktree/build/web" || { say "ERROR: build/web missing"; exit 1; }
  nohup python3 -m http.server 8123 --bind 127.0.0.1 >>"$LOGDIR/http.log" 2>&1 &
  cd "$BASE" || exit 1
else
  say "http server already answering on 8123"
fi

# --- 4. Headless Chrome on 9222 ----------------------------------------------
if ! curl -sf -o /dev/null --max-time 3 http://127.0.0.1:9222/json/version ; then
  say "starting headless Chrome on 9222"
  mkdir -p /home/hatch/cprof /home/hatch/ctmp
  TMPDIR=/home/hatch/ctmp nohup google-chrome \
    --headless=new \
    --remote-debugging-port=9222 \
    --user-data-dir=/home/hatch/cprof \
    --proxy-server=http://127.0.0.1:3129 \
    --ignore-certificate-errors \
    --no-sandbox --disable-dev-shm-usage --disable-gpu \
    --window-size=1280,800 \
    --remote-allow-origins='*' \
    about:blank >>"$LOGDIR/chrome.log" 2>&1 &
else
  say "Chrome already answering on 9222"
fi

# --- verify ------------------------------------------------------------------
sleep 3
say "--- verify ---"
curl -sf -o /dev/null --max-time 5 http://127.0.0.1:8123/ \
  && say "8123 OK (http server)" || say "8123 FAIL"
curl -sf -o /dev/null --max-time 5 http://127.0.0.1:9222/json/version \
  && say "9222 OK (chrome CDP)" || say "9222 FAIL"
curl -sf -o /dev/null --max-time 5 http://127.0.0.1:3129/ \
  && say "3129 OK (proxy)" || say "3129: proxy does not answer HTTP (expected - it only speaks CONNECT)"
say "done"
