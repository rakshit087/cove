# Cove — a native macOS desktop for Colima

Cove is a SwiftUI + AppKit app that gives [Colima](https://github.com/abiosoft/colima) a native window and menu bar.
It is an independent project, not affiliated with Colima.

## Layout

- `Sources/CoveKit` — core library, no UI.
  - `Models/` — Codable models for Colima JSON and the Docker Engine API.
  - `Docker/` — `DockerAPI` protocol and `DockerClient` (HTTP over the Colima Unix socket).
  - `Colima/` — `ColimaControlling` protocol and `ColimaCLI` (wraps the `colima` binary).
  - `Mocks/` — in-memory fakes for previews and UI tests.
- `Sources/Cove` — the SwiftUI app (window, sidebar, feature screens, menu bar, settings).
- `Tests/CoveKitTests` — unit tests (no Docker, no Colima needed).
- `Tests/CoveIntegrationTests` — run against a real Docker socket when `COVE_DOCKER_SOCKET` is set.

## Build and run

```bash
swift build
swift test
scripts/bundle.sh && open build/Cove.app
```

Integration tests against any Docker socket:

```bash
COVE_DOCKER_SOCKET=$HOME/.colima/default/docker.sock swift test --filter CoveIntegrationTests
```

Design source: the "Colima desktop GUI" research report (Obsidian vault).

Dev mode without Colima: point the app at any Docker socket (profile list is faked):

```bash
COVE_DEV_DOCKER_SOCKET=$HOME/.orbstack/run/docker.sock build/Cove.app/Contents/MacOS/Cove
```
