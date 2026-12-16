# Changelog

All notable changes to ClearMyMac are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **Coding Agents in AI Tools**: Aider, Cline, Roo Code, Zed, Continue, goose and OpenCode. Rebuildable caches and logs (including Aider's per-repo `.aider.tags.cache.v4`) are selected by default; task history, workspace checkpoints, chat sessions and undo snapshots stay opt-in. `oauth-keys.env`, `config.yaml`, `service.json` and `.env` are never touched.
- **Curated uninstaller footprints**: VS Code (and Insiders, VSCodium), Cursor, JetBrains IDEs, Android Studio, Xcode, Chrome, Brave and Edge caches, Zoom, Microsoft Teams, OBS, DaVinci Resolve, Steam, UTM, Google Drive and Unity Hub now uninstall with the folders that the name and bundle-ID match missed.
- **User Data & Settings group**: projects, VMs, game libraries, settings and extensions found during an uninstall are listed but never pre-selected, including in bulk uninstall and Trash Sentinel cleanups.
- **Shortcuts & App Intents**: three actions for Shortcuts, Spotlight and Siri. *Preview Reclaimable Space* runs a read-only Smart Care scan and returns the bytes it would select, *Get Free Disk Space* returns free space on the startup disk, and *Open ClearMyMac Tool* opens any tool. None of them removes anything. `build_app.sh` now emits Swift const values and runs `appintentsmetadataprocessor` (`scripts/extract_appintents_metadata.sh`) so the SwiftPM-built app ships `Metadata.appintents` like an Xcode build; `APPINTENTS=0` turns it off.
- **Accessibility pass**: every result row (Smart Scan, Uninstaller, AI Tools, Space Lens, Protection, Performance, My Clutter, Cloud Cleanup) is now one VoiceOver element with a button trait, a spoken Selected / Not selected value and Select / Deselect actions, and can be reached and toggled from the keyboard (Space toggles, Return opens or expands) with a visible focus ring. Space Lens adds VoiceOver rotors for sub-folders and selected items, a spoken map summary, and ⌘↑ for the enclosing folder. Reduce Motion stops every looping effect and skips entrance, spin-in and confetti animations; Increase Contrast switches glass cards and checkboxes to opaque fills and solid borders.

## [0.2.1] - 2026-12-13

### Added
- **Complete 6-Language Whole-App Localization (`en`, `es`, `de`, `fr`, `ja`, `zh-Hans`)**: Bundled `Resources/Localizations/*.lproj/Localizable.strings` (575 keys per locale with 100% key parity) and expanded `AppLocalizer` so switching languages in Settings (`⌘,`) immediately translates every visible screen, hero intro, scan/stop orb, post-scan overview card, tab strip, detail list, context menu, confirmation dialog, `"Why safe"` note, `"System Data"` explainer bucket & storage-bug card, Cleanup History & Storage Trends sheet, Menu Bar popover, and Settings pane without restarting.

## [0.2.0] - 2026-12-12

### Added
- **Scheduled Preview Scans, Low-Storage Alerts & Headless CLI (`--cli --dry-run --json`)**: User LaunchAgent scheduler that previews reclaimable junk without ever deleting automatically, plus low-SSD notifications and machine-readable CLI mode.
- **Plain-Language `"System Data"` Explainer & Cleanup History**: Top-bar breakdown of macOS `System Data` buckets with known OS storage-bloat detectors, plus persistent Cleanup History with 1-click Trash restore, per-item `"Why safe"` explanations, `.txt` audit log export, and storage growth trends.
- **Developer Project Purge, Similar Photos & Media Squeezer**: Finds rebuildable `node_modules`, `target`, `.venv`, `.next`, `Pods`, and `DerivedData` build folders (pre-selecting only 30+ day untouched, clean-git projects), 64-bit `dHash` + `PhotoKit` visually similar photo bursts, and on-device `ImageIO` / hardware `HEVC` media compression with Trash backup.
- **Scam Web Push Revoker, Offline Persistence Audit, Opt-In App Updater & Finder Integration**: Audits and backs up browser push permissions across Safari, Chrome, Brave, Edge, Arc, and Firefox; runs a 100% offline rule-based audit of LaunchAgents, LaunchDaemons, browser policies, and PAC proxies; offers an opt-in-only non-App-Store update checker (Appcast XML & Homebrew Cask, offline by default); and integrates `NSServices` + Finder Quick Actions + Trash leftover sentinel.
- **AI Tools**: Dedicated cleanup section for AI desktop apps & CLI coding agents (**Claude Desktop & Claude Code**, **OpenAI ChatGPT & Codex**, **Google Gemini & Antigravity**, **xAI Grok**, **Cursor, Windsurf & Copilot**, and **Ollama, LM Studio & HuggingFace**).
  - Separates safe-by-default reconstructible caches, logs, and VM sandboxes from strictly opt-in agent git worktrees, local memories/session transcripts/generated media, and downloaded LLM weights.
  - Discovers central agent worktree pools (`~/.codex/worktrees`, `~/.cursor/worktrees`, `~/.claude/worktrees`), in-repo `.claude/worktrees`, external linked `<repo>/.git/worktrees/*/gitdir` checkouts, and stale deleted worktree metadata, flagging branches with uncommitted local edits.
  - Hard-excludes logins, API keys, MCP configs, and rule files (`auth.json`, `.credentials.json`, `settings.json`, `config.toml`, `mcp.json`, `CLAUDE.md`, `AGENTS.md`, `GEMINI.md`).
- **Native macOS Settings & Path Exclusions (`⌘,`)**: Persistent exclusion list (`IgnoreStore`) for folders, caches, worktrees, and apps, plus default removal behavior and sound toggles.
- **Drag-and-Drop `.app` Uninstaller**: Drop any `.app` bundle onto ClearMyMac to immediately inspect its bundle and `~/Library` preferences, caches, and containers.
- **Developer Toolchain Caches**: Expanded Smart Care `.devJunk` with safe-to-rebuild package and build caches (`npm`, `pnpm`, `Bun`, `Yarn Berry`, `Cargo`, `Gradle`, `Python uv`, `pip`, `Go build`, `SwiftPM`, and `watchOS` / `tvOS` / `visionOS` DeviceSupport).
- **Keyboard Shortcuts, Search Filters & Context Menus**: Added `⌘1`–`⌘9` tool navigation, `⌘R` scan shortcut, instant search filters in Smart Care, Applications, and AI Tools, and universal right-click row menus (`Show in Finder`, `Copy Path`, `Add to Exclusions`).

### Changed
- **Refined Native macOS Design System**: Replaced rounded toy typography, rainbow gradient headers, twinkling starfield backdrop, confetti bursts, and glossy shine-sweep pills with crisp SF Pro typography, a stable grouped sidebar, calm static dark surfaces, and zero-shadow 120 Hz card lists.

### Performance
- **Kernel-Batched Filesystem Engine (`ScanningShims`)**: Replaced per-file `Foundation.FileManager` / `URLResourceValues` traversal with a C `getattrlistbulk` + 8-worker `dispatch_apply` work-stealing subtree walker (`CMMSumTree` / `CMMReadDirBulk`) using integer `(dev, ino)` hard-link deduplication (`os_unfair_lock`).
- **Concurrent Multi-Stage Scanners**: Removed the 4-second Smart Care floor; overlapped `CompoundScanTask` categories, `UninstallScanner` `.app` sizing + `~/Library` leftover lookup (`quickInstalledBundleIDs()`), `AIToolsScanner` providers/worktrees, shallow-parallel + deep-sync `SpaceLensScanner`, single-pass dataless-aware `CloudStorageMapper`, and 32 KB `pread` edge-prehashed `ClutterScanner`.
- **120 Hz Smooth SwiftUI & CoreAnimation Pipeline**: Eliminated nested `NSHostingView` (`IsolatedHostingView`) `CoreAutoLayout` constraint storms and offloaded continuous `HeroIllustration`, `HeroScanButton`, and `GlowRing` motion from main-thread `TimelineView` loops to WindowServer-composited `CALayer` `CABasicAnimation`s; isolated root busy-state observation (`BusyStateObserver`); added bounded `@2x` `96×96` rasterized `FileIcon` caching (`UTType` zero-I/O fast path); replaced `ByteCountFormatter` ICU allocations with zero-allocation `Theme.byteString`; eliminated per-pill live `CABackdropLayer` `.liquidGlass(interactive: true)` & Gaussian entrance blurs; downscaled `AuroraLayerView` to `1.0×` at 18 Hz; precomputed `LensSunburst` hover geometry; and switched `SystemStatusMonitor` to non-blocking Mach CPU tick deltas (`ToolkitReadCPUTicks`) paused when inactive.

## [0.1.0] - 2026-12-11

### Added
- Smart Care: one-click scan for system junk, caches, logs and trash.
- Applications: uninstaller that finds and removes an app's leftover files.
- Performance: login/startup items, running processes and memory relief.
- Protection: privacy traces and browser extension review.
- My Clutter: large and old files.
- Space Lens: interactive disk-usage map.
- Cloud Cleanup: local copies of cloud-storage files.
- Assistant: a summary of what each section found, with shortcuts to act on it.
- Menu bar panel with live CPU, memory, disk and network status.
- Demo mode (`--demo`) with made-up data for screenshots and presentations.
- Liquid-glass SwiftUI interface with a custom app icon.

[0.2.1]: https://github.com/ClearMyCraft/clearmymac/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/ClearMyCraft/clearmymac/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/ClearMyCraft/clearmymac/releases/tag/v0.1.0
