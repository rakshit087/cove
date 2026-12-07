# Changelog

All notable changes to Cove are listed here. Versions follow [Semantic Versioning](https://semver.org).

## [0.1.1] - Unreleased

### Changed
- Cove is now signed with a Developer ID and notarized by Apple, so it opens like any other app, without the "Open Anyway" step.
- The Homebrew cask no longer prints the "not signed" note.

Cove 0.1.0 updates itself to this version.

## [0.1.0] - 2026-12-06

The first public release. It was not signed by Apple.

### Added
- Profiles: start, stop and switch between Colima profiles. Swipe the sidebar or press ⌃1–⌃9 to switch. Create and edit profiles (CPUs, memory, disk, runtime, architecture, Rosetta, Kubernetes).
- Containers, grouped by Compose project, with live CPU, memory, disk and network use, and logs. Open their ports in the browser, and start, stop, restart or remove them.
- Images, volumes and networks: list, pull, create and remove.
- Kubernetes: pods, deployments and services of the profile's k3s cluster, with pod logs.
- Menu bar: the VM's state at a glance, with start, stop and container actions.
- In-app updates with Sparkle. Cove checks once a day, or choose **Cove → Check for Updates…**.

[0.1.1]: https://github.com/rakshit087/cove/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/rakshit087/cove/releases/tag/v0.1.0
