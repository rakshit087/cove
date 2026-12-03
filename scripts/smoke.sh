#!/usr/bin/env bash
# End-to-end smoke test for Cove.
#   build -> unit tests -> integration tests -> bundle -> launch (mock) -> launch (real)
# Usage: scripts/smoke.sh [output-dir]      (default: build/smoke)
# Env:   COVE_DOCKER_SOCKET  docker socket for integration tests (default: ~/.orbstack/run/docker.sock)
#        SMOKE_WAIT          seconds to wait after launch before checking (default: 4)
# Exits non-zero if any step fails.
set -u
cd "$(dirname "$0")/.."

OUT="${1:-build/smoke}"
WAIT="${SMOKE_WAIT:-4}"
export COVE_DOCKER_SOCKET="${COVE_DOCKER_SOCKET:-$HOME/.orbstack/run/docker.sock}"
mkdir -p "$OUT"
APP=build/Cove.app
BIN="$APP/Contents/MacOS/Cove"

STEPS=()
RESULTS=()
FAILED=0
record() { STEPS+=("$1"); RESULTS+=("$2"); [ "$2" = PASS ] || FAILED=1; }

# run_step <name> <logfile> <command...>
run_step() {
  local name="$1" log="$2"; shift 2
  echo "==> $name"
  if "$@" >"$log" 2>&1; then record "$name" PASS; else record "$name" FAIL; echo "    failed, see $log"; tail -n 15 "$log" | sed 's/^/    | /'; fi
}

# launch_and_shoot <label> [ENV=VAL ...]
launch_and_shoot() {
  local label="$1"; shift
  local pid shot="$OUT/$label.png" log="$OUT/$label.log"
  echo "==> launch ($label)"
  if [ ! -x "$BIN" ]; then
    record "launch $label: process alive" FAIL; record "launch $label: screenshot" FAIL; return
  fi
  env "$@" "$BIN" >"$log" 2>&1 &
  pid=$!; disown "$pid" 2>/dev/null
  sleep "$WAIT"
  if kill -0 "$pid" 2>/dev/null; then record "launch $label: process alive" PASS; else record "launch $label: process alive" FAIL; tail -n 15 "$log" | sed 's/^/    | /'; fi
  rm -f "$shot"
  if screencapture -x "$shot" 2>>"$log" && [ -s "$shot" ]; then record "launch $label: screenshot ($shot)" PASS; else record "launch $label: screenshot ($shot)" FAIL; fi
  kill "$pid" 2>/dev/null
  sleep 1
  kill -9 "$pid" 2>/dev/null
  return 0
}

run_step "swift build" "$OUT/build.log" swift build
run_step "unit tests (CoveKitTests)" "$OUT/unit.log" swift test --filter CoveKitTests

if [ -S "$COVE_DOCKER_SOCKET" ]; then
  run_step "integration tests (CoveIntegrationTests)" "$OUT/integration.log" swift test --filter CoveIntegrationTests
else
  echo "==> integration tests: no docker socket at $COVE_DOCKER_SOCKET"
  record "integration tests (CoveIntegrationTests): socket $COVE_DOCKER_SOCKET missing" FAIL
fi

run_step "bundle app (scripts/bundle.sh)" "$OUT/bundle.log" scripts/bundle.sh

launch_and_shoot mock COVE_MOCK=1
# Without COVE_MOCK the app talks to real colima; with colima absent it should show "not installed".
launch_and_shoot real -u COVE_MOCK
command -v colima >/dev/null 2>&1 || echo "note: colima not installed; the 'real' screenshot should show a not-installed state (inspect $OUT/real.png)"

echo
echo "==================== smoke summary ===================="
printf '%-6s %s\n' RESULT STEP
for i in "${!STEPS[@]}"; do printf '%-6s %s\n' "${RESULTS[$i]}" "${STEPS[$i]}"; done
echo "======================================================="
if [ "$FAILED" -ne 0 ]; then echo "SMOKE FAILED"; exit 1; fi
echo "SMOKE PASSED"
