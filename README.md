<p align="center">
  <a href="https://clearmycraft.com">
    <img src="docs/brand/clearmycraft-logo-tight-1024.png" width="34" height="34" alt="Clear My Craft crest" align="absmiddle">
    &nbsp;<b>CLEAR MY CRAFT</b>
  </a>
</p>

<p align="center">
  <img src="Resources/LogoMark.png" width="132" height="132" alt="ClearMyMac icon: a 3D Mac display with aurora liquid-glass screen, squeegee sweep and four sparkles">
</p>

<h1 align="center">ClearMyMac</h1>

<p align="center">
  <b>A free, open-source Mac cleaner, app uninstaller, and disk space visualizer with a native liquid-glass interface.</b><br>
  Clean system junk and developer caches, uninstall apps with scattered <code>~/Library</code> leftovers, map your SSD,<br>
  and monitor live Mac health — built in pure Swift 6, 100% offline, and yours.
</p>

<p align="center">
  <a href="https://github.com/ClearMyCraft/ClearMyMac/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/ClearMyCraft/ClearMyMac/actions/workflows/ci.yml/badge.svg?style=flat-square"></a>
  <a href="https://github.com/ClearMyCraft/ClearMyMac/releases"><img alt="Release" src="https://img.shields.io/github/v/release/ClearMyCraft/ClearMyMac?include_prereleases&sort=semver&style=flat-square&color=7a5af8"></a>
  <a href="https://github.com/ClearMyCraft/ClearMyMac/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/ClearMyCraft/ClearMyMac/total?style=flat-square&color=10b981"></a>
  <img alt="100% Swift 6" src="https://img.shields.io/badge/100%25-Swift%206-F05138?style=flat-square&logo=swift&logoColor=white">
  <img alt="macOS 14+ · Apple Silicon & Intel" src="https://img.shields.io/badge/macOS%2014%2B-Apple%20Silicon%20%26%20Intel-111827?style=flat-square&logo=apple">
  <a href="LICENSE"><img alt="License: GPL-3.0-or-later" src="https://img.shields.io/badge/license-GPL--3.0--or--later-2563eb?style=flat-square"></a>
</p>

<p align="center">
  <a href="https://clearmycraft.com/clearmymac"><b>ClearMyMac on clearmycraft.com</b></a> ·
  <a href="https://github.com/ClearMyCraft/ClearMyMac/releases/latest"><b>Download (.dmg)</b></a> ·
  <a href="https://github.com/ClearMyCraft/ClearMyMac/releases/tag/nightly">Nightly Build</a> ·
  <a href="https://clearmycraft.com/roadmap">All Clear My Craft Apps</a>
</p>

<br>

<p align="center">
  <img src="docs/screenshots/smart-care.png" width="920" alt="ClearMyMac Smart Care screen showing 11.65 GB of system junk, Trash bins and development caches grouped into transparent selection cards">
  <br>
  <sub><b>Smart Care</b> — One scan across system junk, Trash bins, and developer build caches, with per-category review cards.<br>
  <i>All screenshots are rendered in built-in <code>--demo</code> mode using synthetic sample data.</i></sub>
</p>

