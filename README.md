<div align="center">

<a href="https://clearmycraft.com/clearmymac">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/banners/clearmymac-hero-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="docs/brand/banners/clearmymac-hero-light.png">
    <img alt="ClearMyMac — Free, open-source macOS cleaner, app uninstaller & Space Lens disk map in pure Swift 6" src="docs/brand/banners/clearmymac-hero-dark.png" width="100%">
  </picture>
</a>

<br>

<p>
  <a href="https://github.com/ClearMyCraft/ClearMyMac/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/ClearMyCraft/ClearMyMac/actions/workflows/ci.yml/badge.svg?style=flat-square"></a>
  <a href="https://github.com/ClearMyCraft/ClearMyMac/releases"><img alt="Release" src="https://img.shields.io/github/v/release/ClearMyCraft/ClearMyMac?include_prereleases&sort=semver&style=flat-square&color=7a5af8"></a>
  <a href="https://github.com/ClearMyCraft/ClearMyMac/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/ClearMyCraft/ClearMyMac/total?style=flat-square&color=10b981"></a>
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white">
  <img alt="macOS 14+ Universal" src="https://img.shields.io/badge/macOS%2014%2B-Universal-111827?style=flat-square&logo=apple">
  <img alt="0 Network Calls" src="https://img.shields.io/badge/privacy-offline-0ea5e9?style=flat-square">
  <a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-2563eb?style=flat-square"></a>
</p>

<p>
  <a href="https://clearmycraft.com/clearmymac"><b>Website</b></a> ·
  <a href="https://github.com/ClearMyCraft/ClearMyMac/releases"><b>Download (.dmg)</b></a> ·
  <a href="https://github.com/ClearMyCraft/ClearMyMac/releases/tag/nightly"><b>Nightly</b></a> ·
  <a href="docs/ADDING_RULES.md"><b>5-Min Rule Guide</b></a> ·
  <a href="docs/ARCHITECTURE.md"><b>Architecture</b></a> ·
  <a href="https://github.com/ClearMyCraft/ClearMyMac/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22"><b>Good First Issues</b></a> ·
  <a href="https://github.com/ClearMyCraft/ClearMyMac/discussions"><b>Discussions</b></a>
</p>

</div>

