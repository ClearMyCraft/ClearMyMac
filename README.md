<div align="center">

<a href="https://clearmycraft.com/clearmymac">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/banners/clearmymac-hero-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/brand/banners/clearmymac-hero-light.png">
    <img alt="ClearMyMac — Free, open-source macOS cleaner, uninstaller & disk space map in Swift 6" src="docs/brand/banners/clearmymac-hero-dark.png" width="100%">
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

**ClearMyMac** is a free, open-source macOS cleaner, app uninstaller, and disk space visualizer written in pure **Swift 6** and **SwiftUI** (~5.5 MB universal binary for Apple Silicon & Intel).

Every scan runs **100% locally** with zero telemetry or network calls, shows exact file paths before anything is touched, and moves items to the **macOS Trash** first wherever possible.

<p align="center">
  <img src="docs/screenshots/smart-care.png" width="900" alt="ClearMyMac Smart Care overview">
</p>

## What's Inside

- **Smart Care & Plain-Language "System Data" Explainer** — One-click scan across system caches, logs, Trash bins, Xcode build artifacts, developer toolchain caches (`npm`, `pnpm`, `Bun`, `Yarn`, `Cargo`, `Gradle`, `uv`, `pip`, `Go`, `SwiftPM`), creative & messaging caches (Adobe, DaVinci Resolve, Discord, Slack, Teams, WhatsApp), local iPhone/iPad backups, Mail/Messages attachments, and malformed `.plist` preferences — plus a plain-language **System Data Explainer** that splits opaque macOS storage into named buckets and flags known macOS storage bugs (4K Aerial wallpaper cache, staged OS updates, crash report accumulation, CloudDocs sync staging).
- **Developer Project Purge, Similar Photos (`PhotoKit`) & Media Squeezer (`My Clutter`)** — Reclaim stale per-project build directories (`node_modules`, `.next`, `dist`, `build`, `target`, `.venv`, `Pods`, `.gradle`, `.build`) verified against project manifests, pre-selecting **only projects untouched for 30+ days** while locking repositories with uncommitted git changes. Includes perceptual 64-bit `dHash` + Laplacian sharpness **Similar Photos** (across user folders AND opt-in **Apple Photos Library** via `PhotoKit`), plus an on-device **Media Squeezer** (`ImageIO` & hardware `HEVC` video compression with automatic macOS Trash backup of originals).
- **Cleanup History, 1-Click Trash Restore & Storage Trends** — Every rule and scanned item carries an inline *"Why safe"* explanation. The **History** ledger logs every cleanup with 1-click **Restore from Trash**, plain-text `.txt` audit export, and **Storage Trend** deltas (*"What grew since last scan"*).
- **Scheduled Preview Scans, Low-Storage Alerts, Finder Quick Actions & Trash Sentinel** — Opt-in user `LaunchAgent` runs weekly or daily **preview-only** scans (never deletes unattended!) and alerts when free disk space drops below your threshold. Includes 1-click **Finder Quick Actions** (`Inspect in ClearMyMac Space Lens` & `Uninstall with ClearMyMac` in `~/Library/Services`) and event-driven `O_EVTONLY` **Trash Sentinel** (`0.0%` idle CPU) watching `~/.Trash` for newly trashed `.app` bundles.
- **Headless CLI (`--cli --dry-run --json`) & 6-Language Live Localization** — Scriptable dry-run auditing, JSON reporting, developer project purge previews, and Trash-first `--clean` right from Terminal, plus instant UI localization across **English, Español, Deutsch, Français, 日本語, and 简体中文**.
- **AI Tools** — Reclaim space from **Claude & Claude Code**, **ChatGPT & Codex**, **Gemini & Antigravity**, **xAI Grok**, **Cursor / Windsurf / Copilot**, **Ollama / LM Studio / HuggingFace**, and parallel agent git worktrees — while keeping logins, API keys, and `CLAUDE.md` / `AGENTS.md` rules untouched.
- **Applications & Opt-In Update Checker** — Uninstall apps cleanly (or drag any `.app` onto the window) together with leftover caches, preferences, and containers across `~/Library` — plus an **Opt-In Update Checker** (*off by default*, badged `OFFLINE BY DEFAULT · OPT-IN NETWORK`) that checks Appcast XML release feeds and Homebrew Casks without installing anything automatically.
- **Space Lens** — Interactive visual map of folders and files filling your disk (or drop any folder from Finder to map it directly).
- **Protection, Persistence Audit & Privacy Scrubber** — Rule-based 100% offline **Adware & Persistence Audit** across `LaunchAgents`, `LaunchDaemons`, Browser Managed Policies, PAC proxies, and Configuration Profiles (showing exact rule IDs and reasons); rogue/scareware browser **Web Push** revoker across Chrome, Brave, Edge, Arc, Vivaldi, Opera, Firefox, and Safari; hidden GPS/EXIF/PDF metadata stripper; and `utm_*` / `fbclid` / `gclid` link scrubber.
- **Performance & Local Snapshots** — Audit login items, spot orphaned or unsigned launch agents, quit heavy RAM consumers, thin local APFS Time Machine snapshots, and inspect container/VM virtual disk footprints (`Docker.raw`, `OrbStack`, `UTM`, `Parallels`).
- **Exclusions, Menu Bar & Assistant** — Persistent path & app exclusions (`⌘,`), instant search & right-click context actions across every scanner, 1-click clipboard link sanitizer, and live CPU, memory, disk, battery, and Wi-Fi status in the menu bar.

