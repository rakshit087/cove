#!/usr/bin/env bash
# Make the README screenshots from mock data, in light and dark, into docs/screenshots/.
#
# Uses `screencapture -l <window>` so the pictures show the real window (Liquid Glass sidebar,
# shadow). The terminal that runs this needs Screen Recording permission (System Settings >
# Privacy & Security > Screen & System Audio Recording). COVE_SNAPSHOT is not used here: a
# window drawn into a bitmap by the app itself loses the glass sidebar.
#
# Usage: scripts/screenshots.sh            (rebuilds build/Cove.app first)
#        SKIP_BUILD=1 scripts/screenshots.sh
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=docs/screenshots
WAIT="${WAIT:-5}"
[ "${SKIP_BUILD:-0}" = 1 ] || scripts/bundle.sh >/dev/null
BIN=build/Cove.app/Contents/MacOS/Cove
mkdir -p "$OUT"

# Small helper that prints the window number of a process's main window.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/winid.swift" <<'SWIFT'
import CoreGraphics
let pid = Int32(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
let windows = list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
if let w = windows.first, let n = w[kCGWindowNumber as String] { print(n) }
SWIFT
swiftc -O "$WORK/winid.swift" -o "$WORK/winid"

# name | extra env
SHOTS=(
  "containers|COVE_SCREEN=containers COVE_SELECT=web-frontend-1"
  "logs|COVE_SCREEN=containers COVE_SELECT=web-frontend-1 COVE_TAB=logs"
  "images|COVE_SCREEN=images"
  "kubernetes|COVE_SCREEN=kubernetes"
  "new-profile|COVE_SCREEN=containers COVE_SHEET=new"
)

for appearance in light dark; do
  for shot in "${SHOTS[@]}"; do
    name="${shot%%|*}"; extra="${shot#*|}"
    # shellcheck disable=SC2086
    env COVE_MOCK=1 COVE_APPEARANCE="$appearance" $extra "$BIN" >/dev/null 2>&1 &
    pid=$!
    sleep "$WAIT"
    id="$("$WORK/winid" "$pid" || true)"
    if [ -n "$id" ] && screencapture -x -l "$id" "$OUT/$name-$appearance.png"; then
      echo "$OUT/$name-$appearance.png"
    else
      echo "could not capture $name ($appearance): is Screen Recording allowed for this terminal?" >&2
    fi
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  done
done

# Shrink them if a PNG optimiser is installed (brew install oxipng).
if command -v oxipng >/dev/null; then oxipng -q -o 4 --strip safe "$OUT"/*.png; fi
