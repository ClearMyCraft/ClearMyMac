# ClearMyMac Architecture & Safety Engineering

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="brand/banners/architecture-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="brand/banners/architecture-light.png">
    <img alt="ClearMyMac Swift 6 modular package architecture graph" src="brand/banners/architecture-dark.png" width="100%">
  </picture>
</p>

ClearMyMac is a native **Swift 6** package (`Package.swift`) compiled as a single ~5.5 MB universal macOS application (`arm64` + `x86_64`) with zero third-party telemetry or Electron/web-view dependencies.

---

## Three-Layer Package Boundaries

### Layer 1 — Executable SwiftUI App (`Sources/ClearMyMac`)

- **`GlassKit.swift` & `Theme.swift`:** Implements macOS 26 native Liquid Glass materials with automatic translucent fallback on macOS 14 Sonoma and macOS 15 Sequoia.
- **Section Engines & Views:** Ten dedicated feature views (`SmartScanView`, `UninstallerView`, `SpaceLensView`, `PerformanceSection`, `ProtectionSection`, `MyClutterSection`, `CloudCleanupSection`, `AIToolsSection`, `AssistantSection`, and `MenuBarPanel`).
- **`DemoMode.swift` (`--demo`):** Injects deterministic synthetic findings across all ten tools without reading the local disk, and turns every destructive button into a safe no-op for UI testing and `scripts/screenshots.sh`.

### Layer 2 — Domain Scanner Modules

| Target | Responsibility | Key Types |
| :--- | :--- | :--- |
| `JunkScanning` | System caches, logs, Trash bins, and Xcode/developer caches | `JunkKnowledgeBase`, `CategoryScanTask`, `SmartScanTaskFactory` |
| `UninstallerScanning` | Installed `.app` enumeration & 13-folder `~/Library` leftover matching | `ApplicationsMapper`, `LeftoverLocator`, `ApplicationsTerminator` |
| `SpaceLensScanning` | Concurrent hierarchical disk-usage tree & directory size aggregation | `SpaceLensScanner`, `SpaceLensNode` |
| `ToolkitScanning` (+ `ToolkitShims` C target) | Login items, background agents, live processes, browser extensions, privacy traces, cloud caches, large/old clutter, and AI tools & coding-agent worktrees | `StartupItemsScanner`, `ProcessScanner`, `BrowserExtensionScanner`, `CloudStorageMapper`, `ClutterScanner`, `AIToolsScanner` |

### Layer 3 — Composable Foundation & Safe Removal

- **`ScanningCore` (+ `ScanningShims` C target):**
  - `ScanTask` & `CompoundScanTask` — concurrent, cancellable `async throws` tasks reporting weighted, lock-throttled (60 ms) progress through `ProgressSink`.
  - `ScanPredicate` — composable `Sendable` value filters (`FileSizePredicate`, `FileAgePredicate`, `FileNamePredicate`, `CompoundPredicate`).
  - `DirectoryWalker` & `ScanningShims` — kernel-batched 64 KB `getattrlistbulk` directory enumeration (`CMMReadDirBulk`) and 8-worker `dispatch_apply` work-stealing subtree sizing (`CMMSumTree`) with `O_NOFOLLOW` symlink isolation and `(dev, ino)` hard-link deduplication.
- **`CleaningCore`:**
  - `FileRemover` protocol with `MoveToTrashFileRemover` (`FileManager.default.trashItem`) as the primary removal strategy so users can restore accidentally cleaned items from the macOS Trash.
  - `CleaningProcessor` — cooperatively checks `Task.isCancelled` between items and returns a structured `CleanOutcome` (`freed`, `failed`, `strategy`).

---

## Defense-in-Depth Filesystem Guarantees

1. **No Implicit Deletion:** Scanners return immutable `Sendable` models (`ScannedItem`, `UninstallPlan`, `Leftover`). Only an explicit user confirmation inside the UI invokes `CleaningProcessor.clean(...)`.
2. **Symlink Isolation:** Candidate discovery explicitly checks `resourceValues(forKeys: [.isSymbolicLinkKey])` and ignores symlinks so crafted symlinks inside a cache folder cannot redirect cleanup to another directory.
3. **Apple & Live-Vendor Protection:** `LeftoverLocator.systemPrefixes` (`com.apple.`, `apple.`, `is.workflow.`, `org.swift.`) and `belongsToInstalledApp` (vendor prefix matching + `LSCopyApplicationURLsForBundleIdentifier`) ensure active apps and shared vendor group containers are never misclassified as orphans.
4. **Zero Network Surface:** No `URLSession`, socket, or analytics code exists anywhere in the package graph.