<table>
  <tr>
    <td width="50%">
      <img src="docs/screenshots/ai-tools.png" alt="AI Tools cleanup view" width="100%">
      <sub><b>AI Tools</b> — Safe caches &amp; sandboxes vs. opt-in worktrees, memories &amp; local models.</sub>
    </td>
    <td width="50%">
      <img src="docs/screenshots/space-lens.png" alt="Space Lens disk usage view" width="100%">
      <sub><b>Space Lens</b> — Drill into the directories occupying your drive.</sub>
    </td>
  </tr>
</table>

## Install

1. Download the latest `.dmg` (or rolling [**Nightly**](https://github.com/ClearMyCraft/ClearMyMac/releases/tag/nightly)) from [**GitHub Releases**](https://github.com/ClearMyCraft/ClearMyMac/releases).
2. Open the disk image and drag **ClearMyMac** into **Applications**.
3. **First launch:** Community builds are ad-hoc signed without an Apple Developer ID certificate. If macOS Gatekeeper pauses first launch, open **System Settings → Privacy & Security** and click **Open Anyway** once.
4. *(Optional)* Grant **Full Disk Access** in **System Settings → Privacy & Security** so Smart Care can inspect protected app caches and Trash bins.

## Build from Source

Requires **Xcode 26** (Swift 6.2+) on macOS 14 Sonoma or newer:

```bash
git clone https://github.com/ClearMyCraft/ClearMyMac.git
cd ClearMyMac
swift test --parallel
UNIVERSAL=1 ./build_app.sh
open build/ClearMyMac.app
```

To preview the UI safely with synthetic sample data (zero disk reads, all removals disabled):

```bash
open build/ClearMyMac.app --args --demo
```

### Headless CLI Mode (Dry-Run & JSON)

Run preview scans from Terminal or automation scripts (defaults to `--dry-run`, never deletes unless `--clean` is explicitly passed, and always moves to Trash):

```bash
/Applications/ClearMyMac.app/Contents/MacOS/ClearMyMac --cli --dry-run
/Applications/ClearMyMac.app/Contents/MacOS/ClearMyMac --cli --dry-run --json
/Applications/ClearMyMac.app/Contents/MacOS/ClearMyMac --cli --project-purge --roots ~/Sites ~/Projects
```

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for package boundaries and safety guarantees, and [`docs/ADDING_RULES.md`](docs/ADDING_RULES.md) to add a cleanup or uninstaller rule in a few minutes.

## Contributing & License

Contributions, bug reports, translations, and new app-cleanup rules are welcome — check out [`CONTRIBUTING.md`](CONTRIBUTING.md), [`ROADMAP.md`](ROADMAP.md), or open [`good first issue`](https://github.com/ClearMyCraft/ClearMyMac/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22) tickets.

Part of [**Clear My Craft**](https://clearmycraft.com) · Licensed under [**GPL-3.0-or-later**](LICENSE).
