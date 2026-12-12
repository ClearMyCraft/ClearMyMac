# Changelog

All notable changes to ClearMyMac are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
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

[Unreleased]: https://github.com/ClearMyCraft/clearmymac/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/ClearMyCraft/clearmymac/releases/tag/v0.1.0
