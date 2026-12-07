# Changelog

All notable changes to Cove are listed here. Versions follow [Semantic Versioning](https://semver.org).

## [0.1.1] - 2026-12-07

### Added
- Delete a profile from the profile menu or the VM menu. You can keep its data or delete it too.

### Changed
- Cove is now signed with a Developer ID and notarized by Apple. It opens like any other app, without the "Open Anyway" step.
- Kubernetes: the Pods, Deployments and Services switcher is a native segmented control under the search field.
- Kubernetes: system namespaces such as `kube-system` are shown by default, so a new cluster no longer looks empty.

### Fixed
- The Containers list no longer shows the containers that Kubernetes runs (`k8s_…`). They are in the Kubernetes screen.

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