> [!NOTE]
> **ClearMyMac is built in the open for the whole world to participate in.** System cleaners touch your most personal files, so every path rule, predicate, and universal build is public and auditable. [**Propose a cleanup rule**](https://github.com/ClearMyCraft/ClearMyMac/issues/new/choose), [**join Discussions**](https://github.com/ClearMyCraft/ClearMyMac/discussions), or read [**CONTRIBUTING.md**](CONTRIBUTING.md).

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#visual-tour">Visual Tour</a> ·
  <a href="#install">Install</a> ·
  <a href="#build-from-source">Build from Source</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="#roadmap">Roadmap</a> ·
  <a href="#the-clear-my-craft-family">Clear My Craft Family</a> ·
  <a href="CONTRIBUTING.md">Contributing</a>
</p>

<br>

<table>
  <tr>
    <td width="25%" valign="top">
      <h3>🔒 100% Local &amp; Private</h3>
      Every scanner runs exclusively on your Mac. Zero analytics, zero accounts, zero crash beacons, and zero network calls.
    </td>
    <td width="25%" valign="top">
      <h3>🗑️ Trash-First Safety</h3>
      Nothing is deleted until you inspect and confirm it. Removals go to macOS Trash wherever possible so you stay in control.
    </td>
    <td width="25%" valign="top">
      <h3>⚡ Pure Swift 6 (~5.5 MB)</h3>
      A featherweight native SwiftUI universal binary (<code>arm64</code> + <code>x86_64</code>) with macOS 26 Liquid Glass — no Electron, no background bloat.
    </td>
    <td width="25%" valign="top">
      <h3>🧩 Composable Rules</h3>
      Every cleanup rule is a small, unit-tested Swift predicate (path, age, size, bundle ID) that anyone can audit or extend.
    </td>
  </tr>
</table>

<br>

## Features

Nine focused tools inside one native macOS app:

| Tool | What it does |
| :--- | :--- |
| ✨ **Smart Care** | Unified scan across system junk, app caches, logs, development build artifacts (`DerivedData`, simulators), and Trash bins with per-category selection cards. |
| 📦 **Applications** | Complete app uninstaller that locates the `.app` bundle alongside scattered preferences, caches, containers, and `Application Support` leftovers in `~/Library`. |
| 🔭 **Space Lens** | Interactive multi-level visual map of folders and files filling your drive so multi-gigabyte directories stand out immediately. |
| ⚡ **Performance** | Review login items and background launch agents, inspect heavy CPU/memory processes, and free up purgeable memory. |
| 🛡️ **Protection** | Clear local privacy traces and audit installed browser extensions from a single screen. |
| 🗂️ **My Clutter** | Surface large, old, and forgotten downloads, disk images, and archives filtered by size and age predicates. |
| ☁️ **Cloud Cleanup** | Spot local copies of synced cloud-storage files occupying physical SSD space. |
| 💬 **Assistant** | At-a-glance digest of findings across every scanner with one-click shortcuts to review or clean. |
| 📊 **Menu Bar Panel** | Live CPU, memory, battery, disk capacity, Wi-Fi throughput, and uptime gauges always one click away in the macOS menu bar. |

<br>

## Visual Tour

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/screenshots/space-lens.png" alt="ClearMyMac Space Lens interactive disk space map" width="100%">
      <br>
      <sub><b>Space Lens</b> — Drill down interactively into folders and files occupying your disk.</sub>
      <h3>See where every gigabyte went</h3>
      Navigate your home folder or external volumes visually without waiting on clunky terminal trees. Spot bloated caches, forgotten VM images, and oversized media folders in seconds, then reveal in Finder or move straight to Trash.
    </td>
    <td width="50%" valign="top">
      <img src="docs/screenshots/applications.png" alt="ClearMyMac Applications uninstaller showing associated ~/Library leftovers" width="100%">
      <br>
      <sub><b>Applications</b> — Uninstall apps cleanly together with hidden <code>~/Library</code> leftovers.</sub>
      <h3>Uninstall without orphan clutter</h3>
      Dragging an app to the Trash leaves megabytes or gigabytes behind in <code>Application Support</code>, <code>Caches</code>, <code>Containers</code>, and <code>Preferences</code>. ClearMyMac groups every associated path under each app so you can review and remove them together.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/screenshots/performance.png" alt="ClearMyMac Performance screen inspecting login items, launch agents and active processes" width="100%">
      <br>
      <sub><b>Performance</b> — Audit login items, launch agents, and resource-hungry processes.</sub>
      <h3>Keep startup lean and responsive</h3>
      Inspect which background helpers and login agents launch silently at boot, spot runaway processes, and reclaim memory without installing persistent kernel extensions or root daemons.
    </td>
    <td width="50%" valign="top">
      <img src="docs/screenshots/protection.png" alt="ClearMyMac Protection screen showing local privacy traces and browser extensions" width="100%">
      <br>
      <sub><b>Protection</b> — Review local privacy traces and installed browser extensions.</sub>
      <h3>Audit privacy traces locally</h3>
      Review browser extensions and clear local activity traces from one transparent checklist — with zero cloud telemetry watching what you clean.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/screenshots/my-clutter.png" alt="ClearMyMac My Clutter screen listing large and old forgotten files" width="100%">
      <br>
      <sub><b>My Clutter</b> — Filter large, stale downloads and archives by size and age.</sub>
      <h3>Reclaim space from forgotten files</h3>
      Quickly surface multi-gigabyte `.dmg` installers, `.zip` archives, old recordings, and stale downloads sitting untouched for months.
    </td>
    <td width="50%" valign="top">
      <img src="docs/screenshots/assistant.png" alt="ClearMyMac Assistant overview screen summarizing scanner findings" width="100%">
      <br>
      <sub><b>Assistant</b> — Unified health digest with one-click navigation across every tool.</sub>
      <h3>One-glance Mac health digest</h3>
      See everything ClearMyMac found across junk, clutter, startup items, and disk usage in one calm summary view with direct action shortcuts.
    </td>
  </tr>
</table>

<p align="center">
  <img src="docs/screenshots/menu-bar.png" width="340" alt="ClearMyMac live menu bar popover showing Mac Health, Macintosh HD, Memory, Battery, CPU, Wi-Fi speed and Uptime">
  <br>
  <sub><b>Menu Bar Panel</b> — Live storage, memory, battery, CPU load, Wi-Fi throughput, and one-click Smart Care from your macOS menu bar.</sub>
</p>

## Install

### Download Prebuilt Universal Binary (macOS 14 Sonoma+)

| Channel | Artifact | Architecture | Checksums |
| :--- | :--- | :--- | :--- |
| **Latest Release** | [`ClearMyMac-<ver>.dmg`](https://github.com/ClearMyCraft/ClearMyMac/releases/latest) / `.zip` | Universal (`arm64` Apple Silicon + `x86_64` Intel) | `SHA256SUMS.txt` |
| **Rolling Nightly** | [`ClearMyMac Nightly`](https://github.com/ClearMyCraft/ClearMyMac/releases/tag/nightly) (`.dmg` & `.zip`) | Universal (`arm64` + `x86_64`) from `main` | `SHA256SUMS.txt` |

1. Download the latest `.dmg` from [**GitHub Releases**](https://github.com/ClearMyCraft/ClearMyMac/releases) (stable or rolling [**Nightly**](https://github.com/ClearMyCraft/ClearMyMac/releases/tag/nightly)).
2. *(Optional)* Verify the download against `SHA256SUMS.txt`:
   ```bash
   shasum -a 256 -c SHA256SUMS.txt --ignore-missing
   ```
3. Open the `.dmg` and drag **ClearMyMac** into **Applications**.
4. **First launch note:** Community builds that are ad-hoc signed rather than signed with a paid Apple Developer ID certificate will show a macOS Gatekeeper prompt on first launch. Open **System Settings → Privacy & Security** and click **Open Anyway** once.

> [!TIP]
> **Full Disk Access (optional):** To scan protected third-party app caches and Trash bins across your user profile, open **System Settings → Privacy & Security → Full Disk Access** and enable **ClearMyMac**.
>
> **macOS compatibility:** Requires **macOS 14 Sonoma** or newer. The native Liquid Glass material activates automatically on **macOS 26** and falls back cleanly on macOS 14 and 15.

## Build from Source

Requires **Xcode 26** (Swift 6.2 or later).

```bash
git clone https://github.com/ClearMyCraft/ClearMyMac.git
cd ClearMyMac
swift test                  # run the unit test suite
./build_app.sh              # build build/ClearMyMac.app
open build/ClearMyMac.app
```

Packaging & universal build options:

```bash
UNIVERSAL=1 ./build_app.sh            # universal arm64 + x86_64 release bundle
VERSION=1.0.0 ./build_app.sh          # stamp semantic version into Info.plist
scripts/package.sh 1.0.0              # create dist/*.dmg, *.zip, and SHA256SUMS.txt
scripts/screenshots.sh                # recapture all README screenshots in --demo mode
```

### Safe Synthetic Demo Mode (`--demo`)

```bash
open build/ClearMyMac.app --args --demo
open build/ClearMyMac.app --args --demo --demo-section=spaceLens
```

`--demo` populates every section with deterministic synthetic sample data without scanning your disk, and disables all destructive clean/remove/uninstall/quit operations so it is 100% safe for UI development, reviews, and screenshots (`smartCare`, `applications`, `performance`, `protection`, `myClutter`, `spaceLens`, `cloudCleanup`, `assistant`).

## Architecture

ClearMyMac is structured as a modular **Swift 6** package (`Package.swift`) with strict concurrency and focused, testable targets:

```text
ClearMyMac (SwiftUI app & liquid-glass UI kit)
├── JunkScanning          system junk, developer caches & logs knowledge base
├── SpaceLensScanning     concurrent disk-usage tree builder
├── UninstallerScanning   app bundle discovery & ~/Library leftover matcher
├── ToolkitScanning       login items, processes, privacy, extensions, cloud, clutter
├── CleaningCore          Trash-first removal & system-path safety guards
└── ScanningCore          composable scan tasks, predicates & typed results
```

## Roadmap

Near-term priorities (see [`ROADMAP.md`](ROADMAP.md) and [open issues](https://github.com/ClearMyCraft/ClearMyMac/issues)):

- [ ] **Open Malware & Adware Scanner** built on transparent open-source engines and community signature sets
- [ ] **Expanded App Leftover Knowledge Base** covering hundreds of popular macOS & developer apps
- [ ] **Scheduled Background Health Checks** (opt-in, lightweight, zero background bloat)
- [ ] **Finder Extension & macOS Shortcuts Actions**
- [ ] **Global Localization & VoiceOver / RTL Polish**

## The Clear My Craft Family

**ClearMyMac** is the flagship release of [**Clear My Craft**](https://clearmycraft.com) — an open-source studio building honest, local-first system cleaners across desktop, mobile, and living-room platforms:

| | Product | Platform | What it's for | Status | Learn More |
| :---: | :--- | :--- | :--- | :--- | :--- |
| <img src="Resources/LogoMark.png" alt="ClearMyMac" width="32" height="32"> | **ClearMyMac** | macOS 14+ | System junk, app uninstaller, Space Lens, startup & menu bar health | **Shipping Now** | [clearmycraft.com/clearmymac](https://clearmycraft.com/clearmymac) |
| <img src="docs/brand/icon-windows.svg" alt="Clear My Windows / PC" width="32" height="32"> | **Clear My Windows / PC** | Windows 11 | Temp/installer caches, Win32/MSIX leftover cleanup, startup impact & disk treemap | **Roadmap · Open Call** | [clearmycraft.com/roadmap](https://clearmycraft.com/roadmap#windows) |
| <img src="docs/brand/icon-linux.svg" alt="Clear My Linux" width="32" height="32"> | **Clear My Linux** | Linux Desktop & CLI | Systemd journals, orphaned package/Flatpak/Snap caches, container layers & `~/.cache` | **Roadmap · Open Call** | [clearmycraft.com/roadmap](https://clearmycraft.com/roadmap#linux) |
| <img src="docs/brand/icon-android.svg" alt="Clear My Android" width="32" height="32"> | **Clear My Android** | Android | Zero-network residual cache cleanup, orphaned APKs & duplicate media finder | **Roadmap · Open Call** | [clearmycraft.com/roadmap](https://clearmycraft.com/roadmap#android) |
| <img src="docs/brand/icon-iphone.svg" alt="Clear My iPhone" width="32" height="32"> | **Clear My iPhone** | iOS | 100% on-device duplicate bursts, oversized video/screenshot clutter & storage lens | **Roadmap · Open Call** | [clearmycraft.com/roadmap](https://clearmycraft.com/roadmap#iphone) |
| <img src="docs/brand/icon-android-tv.svg" alt="Clear My Android TV" width="32" height="32"> | **Clear My Android TV** | Android TV / Google TV | D-pad remote UI to reclaim tight 8–32 GB TV storage from runaway streaming caches | **Roadmap · Open Call** | [clearmycraft.com/roadmap](https://clearmycraft.com/roadmap#android-tv) |

<br>

<h3 align="center">Come build with us</h3>

<p align="center">
  Whether you want to add a single <code>~/Library</code> leftover rule for your favorite Mac app, write Swift unit tests,
  translate the UI into your language, audit filesystem safety, or co-architect <b>Clear My Windows/PC</b>, <b>Linux</b>,
  <b>Android</b>, <b>iPhone</b>, or <b>Android TV</b> — you're welcome here.
</p>

<p align="center">
  <a href="CONTRIBUTING.md"><b>Contributing Guide</b></a> ·
  <a href="https://github.com/ClearMyCraft/ClearMyMac/issues/new/choose"><b>Propose a Cleanup Rule</b></a> ·
  <a href="https://github.com/ClearMyCraft/ClearMyMac/discussions"><b>Discussions</b></a> ·
  <a href="SECURITY.md"><b>Security Policy</b></a> ·
  <a href="https://clearmycraft.com"><b>clearmycraft.com</b></a>
</p>

---

## License & Independence

ClearMyMac is free software licensed under the [GNU General Public License v3.0 or later](LICENSE) (`GPL-3.0-or-later`). You can use, study, audit, share, and modify it freely; any distributed derivative must remain free and open source under the same license.

The Clear My Craft crest and brand assets in [`docs/brand/`](docs/brand/BRAND.md) identify official Clear My Craft distributions; see <https://clearmycraft.com/brand> for press and brand usage guidelines.

<sub>macOS, Finder, Swift, SwiftUI, Xcode, and Apple Silicon are trademarks of Apple Inc. ClearMyMac and Clear My Craft are independent open-source projects and are not affiliated with, endorsed by, or connected to Apple Inc. or any commercial Mac cleaner vendor.</sub>

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=ClearMyCraft/ClearMyMac&type=Date&legend=top-left)](https://www.star-history.com/#ClearMyCraft/ClearMyMac&Date)

<p align="center">
  <a href="https://clearmycraft.com"><img alt="Clear My Craft" src="docs/brand/clearmycraft-logo-tight-1024.png" width="30" height="30"></a><br>
  <sub>Crafted in the open by <a href="https://clearmycraft.com"><b>Clear My Craft</b></a> and contributors worldwide.</sub>
</p>
