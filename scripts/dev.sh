#!/usr/bin/env bash
# Dev loop: build Cove, launch it, and rebuild + relaunch whenever a file under Sources/ changes.
# Usage: scripts/dev.sh            (real Colima)
#        COVE_MOCK=1 scripts/dev.sh (mock data, no Colima needed)
# Ctrl-C stops the watcher and quits the app.
set -uo pipefail
cd "$(dirname "$0")/.."

APP=build/Cove.app
BIN="$APP/Contents/MacOS/Cove"
STAMP="$(mktemp -t cove-dev)"
PID=""

stop_app() {
  if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
    kill "$PID" 2>/dev/null
    for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$PID" 2>/dev/null || break; sleep 0.2; done
    kill -9 "$PID" 2>/dev/null
  fi
  PID=""
}

build_and_launch() {
  touch "$STAMP"
  echo "==> $(date +%H:%M:%S) building"
  if ! scripts/bundle.sh; then
    echo "==> build failed; app left as is. Fix and save to retry."
    return
  fi
  stop_app
  # Run the binary directly so its stdout/stderr land in this terminal.
  "$BIN" &
  PID=$!
  echo "==> launched Cove (pid $PID). Watching Sources/ for changes..."
}

trap 'stop_app; rm -f "$STAMP"; exit 0' INT TERM

build_and_launch
while true; do
  sleep 1
  if [ -n "$(find Sources Package.swift -newer "$STAMP" -type f \( -name '*.swift' -o -name 'Package.swift' \) -print -quit)" ]; then
    sleep 0.3 # let multi-file saves settle
    build_and_launch
  fi
done