> [!TIP]
> **Want to contribute your first open-source Swift PR in 5 minutes?** Read our step-by-step [**Adding a Cleanup or Uninstaller Rule tutorial (`docs/ADDING_RULES.md`)**](docs/ADDING_RULES.md) or grab an open [**`good first issue`**](https://github.com/ClearMyCraft/ClearMyMac/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22). Not writing Swift today? [**Propose a safe app cache / leftover path**](https://github.com/ClearMyCraft/ClearMyMac/issues/new?template=scanner_rule.yml)!

<table>
  <tr>
    <td width="25%" valign="top">
      <h3>🔒 100% Local &amp; Private</h3>
      Every scanner runs exclusively on your Mac. Zero analytics, zero accounts, zero crash beacons, and zero network code in the binary.
    </td>
    <td width="25%" valign="top">
      <h3>🗑️ Trash-First Safety</h3>
      Nothing is deleted until you inspect and confirm it. Removals go to macOS Trash first via <code>FileManager.trashItem</code> wherever possible.
    </td>
    <td width="25%" valign="top">
      <h3>⚡ Pure Swift 6 (~5.5 MB)</h3>
      A featherweight native SwiftUI universal binary (<code>arm64</code> + <code>x86_64</code>) with macOS 26 Liquid Glass — no Electron, no root daemons.
    </td>
    <td width="25%" valign="top">
      <h3>🧩 Composable Rules</h3>
      Every cleanup rule is a small, symlink-safe, unit-tested Swift predicate (path, age, size, bundle ID) anyone can audit or extend.
    </td>
  </tr>
</table>

<p align="center">
  <img src="docs/screenshots/smart-care.png" width="940" alt="ClearMyMac Smart Care screen showing 11.65 GB of system junk, Trash bins and development caches grouped into transparent selection cards">
  <br>
  <sub><b>Smart Care</b> — Unified scan across system junk, Trash bins, and developer build caches, with per-category review cards.<br>
  <i>All repository screenshots are captured in built-in <code>--demo</code> mode using synthetic sample data.</i></sub>
</p>

## Why ClearMyMac Exists

| Capability | **ClearMyMac (Open Source)** | Commercial Cleaners | Manual Finder / `rm -rf` |
| :--- | :--- | :--- | :--- |
| **Cost &amp; License** | **100% Free forever · `GPL-3.0-or-later`** | \$35–\$90/yr subscription or 500 MB trial cap | Free |
| **Telemetry &amp; Privacy** | **0 network calls · 100% offline** | Analytics SDKs, accounts, upsell popups | Offline |
| **Deletion Safety** | **Explicit review + macOS Trash-first** | Opaque one-click cleanup rules | High risk of permanent data loss |
| **App Footprint** | **~5.5 MB pure Swift 6 universal binary** | 150–400 MB bundle + persistent root helpers | Built-in |
| **App Uninstaller** | **Groups `.app` + 13 `~/Library` locations** | Closed proprietary database | Leaves orphan caches &amp; containers |
| **Auditability** | **Every predicate &amp; CI build open on GitHub** | Closed-source binary | Manual inspection |

## Ten Native Tools in One App

| Tool | What it does |
| :--- | :--- |
| ✨ **Smart Care** | Unified scan across system junk, app caches, logs, development build artifacts (`DerivedData`, simulators), and Trash bins with per-category selection cards. |
| 🧠 **AI Tools** | Reclaim gigabytes from **Claude &amp; Claude Code**, **ChatGPT &amp; Codex**, **Gemini &amp; Antigravity**, **xAI Grok**, **Cursor/Windsurf/Copilot**, local LLM caches (**Ollama, LM Studio, HuggingFace**), and parallel agent git worktrees — while protecting logins, API keys, and `CLAUDE.md`/`AGENTS.md` rules. |
| 📦 **Applications** | Complete app uninstaller that locates the `.app` bundle alongside scattered preferences, caches, containers, and `Application Support` leftovers across 13 `~/Library` directories. |
| 🔭 **Space Lens** | Interactive multi-level visual map of folders and files filling your drive so multi-gigabyte directories stand out immediately. |
| ⚡ **Performance** | Review login items and background launch agents, inspect heavy CPU/memory processes, and free up purgeable memory. |
| 🛡️ **Protection** | Clear local privacy traces and audit installed browser extensions from a single screen. |
| 🗂️ **My Clutter** | Surface large, old, and forgotten downloads, disk images, and archives filtered by size and age predicates. |
| ☁️ **Cloud Cleanup** | Spot local copies of synced cloud-storage files occupying physical SSD space. |
| 💬 **Assistant** | At-a-glance digest of findings across every scanner with one-click shortcuts to review or clean. |
| 📊 **Menu Bar Panel** | Live CPU, memory, battery, disk capacity, Wi-Fi throughput, and uptime gauges always one click away in the macOS menu bar. |

## Built for the AI Coding Era

Modern AI desktop apps and terminal coding agents quietly leave tens of gigabytes of VM bundles, Chromium/Electron caches, orphan git worktrees, JSONL transcripts, generated images, and model weights across `~/Library` and hidden dotfiles. **AI Tools** organizes them into four strict safety tiers:

<p align="center">
  <img src="docs/screenshots/ai-tools.png" width="940" alt="ClearMyMac AI Tools screen showing 26.76 GB across Claude Code, ChatGPT & Codex, Gemini, Grok, Cursor, agent git worktrees, memories and local LLM weights">
  <br>
  <sub><b>AI Tools</b> — Separates safe-by-default caches &amp; VM sandboxes from opt-in agent git worktrees, memories/transcripts, and local LLM weights.</sub>
</p>

| Tier | Default Policy | Covered Tools &amp; Artifacts |
| :--- | :--- | :--- |
| **Caches, Logs &amp; Sandboxes** | ✅ **Selected** (100% reconstructible) | Claude Cowork Linux VM (`vm_bundles`), simulator builds, Claude/Codex/Gemini/Grok/Cursor/Windsurf/Copilot caches, Crashpad dumps, shell snapshots &amp; diagnostic logs |
| **Agent Git Worktrees** | 🔒 **Opt-in** (Dirty branches locked from bulk select) | Central pools (`~/.codex/worktrees`, `~/.cursor/worktrees`, `~/.claude/worktrees`), in-repo `.claude/worktrees`, external linked `.git/worktrees/*/gitdir` checkouts &amp; stale metadata |
| **Memories, Sessions &amp; Media** | 🔒 **Opt-in** (Unchecked by default) | Claude project `.jsonl` transcripts &amp; `MEMORY.md` auto-memories (cleaned independently), Codex generated images &amp; thread history, Grok sessions, and inactive Antigravity browser evidence |
| **Local Model Weights** | 🔒 **Opt-in** (Unchecked by default) | Multi-gigabyte downloaded weights in HuggingFace Hub (`~/.cache/huggingface`), Ollama (`~/.ollama/models`), and LM Studio (`~/.lmstudio/models`) |

> [!NOTE]
> **Logins &amp; Rules Stay Untouched:** `AIToolsScanner` hard-excludes `auth.json`, `.credentials.json`, `oauth_creds.json`, `settings.json`, `config.toml`, `mcp.json`, `Cookies`, and `CLAUDE.md` / `AGENTS.md` / `GEMINI.md` files.

## Visual Tour

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/screenshots/space-lens.png" alt="ClearMyMac Space Lens interactive disk space map" width="100%">
      <br>
      <sub><b>Space Lens</b> — Drill down interactively into folders and files occupying your disk.</sub>
      <h3>See where every gigabyte went</h3>
      Navigate your home folder or external volumes visually without waiting on terminal trees. Spot bloated caches, forgotten VM images, and oversized media folders in seconds, then reveal in Finder or move straight to Trash.
    </td>
    <td width="50%" valign="top">
      <img src="docs/screenshots/applications.png" alt="ClearMyMac Applications uninstaller showing associated ~/Library leftovers" width="100%">
      <br>
      <sub><b>Applications</b> — Uninstall apps cleanly together with hidden <code>~/Library</code> leftovers.</sub>
      <h3>Uninstall without orphan clutter</h3>
      Dragging an app to the Trash leaves megabytes or gigabytes behind in <code>Application Support</code>, <code>Caches</code>, <code>Containers</code>, and <code>Preferences</code>. ClearMyMac groups every associated path under each app while protecting shared vendor helpers.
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
      Quickly surface multi-gigabyte <code>.dmg</code> installers, <code>.zip</code> archives, old screen recordings, and stale downloads sitting untouched for months.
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

| Channel | Artifact | Architecture | Integrity |
| :--- | :--- | :--- | :--- |
| **Latest Release** | [`ClearMyMac-<ver>.dmg`](https://github.com/ClearMyCraft/ClearMyMac/releases/latest) / `.zip` | Universal (`arm64` Apple Silicon + `x86_64` Intel) | `SHA256SUMS.txt` |
| **Rolling Nightly** | [`ClearMyMac Nightly`](https://github.com/ClearMyCraft/ClearMyMac/releases/tag/nightly) (`.dmg` &amp; `.zip`) | Universal (`arm64` + `x86_64`) from `main` | `SHA256SUMS.txt` |

1. Download the `.dmg` from [**GitHub Releases**](https://github.com/ClearMyCraft/ClearMyMac/releases) (stable or rolling [**Nightly**](https://github.com/ClearMyCraft/ClearMyMac/releases/tag/nightly)).
2. *(Optional)* Verify your download checksum:
   ```bash
   shasum -a 256 -c SHA256SUMS.txt --ignore-missing
   ```
3. Open the `.dmg` and drag **ClearMyMac** into **Applications**.
4. **First launch on macOS Gatekeeper:** Community builds that are ad-hoc signed without an Apple Developer ID certificate show a one-time notice on first launch. Open **System Settings → Privacy &amp; Security** and click **Open Anyway** once.
5. **Optional Full Disk Access:** Grant **Full Disk Access** under **System Settings → Privacy &amp; Security → Full Disk Access** so Smart Care can inspect protected third-party app caches and Trash bins.

## Build from Source &amp; Demo Mode

Requires **Xcode 26** (Swift 6.2+) on macOS 14 Sonoma or newer:

```bash
git clone https://github.com/ClearMyCraft/ClearMyMac.git
cd ClearMyMac
swift test --parallel                 # run unit tests in temporary fixtures
UNIVERSAL=1 ./build_app.sh            # build universal arm64 + x86_64 app bundle
open build/ClearMyMac.app
```

Launch synthetic **`--demo` mode** (zero disk scanning, all destructive operations disabled — safe for UI work and `scripts/screenshots.sh`):

```bash
open build/ClearMyMac.app --args --demo --demo-section=spaceLens
```

## Modular Swift 6 Architecture

<p align="center">
  <a href="docs/ARCHITECTURE.md">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/brand/banners/architecture-dark.png">
      <source media="(prefers-color-scheme: light)" srcset="docs/brand/banners/architecture-light.png">
      <img alt="ClearMyMac Swift 6 modular package architecture" src="docs/brand/banners/architecture-dark.png" width="100%">
    </picture>
  </a>
</p>

Read the full deep dive in [**`docs/ARCHITECTURE.md`**](docs/ARCHITECTURE.md) and learn how to extend `JunkScanning` or `UninstallerScanning` in [**`docs/ADDING_RULES.md`**](docs/ADDING_RULES.md).

## The Clear My Craft Family

**ClearMyMac** is the flagship release of [**Clear My Craft**](https://clearmycraft.com) — an open-source studio building honest, local-first system cleaners across desktop, mobile, and living-room platforms:

| &nbsp;Icon&nbsp; | Product | Platform | What it's for | Status &amp; Link |
| :---: | :--- | :--- | :--- | :--- |
| <img src="Resources/LogoMark.png" alt="ClearMyMac" width="34" height="34"> | **ClearMyMac** | macOS 14+ | System junk, AI tools &amp; agent worktrees, app uninstaller, Space Lens &amp; menu bar health | **Shipping Now** · [Website](https://clearmycraft.com/clearmymac) |
| <img src="docs/brand/icon-windows.svg" alt="Clear My Windows / PC" width="34" height="34"> | **Clear My Windows / PC** | Windows 11 | Temp/installer caches, Win32/MSIX leftover cleanup, startup &amp; disk treemap | **Open Call** · [Roadmap](https://clearmycraft.com/roadmap#windows) |
| <img src="docs/brand/icon-linux.svg" alt="Clear My Linux" width="34" height="34"> | **Clear My Linux** | Linux Desktop &amp; CLI | Systemd journals, orphaned package/Flatpak/Snap caches, containers &amp; `~/.cache` | **Open Call** · [Roadmap](https://clearmycraft.com/roadmap#linux) |
| <img src="docs/brand/icon-android.svg" alt="Clear My Android" width="34" height="34"> | **Clear My Android** | Android | Zero-network residual cache cleanup, orphaned APKs &amp; duplicate media finder | **Open Call** · [Roadmap](https://clearmycraft.com/roadmap#android) |
| <img src="docs/brand/icon-iphone.svg" alt="Clear My iPhone" width="34" height="34"> | **Clear My iPhone** | iOS | 100% on-device duplicate bursts, oversized video/screenshot clutter &amp; storage lens | **Open Call** · [Roadmap](https://clearmycraft.com/roadmap#iphone) |
| <img src="docs/brand/icon-android-tv.svg" alt="Clear My Android TV" width="34" height="34"> | **Clear My Android TV** | Android TV / Google TV | D-pad remote UI to reclaim tight 8–32 GB TV storage from runaway streaming caches | **Open Call** · [Roadmap](https://clearmycraft.com/roadmap#android-tv) |

<br>

<h3 align="center">Come build with us</h3>

<p align="center">
  Add a single <code>~/Library</code> leftover rule, expand developer cache predicates, translate the interface into your native language,
  audit filesystem safety, or co-architect <b>Clear My Windows/PC</b>, <b>Linux</b>, <b>Android</b>, <b>iPhone</b>, or <b>Android TV</b>.
</p>

<p align="center">
  <a href="docs/ADDING_RULES.md"><b>5-Minute Rule Tutorial</b></a> ·
  <a href="https://github.com/ClearMyCraft/ClearMyMac/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22"><b>Good First Issues</b></a> ·
  <a href="CONTRIBUTING.md"><b>Contributing Guide</b></a> ·
  <a href="ROADMAP.md"><b>Roadmap</b></a> ·
  <a href="https://github.com/ClearMyCraft/ClearMyMac/discussions"><b>Discussions</b></a> ·
  <a href="SECURITY.md"><b>Security Policy</b></a>
</p>

---

## License &amp; Independence

ClearMyMac is free software licensed under the [GNU General Public License v3.0 or later](LICENSE) (`GPL-3.0-or-later`). The Clear My Craft crest and brand assets in [`docs/brand/`](docs/brand/BRAND.md) identify official Clear My Craft distributions; see <https://clearmycraft.com/brand>.

<sub>macOS, Finder, Swift, SwiftUI, Xcode, and Apple Silicon are trademarks of Apple Inc. ClearMyMac and Clear My Craft are independent open-source projects and are not affiliated with, endorsed by, or connected to Apple Inc. or any commercial Mac cleaner vendor.</sub>

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=ClearMyCraft/ClearMyMac&type=Date&legend=top-left)](https://www.star-history.com/#ClearMyCraft/ClearMyMac&Date)

<p align="center">
  <a href="https://clearmycraft.com"><img alt="Clear My Craft" src="docs/brand/clearmycraft-logo-tight-1024.png" width="30" height="30"></a><br>
  <sub>Crafted in the open by <a href="https://clearmycraft.com"><b>Clear My Craft</b></a> and contributors worldwide.</sub>
</p>
