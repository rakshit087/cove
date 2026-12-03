# Testing Cove

## Suites

| Suite | Path | Needs | What it covers |
|---|---|---|---|
| Unit | `Tests/CoveKitTests` | nothing | Model decoding (Docker and Colima JSON), formatting, mocks. |
| Docker integration | `Tests/CoveIntegrationTests/DockerClientIntegrationTests.swift` | A Docker socket in `COVE_DOCKER_SOCKET`, the `docker` CLI at `/usr/local/bin/docker` | The whole `DockerAPI` contract of `DockerClient` against a real daemon. |
| Colima CLI integration | `Tests/CoveIntegrationTests/ColimaCLIIntegrationTests.swift` | `COVE_COLIMA=1` and colima installed (two tests always run) | `ColimaCLI` against the real `colima` binary. |
| Smoke | `scripts/smoke.sh` | macOS GUI session | Build, unit, integration, bundle, launch the app in mock and real mode, screenshots. |

### Docker integration tests

Every test is skipped unless `COVE_DOCKER_SOCKET` is set. Covered:

- `ping`, including an unreachable socket.
- `pullImage` of `busybox:latest` (stream ends, no error, image listed) and of a nonexistent image (throws).
- Container list (`all:` true/false, name, state, labels, compose label), inspect (by id and name, fields), inspect/start of a missing id (`DockerError.http(404, ...)`).
- Lifecycle: stop, start, restart, `removeContainer(force:)`; non-forced remove of a running container fails.
- Logs: snapshot with correct stdout/stderr tags and no multiplex header bytes, `tail`, `follow` streaming and prompt end after task cancel, TTY container (raw lines).
- `events()`: container `start` and `die` arrive, cancel ends the stream.
- Volumes (create, list, remove), networks (create, list, remove), removing built-in `bridge` fails.

Containers are created out-of-band with the docker CLI because `DockerAPI` has no create call. Everything the tests create is named `cove-test-*`. Leftovers with that prefix are removed at the start of each test and in a `defer`; nothing else on the daemon is touched. The `busybox:latest` image is left in place. Every stream and long call runs under a deadline (`withDeadline`), so a hang fails the test instead of blocking.

### Colima CLI tests

- Always on: `ColimaCLI(binaryPath: "/nonexistent")` returns `nil` from `binaryPath()` and every command throws `ColimaError.binaryNotFound`; `dockerSocketPath` is a pure function of `colimaHome`.
- `COVE_COLIMA=1`: binary is found and executable, `listProfiles`, `status(profile: "default")` (a status or `.notRunning`), read-only check that `dockerSocketPath` matches the socket `colima status` reports.

## Running

```bash
swift test --filter CoveKitTests                       # unit
COVE_DOCKER_SOCKET=$HOME/.orbstack/run/docker.sock \
  swift test --filter CoveIntegrationTests             # docker integration + always-on colima tests
COVE_COLIMA=1 COVE_DOCKER_SOCKET=$HOME/.colima/default/docker.sock \
  swift test --filter CoveIntegrationTests             # with real colima
scripts/smoke.sh [output-dir]                          # everything, default dir build/smoke
```

`scripts/smoke.sh` prints a PASS/FAIL table and exits non-zero on any failure. It defaults `COVE_DOCKER_SOCKET` to `$HOME/.orbstack/run/docker.sock`. It launches the app twice: with `COVE_MOCK=1`, then without. Each launch waits `SMOKE_WAIT` seconds (default 4), checks the process is alive, takes `screencapture -x` into the output dir, and kills the app. Without colima installed the second screenshot should show the "not installed" state. Look at the PNGs; the script only checks that they exist.

## Not covered

- Real Colima VM lifecycle: `start`, `stop`, `restart`, `delete`, start log streaming and `.commandFailed` mapping need a real VM and are not tested here.
- UI interaction beyond launch and a screenshot: no clicking, no screen-by-screen assertions, no menu bar or settings checks. Screenshots are reviewed by a human.
- Daemons other than the one in `COVE_DOCKER_SOCKET` (Colima's own socket quirks, TCP, TLS).
- Image removal and image pulls from private registries.
