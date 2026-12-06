# Contributing to Cove

Thanks for helping. Bug reports, ideas and pull requests are all welcome.

## Layout

- `Sources/CoveKit`: core library, no UI.
  - `Models/`: Codable models for Colima JSON and the Docker Engine API.
  - `Docker/`: `DockerAPI` protocol and `DockerClient` (HTTP over the Colima Unix socket).
  - `Colima/`: `ColimaControlling` protocol and `ColimaCLI` (wraps the `colima` binary).
  - `Kubernetes/`: `KubectlClient` and models.
  - `Mocks/`: in-memory fakes for previews, tests and screenshots.
- `Sources/Cove`: the SwiftUI app (window, sidebar, feature screens, menu bar, settings, updater).
- `Tests/CoveKitTests`, `Tests/CoveAppTests`: unit tests, no Docker or Colima needed.
- `Tests/CoveIntegrationTests`: run against a real Docker socket and Colima. See [docs/TESTING.md](docs/TESTING.md).

## Build and run

Needs Xcode 26 or later.

```bash
swift build
swift test --filter 'CoveKitTests|CoveAppTests'
scripts/bundle.sh && open build/Cove.app
```

Dev loop that rebuilds and relaunches on every change under `Sources/`:

```bash
scripts/dev.sh              # real Colima
COVE_MOCK=1 scripts/dev.sh  # mock data, no Colima needed
```

Run against any Docker socket without Colima (the profile list is faked):

```bash
COVE_DEV_DOCKER_SOCKET=/path/to/docker.sock build/Cove.app/Contents/MacOS/Cove
```

Screenshots for the README come from mock data: `scripts/screenshots.sh` (needs Screen Recording permission for your terminal).

## Pull requests

- Keep a change to one topic. Add or update tests for logic in `CoveKit` and `AppModel`.
- Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/): `fix(profiles): …`, `feat(images): …`.
- CI builds the app and runs the unit tests on every pull request.

## Releases (maintainer)

1. Set the new version in `VERSION` and commit.
2. Tag it: `git tag v0.2.0 && git push origin v0.2.0`.
3. The Release workflow builds a universal app, signs and notarizes it, publishes the GitHub release, updates the Sparkle appcast on `gh-pages` and bumps the Homebrew tap.

`DRY_RUN=1 scripts/release.sh` checks the packaging locally without signing.
