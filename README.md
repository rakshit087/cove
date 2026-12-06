<div align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Cove app icon: a green llama">
  <h1>Cove</h1>
  <p><strong>A native macOS app for <a href="https://github.com/abiosoft/colima">Colima</a>.</strong><br>
  Start and stop your VMs, and manage containers, images, volumes, networks and Kubernetes, from a real Mac window and the menu bar.</p>
  <p><a href="https://rakshit087.github.io/cove/">Website</a> · <a href="https://github.com/rakshit087/cove/releases/latest">Download</a> · <a href="#install">Homebrew</a></p>

  <p>
    <a href="https://github.com/rakshit087/cove/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/rakshit087/cove?sort=semver&color=7ED957"></a>
    <a href="https://github.com/rakshit087/cove/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/rakshit087/cove/total?color=7ED957"></a>
    <a href="https://github.com/rakshit087/cove/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/rakshit087/cove/actions/workflows/ci.yml/badge.svg"></a>
    <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple">
    <a href="#install"><img alt="Homebrew" src="https://img.shields.io/badge/brew-rakshit087%2Ftap%2Fcove-FBB040?logo=homebrew&logoColor=white"></a>
    <a href="LICENSE"><img alt="MIT licence" src="https://img.shields.io/github/license/rakshit087/cove"></a>
  </p>
</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/containers-dark.png">
    <img alt="Cove showing a running container with its CPU, memory, disk and network use" src="docs/screenshots/containers-light.png" width="900">
  </picture>
</p>

Cove is an independent project. It is not affiliated with Colima.

## Install

With [Homebrew](https://brew.sh):

```bash
brew install --cask rakshit087/tap/cove
```

This also installs Colima if you don't have it. Or download `Cove-<version>.dmg` from the [latest release](https://github.com/rakshit087/cove/releases/latest), open it and drag Cove to Applications. Cove needs Colima (`brew install colima`).

> [!NOTE]
> Cove is not signed by Apple yet, so the first time you open it macOS says it can't check it for malware. Open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. Or run this once in a terminal:
>
> ```bash
> xattr -dr com.apple.quarantine /Applications/Cove.app
> ```
>
> Signed and notarized builds will follow.

Cove updates itself: it checks once a day, or choose **Cove → Check for Updates…**. Updates are signed with Cove's own key, so the app only installs updates that come from this project.

## Features

- **Profiles.** Every Colima profile is a VM. Swipe the sidebar, or press ⌃1–⌃9, to switch. Create and edit profiles: CPUs, memory, disk, runtime, architecture, Rosetta, Kubernetes.
- **Containers.** Grouped by Compose project, with live CPU, memory, disk and network use, logs, ports you can open in the browser, start, stop, restart and remove.
- **Images, volumes and networks.** List, pull, create and remove.
- **Kubernetes.** Pods, deployments and services of the profile's k3s cluster, with pod logs.
- **Menu bar.** VM state at a glance. Start or stop the VM and act on containers without opening the window.
- **Native.** SwiftUI and AppKit, light and dark, Liquid Glass on macOS 26. No Electron, no account, no telemetry.

<table>
  <tr>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/logs-dark.png"><img alt="Container logs" src="docs/screenshots/logs-light.png"></picture></td>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/kubernetes-dark.png"><img alt="Kubernetes pods" src="docs/screenshots/kubernetes-light.png"></picture></td>
  </tr>
  <tr>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/images-dark.png"><img alt="Images" src="docs/screenshots/images-light.png"></picture></td>
    <td><picture><source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/new-profile-dark.png"><img alt="New profile settings" src="docs/screenshots/new-profile-light.png"></picture></td>
  </tr>
</table>

## FAQ

**How is this different from Docker Desktop or OrbStack?** Cove does not run containers itself. It is a window onto Colima, which is free and open source. If you already use Colima from the terminal, Cove shows the same VMs and containers.

**Does it work with containerd profiles?** Cove can create and start them. The Containers, Images, Volumes and Networks screens need the Docker runtime; with containerd, use `nerdctl` in a terminal.

**What does Cove send over the network?** Only the daily update check to `rakshit087.github.io`. It sends no data about you or your Mac.

## Build from source

Needs Xcode 26 or later (macOS 26 SDK).

```bash
git clone https://github.com/rakshit087/cove.git && cd cove
swift test --filter 'CoveKitTests|CoveAppTests'
scripts/bundle.sh && open build/Cove.app
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for the dev loop, mock data and tests.

## Licence

[MIT](LICENSE). Colima is a separate project by its own authors, also under the MIT licence.
