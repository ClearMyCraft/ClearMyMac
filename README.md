<div align="center">

<a href="https://clearmycraft.com/clearmymac">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/banners/clearmymac-hero-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/brand/banners/clearmymac-hero-light.png">
    <img alt="ClearMyMac — Free, open-source macOS cleaner, uninstaller & disk space visualizer" src="docs/brand/banners/clearmymac-hero-dark.png" width="100%">
  </picture>
</a>

<p>
  <a href="https://github.com/ClearMyCraft/ClearMyMac/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/ClearMyCraft/ClearMyMac/actions/workflows/ci.yml/badge.svg?style=flat-square"></a>
  <a href="https://github.com/ClearMyCraft/ClearMyMac/releases"><img alt="Release" src="https://img.shields.io/github/v/release/ClearMyCraft/ClearMyMac?include_prereleases&sort=semver&style=flat-square&color=7a5af8"></a>
  <img alt="Swift 6 · macOS 14+" src="https://img.shields.io/badge/Swift%206-macOS%2014%2B-F05138?style=flat-square&logo=swift&logoColor=white">
  <a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-2563eb?style=flat-square"></a>
</p>

<p>
  <a href="https://github.com/ClearMyCraft/ClearMyMac/releases"><b>Download (.dmg)</b></a> ·
  <a href="https://clearmycraft.com/clearmymac"><b>Website</b></a> ·
  <a href="docs/ARCHITECTURE.md"><b>Architecture</b></a> ·
  <a href="CONTRIBUTING.md"><b>Contributing</b></a>
</p>

</div>

**ClearMyMac** is a free, open-source macOS cleaner, app uninstaller, and disk space map written in native Swift and SwiftUI (~5.5 MB universal binary for Apple Silicon & Intel).

- **Offline by default** — Zero telemetry, analytics, or surprise network calls (only the app update check and the speed test use the network, and only when you start them).
- **Nothing hidden** — Every item shows its exact file path and a plain-English reason why it is safe before you confirm.
- **Trash first** — Cleaned files move to the macOS Trash first, with 1-click restore from Cleanup History.
- **6 languages** — Switch live between English, Spanish, German, French, Japanese, and Simplified Chinese.

<p align="center">
  <img src="docs/screenshots/smart-care.png" width="900" alt="ClearMyMac Smart Care overview">
</p>

## What It Does

- **Smart Care & "System Data" Explainer** — Cleans system, browser, creative, and developer caches (`npm`, `pnpm`, `Cargo`, `Gradle`, `pip`, `Go`, Xcode, Docker, Slack, Discord, Adobe, and more), and explains what is actually inside macOS's mysterious "System Data" bucket.
- **AI Tools & Developer Project Purge** — Reclaims caches, sandboxes, and optional local models from Claude, ChatGPT/Codex, Gemini, Cursor, Windsurf, Ollama, and LM Studio, plus stale `node_modules` / `target` / `.venv` build folders (only pre-selecting projects untouched for 30+ days and locking repos with uncommitted git changes).
- **Applications & Opt-In Update Checker** — Uninstalls apps along with leftover caches and settings across `~/Library`, watches your Trash for dragged apps, and optionally checks non-App-Store apps for updates without installing anything automatically.
- **Space Lens** — Visual folder map to see what is filling your drive (drag any folder from Finder to inspect it).
- **My Clutter & Media Squeezer** — Finds large/old files, exact duplicates, and similar photos (including your Apple Photos library), and compresses oversized images and videos locally while backing up originals to Trash.
- **Protection & Privacy** — Runs an offline check for suspicious launch agents, proxies, and browser policies; removes rogue browser push notifications; strips hidden GPS/EXIF metadata from photos and PDFs; and cleans tracking parameters from copied links.
- **Performance & Local Snapshots** — Reviews login items and heavy RAM processes, thins local Time Machine snapshots, and highlights large container/VM disk images.
- **Scheduled Previews, History & Menu Bar** — Optional weekly or daily preview-only scans (never deletes unattended), low-storage alerts, Finder Quick Actions, Cleanup History with storage trends, and a lightweight menu bar monitor.

<table>
  <tr>
    <td width="50%">
      <img src="docs/screenshots/ai-tools.png" alt="ClearMyMac AI Tools view" width="100%">
      <sub><b>AI Tools</b> — Separates safe caches from opt-in worktrees, chats, and local models.</sub>
    </td>
    <td width="50%">
      <img src="docs/screenshots/space-lens.png" alt="ClearMyMac Space Lens view" width="100%">
      <sub><b>Space Lens</b> — Drill down to see which folders are using your drive.</sub>
    </td>
  </tr>
</table>

## Install

1. Download the latest `.dmg` (or rolling [**Nightly**](https://github.com/ClearMyCraft/ClearMyMac/releases/tag/nightly)) from [**GitHub Releases**](https://github.com/ClearMyCraft/ClearMyMac/releases).
2. Open the disk image and drag **ClearMyMac** into **Applications**.
3. **First launch:** Community builds are ad-hoc signed. If macOS Gatekeeper pauses the first launch, open **System Settings → Privacy & Security** and click **Open Anyway** once.
4. *(Optional)* Grant **Full Disk Access** in **System Settings → Privacy & Security** so Smart Care can scan protected app caches and Trash folders.

## Command Line (CLI)

Run scriptable scans from Terminal. Dry-run is the default; nothing is moved unless you explicitly pass `--clean` (and removals still go to Trash):

```bash
/Applications/ClearMyMac.app/Contents/MacOS/ClearMyMac --cli --dry-run
/Applications/ClearMyMac.app/Contents/MacOS/ClearMyMac --cli --dry-run --json
/Applications/ClearMyMac.app/Contents/MacOS/ClearMyMac --cli --project-purge --roots ~/Sites ~/Projects
```

## Build from Source

Requires **Xcode 26** (Swift 6.2+) on macOS 14 Sonoma or newer:

```bash
git clone https://github.com/ClearMyCraft/ClearMyMac.git
cd ClearMyMac
swift test --parallel
UNIVERSAL=1 ./build_app.sh
open build/ClearMyMac.app
```

To try the UI with synthetic sample data (no real disk scans, all deletions disabled):

```bash
open build/ClearMyMac.app --args --demo
```

## Documentation & Community

- [Architecture & safety guarantees](docs/ARCHITECTURE.md)
- [5-minute guide to adding a cleanup rule](docs/ADDING_RULES.md)
- [Roadmap](ROADMAP.md) · [Contributing](CONTRIBUTING.md) · [Good first issues](https://github.com/ClearMyCraft/ClearMyMac/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22)
- **Clear My Craft family:** [Mac](https://github.com/ClearMyCraft/ClearMyMac) · [Windows](https://github.com/ClearMyCraft/ClearMyWindows) · [iPhone](https://github.com/ClearMyCraft/ClearMyiPhone) · [Android](https://github.com/ClearMyCraft/ClearMyAndroid) · [clearmycraft.com](https://clearmycraft.com)

Licensed under [**GPL-3.0-or-later**](LICENSE).
