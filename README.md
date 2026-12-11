<div align="center">

<img src="Resources/LogoMark.png" width="128" alt="ClearMyMac icon">

# ClearMyMac

**A free, open-source Mac cleaner with a liquid-glass interface.**
Clean junk, uninstall apps completely, map your disk and tune performance, all on your Mac with nothing sent anywhere.

[![CI](https://github.com/ClearMyCraft/clearmymac/actions/workflows/ci.yml/badge.svg)](https://github.com/ClearMyCraft/clearmymac/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/ClearMyCraft/clearmymac?include_prereleases&sort=semver)](https://github.com/ClearMyCraft/clearmymac/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/ClearMyCraft/clearmymac/total)](https://github.com/ClearMyCraft/clearmymac/releases)
[![License: GPL v3](https://img.shields.io/badge/license-GPL--3.0--or--later-blue.svg)](LICENSE)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)

[**Download**](https://github.com/ClearMyCraft/clearmymac/releases/latest) ·
[Features](#features) ·
[Build from source](#build-from-source) ·
[Contributing](CONTRIBUTING.md)

<br>

<img src="docs/screenshots/smart-care.png" width="880" alt="ClearMyMac Smart Care screen">

</div>

## Features

| | |
| --- | --- |
| ✨ **Smart Care** | One scan for system junk, caches, logs and the Trash, with a card for each category so you pick exactly what goes. |
| 📦 **Applications** | Uninstall apps together with the leftovers they scatter around `~/Library`. |
| ⚡ **Performance** | Review login and background items, see heavy processes, and free up memory. |
| 🛡️ **Protection** | Clear privacy traces and review browser extensions. |
| 🗂️ **My Clutter** | Find large and old files you forgot about. |
| 🔭 **Space Lens** | An interactive map of what fills your disk. |
| ☁️ **Cloud Cleanup** | Find local copies of cloud-storage files that take up space. |
| 💬 **Assistant** | A summary of what every section found, with one-click shortcuts. |
| 📊 **Menu bar panel** | Live CPU, memory, disk and network status, always one click away. |

**Private by design.** Every scan runs locally. ClearMyMac has no analytics and sends nothing off your Mac.
**Safe by default.** Nothing is removed until you confirm it, and removed files go to the Trash where possible.

## Screenshots

<table>
  <tr>
    <td><img src="docs/screenshots/space-lens.png" alt="Space Lens"></td>
    <td><img src="docs/screenshots/applications.png" alt="Applications"></td>
  </tr>
  <tr>
    <td align="center"><b>Space Lens</b></td>
    <td align="center"><b>Applications</b></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/performance.png" alt="Performance"></td>
    <td><img src="docs/screenshots/protection.png" alt="Protection"></td>
  </tr>
  <tr>
    <td align="center"><b>Performance</b></td>
    <td align="center"><b>Protection</b></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/my-clutter.png" alt="My Clutter"></td>
    <td><img src="docs/screenshots/assistant.png" alt="Assistant"></td>
  </tr>
  <tr>
    <td align="center"><b>My Clutter</b></td>
    <td align="center"><b>Assistant</b></td>
  </tr>
</table>

<p align="center"><img src="docs/screenshots/menu-bar.png" width="320" alt="Menu bar panel"><br><b>Menu bar panel</b></p>

<sub>Screenshots use the built-in demo mode, so all names and numbers are made up.</sub>

## Install

1. Download the latest `ClearMyMac-x.y.z.dmg` from [**Releases**](https://github.com/ClearMyCraft/clearmymac/releases/latest).
2. Open it and drag **ClearMyMac** into **Applications**.
3. On first launch, if macOS blocks the app, open **System Settings → Privacy & Security** and click **Open Anyway**.
   (Builds that aren't signed with an Apple Developer ID need this once.)

Requires macOS 14 Sonoma or later. The liquid-glass look appears on macOS 26 and falls back gracefully on older versions.
Universal binary for Apple silicon and Intel.

> [!TIP]
> Some cleanups (for example other apps' caches) need **Full Disk Access**:
> System Settings → Privacy & Security → Full Disk Access → add ClearMyMac.

## Build from source

You need **Xcode 26** (Swift 6.2 or later).

```bash
git clone https://github.com/ClearMyCraft/clearmymac.git
cd clearmymac
swift test                  # run the unit tests
./build_app.sh              # builds build/ClearMyMac.app
open build/ClearMyMac.app
```

More options:

```bash
UNIVERSAL=1 ./build_app.sh            # arm64 + x86_64
VERSION=1.0.0 ./build_app.sh          # stamp a version into Info.plist
scripts/package.sh 1.0.0              # make dist/*.dmg, *.zip and SHA256SUMS.txt
scripts/screenshots.sh                # retake the README screenshots in demo mode
```

### Demo mode

`open build/ClearMyMac.app --args --demo` starts the app with made-up data in every section, without scanning
your disk. Clean, remove, uninstall and quit actions do nothing in demo mode, so it's safe for screenshots and
presentations. Add `--demo-section=spaceLens` (or `smartCare`, `applications`, `performance`, `protection`,
`myClutter`, `cloudCleanup`, `assistant`) to open on a specific section.

## Releases

Releases are built automatically on GitHub-hosted runners:

- **Stable releases** get a version number, a `.dmg`, a `.zip` and checksums. Grab them from [Releases](https://github.com/ClearMyCraft/clearmymac/releases/latest).
- **Nightly builds** are published from every change to `main` as the [Nightly pre-release](https://github.com/ClearMyCraft/clearmymac/releases/tag/nightly), if you want the newest features early.

## Architecture

ClearMyMac is a Swift package split into small, testable modules:

```
ClearMyMac (SwiftUI app)
├── JunkScanning          system junk, caches and logs knowledge base
├── SpaceLensScanning     disk-usage tree
├── UninstallerScanning   apps and their leftovers
├── ToolkitScanning       startup items, processes, privacy, extensions, cloud, clutter
├── CleaningCore          safe removal (Trash first)
└── ScanningCore          shared scan tasks, predicates and results
```

Each scanner is a composable task filtered by predicates (name, size, date, path), which keeps the rules easy to test and extend.

## Roadmap

- [ ] Malware scanning, built on open-source engines and signature sets
- [ ] Scheduled background scans
- [ ] Finder extension and Shortcuts actions
- [ ] Localization

Ideas are welcome in [Issues](https://github.com/ClearMyCraft/clearmymac/issues).

## Contributing

Contributions of every size are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) to get started, and report security
issues privately as described in [SECURITY.md](SECURITY.md).

## License

ClearMyMac is free software, licensed under the [GNU General Public License v3.0 or later](LICENSE).
You can use, study, share and modify it freely. If you distribute a modified version, it must stay open source under
the same license.

ClearMyMac is an independent project and is not affiliated with, endorsed by or connected to any other Mac utility or its makers.
