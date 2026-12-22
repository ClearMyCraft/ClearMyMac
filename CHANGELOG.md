# Changelog

All notable changes to ClearMyMac are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.4.0] - 2026-12-22

### Fixed
- **Smart Care no longer selects things you cannot rebuild.** Xcode archives and Trash items are listed but not selected, and Trash items are listed one by one instead of as a single entry.
- **Caches of macOS itself** (`com.apple.*`) are listed but not selected.
- **Similar photos** are selected only when they were taken within 10 seconds of the best shot and are not a favorite. Before, every photo that looked alike was selected.
- **Mail attachments** you opened are listed but not selected. One that you edited may be saved only there.
- **AI Tools:** saved Gemini CLI chats are treated as history instead of a cache, and installed Claude Code plugins are no longer offered as a download cache.
- **Uninstaller:** removing one app no longer picks up files of a sibling such as VS Code Insiders or Chrome Canary.
- **Project Purge and AI worktrees:** a folder is selected only when Git confirms there is nothing uncommitted. A missing, failing or slow Git now counts as uncommitted work, and repositories are found however deep the folder is.
- **Exclusions** inside a folder are respected: a cache that holds an excluded file is no longer removed as a whole, on any screen or from the command line.
- **Startup items** you remove go to the Trash and can be restored from Cleanup History.
- **Command line:** `--roots` works as documented, and a misspelled option is an error instead of being ignored.
- After a cleanup, the app says items were removed and that emptying the Trash gives the space back.

### Added
- A final safety check that refuses to remove system folders, keychains, SSH and cloud credentials, saved browser passwords, shared folders such as `~/Library/Caches` itself, and files inside photo libraries, whichever screen asks.

### Changed
- `/private/var/log` is no longer scanned, because only macOS can remove those logs.

## [0.3.0] - 2026-12-18

### Added
- **Coding Agents in AI Tools**: Added Aider, Cline, Roo Code, Zed, Continue, goose, and OpenCode. Rebuildable caches and logs are selected by default while task history, workspace checkpoints, chat sessions, and undo snapshots remain opt-in (credentials and config files are never touched).
- **Curated app uninstaller footprints**: Added footprints for VS Code (and Insiders, VSCodium), Cursor, JetBrains IDEs, Android Studio, Xcode, Chrome/Brave/Edge caches, Zoom, Teams, OBS, DaVinci Resolve, Steam, UTM, Google Drive, and Unity Hub, with a separate opt-in **User Data & Settings** group that is never pre-selected.
- **Shortcuts & App Intents**: Added three read-only actions (*Preview Reclaimable Space*, *Get Free Disk Space*, and *Open ClearMyMac Tool*) for Shortcuts, Spotlight, and Siri, with App Intents metadata extraction wired into `build_app.sh`.
- **Accessibility pass**: Improved VoiceOver labels and traits across all result rows, full keyboard navigation (Space/Return/focus ring), Space Lens rotors and `⌘↑`, Reduce Motion support, and Increase Contrast styling.

## [0.2.2] - 2026-12-18

### Changed
- Rewrote `README.md`, `CONTRIBUTING.md`, and `ROADMAP.md` for clarity and readability.
- Updated GitHub issue and pull request templates, and aligned community health files with `ClearMyCraft/.github`.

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

[Unreleased]: https://github.com/ClearMyCraft/ClearMyMac/compare/v0.4.0...main
[0.4.0]: https://github.com/ClearMyCraft/ClearMyMac/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/ClearMyCraft/ClearMyMac/compare/v0.2.2...v0.3.0
[0.2.2]: https://github.com/ClearMyCraft/ClearMyMac/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/ClearMyCraft/ClearMyMac/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/ClearMyCraft/ClearMyMac/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/ClearMyCraft/ClearMyMac/releases/tag/v0.1.0
