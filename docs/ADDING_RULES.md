# 5-Minute Guide: Adding a Cleanup or Uninstaller Rule

One of the highest-impact ways to contribute to **ClearMyMac** is expanding our open, unit-tested knowledge base of developer caches, application caches, and `~/Library` uninstaller leftovers.

Because every rule in ClearMyMac is a small, pure **Swift 6 `Sendable`** struct tested against temporary directories, you can write and verify your first rule in about five minutes.

---

## Before You Write a Rule: The Red Lines

Every rule must pass all five Clear My Craft safety laws:

1. **Reconstructible or truly orphaned:** A `JunkScanning` cache rule must target files that the app or toolchain **recreates automatically** without losing user work, logins, or licenses. A folder called `cache` or `tmp` can still hold chats or installed plugins, so check the vendor's documentation and link it in your pull request.
2. **Never touch sensitive paths:** Never target `~/Library/Keychains`, `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, browser password/cookie stores (outside dedicated opt-in privacy tools), user SQLite document databases, or Apple system prefixes (`com.apple.*`).
3. **Symlink-safe:** Never follow symbolic links outside the intended cache directory (`DirectoryWalker` and `LeftoverLocator` skip symlinks by design).
4. **Parameterized `home: URL`:** Always accept `home: URL = FileManager.default.homeDirectoryForCurrentUser` in `init` so unit tests run inside an isolated temporary directory — **never** against a real Mac home folder.

---

## Recipe A: Adding a Developer or App Cache Knowledge Base (`JunkScanning`)

Open [`Sources/JunkScanning/KnowledgeBase.swift`](../Sources/JunkScanning/KnowledgeBase.swift). Every knowledge base conforms to `JunkKnowledgeBase`:

```swift
public protocol JunkKnowledgeBase: Sendable {
    var scanRoots: [URL] { get }
}
```

### 1. Define your `JunkKnowledgeBase` struct

For example, to add safe Rust/Cargo registry & git download caches or Homebrew download caches:

```swift
public struct RustCargoJunkKnowledgeBase: JunkKnowledgeBase {
    public let scanRoots: [URL]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let cargo = home.appendingPathComponent(".cargo", isDirectory: true)
        scanRoots = [
            cargo.appendingPathComponent("registry/cache", isDirectory: true),
            cargo.appendingPathComponent("git/db", isDirectory: true),
        ]
    }
}
```

> [!IMPORTANT]
> Notice that we target `.cargo/registry/cache` and `.cargo/git/db` — **never** `.cargo/bin` (installed binaries) or `.cargo/credentials.toml` (crates.io auth token)!

### 2. Wire it into `SmartScanTaskFactory`

In [`Sources/JunkScanning/JunkScanTasks.swift`](../Sources/JunkScanning/JunkScanTasks.swift), register a `CategoryScanTask` under `.devJunk` (for developer toolchains) or `.systemJunk` (for general app caches/logs):

```swift
CategoryScanTask(
    label: "Rust & Cargo Caches",
    category: .devJunk,
    roots: RustCargoJunkKnowledgeBase().scanRoots,
    weight: 1
)
```

### 3. Filter with composable `ScanPredicate`s when needed

If only files matching a minimum age, minimum byte size, or filename pattern are safe to clean, compose predicates from [`Sources/ScanningCore/Predicates.swift`](../Sources/ScanningCore/Predicates.swift):

```swift
let staleArchives = CompoundPredicate(mode: .all, predicates: [
    FileSizePredicate(minimumBytes: 50 * 1024 * 1024),   // >= 50 MB
    FileAgePredicate(olderThan: 30 * 24 * 60 * 60),     // untouched for 30+ days
    FileNamePredicate { $0.hasSuffix(".dmg") || $0.hasSuffix(".pkg") }
])
```

---

## Recipe B: Improving App Leftover Detection (`UninstallerScanning`)

Open [`Sources/UninstallerScanning/LeftoverLocator.swift`](../Sources/UninstallerScanning/LeftoverLocator.swift).

`LeftoverLocator` inspects 13 standard `~/Library` locations (`Preferences`, `Caches`, `Application Support`, `Saved Application State`, `Containers`, `Group Containers`, `Logs`, `LaunchAgents`, `LaunchDaemons`, `WebKit`, `Cookies`, `HTTPStorages`, `Suggestions`) and normalizes:

- `group.` and `groups.` prefixes
- 10-character Apple Developer Team ID prefixes (e.g. `6N38VWS5BX.ru.keepcoder.Telegram`)
- Helper suffixes (e.g. `.ShipIt`, `.helper`) so **data belonging to any still-installed app or vendor sibling is never flagged as an orphan**.

When improving `LeftoverLocator`, always add both a **positive match test** and a **false-positive guard test** in [`Tests/UninstallerScanningTests/LeftoverLocatorTests.swift`](../Tests/UninstallerScanningTests/LeftoverLocatorTests.swift):

```swift
func testMyNewVendorHelperIsProtectedWhileInstalled() {
    let installed: Set<String> = ["com.example.studio"]
    let id = LeftoverLocator.orphanBundleID(of: "AB12CD34EF.group.com.example.studio.helper")
    XCTAssertNotNil(id)
    XCTAssertTrue(LeftoverLocator.belongsToInstalledApp(id!, installed: installed))
}
```

---

## Recipe C: Adding an AI Tool or Coding Agent Path (`ToolkitScanning`)

Open [`Sources/ToolkitScanning/AIToolsScanner.swift`](../Sources/ToolkitScanning/AIToolsScanner.swift).

`AIToolsScanner` categorizes AI desktop app and CLI coding-agent storage (Claude & Claude Code, ChatGPT & Codex, Gemini & Antigravity, xAI Grok, Cursor/Windsurf/Copilot, and Ollama/LM Studio/HuggingFace) into four strict safety tiers:

- **`.cachesAndLogs` (`defaultSelected: true`):** 100% reconstructible caches, logs, shell snapshots, and VM sandboxes.
- **`.worktrees` (`defaultSelected: false`):** Parallel agent git worktrees (with automatic uncommitted-change detection via `git status --porcelain`).
- **`.memoriesAndHistory` (`defaultSelected: false`):** Opt-in local transcripts, auto-memories, and generated media.
- **`.modelWeights` (`defaultSelected: false`):** Opt-in multi-gigabyte local LLM downloads.

To add a new AI tool cache or opt-in artifact, append a `Spec` entry to `AIToolsScanner.specs` (never targeting credentials, `auth.json`, `settings.json`, `config.toml`, `mcp.json`, or `CLAUDE.md` / `AGENTS.md` / `GEMINI.md` instruction files), and add a test in [`Tests/ToolkitScanningTests/AIToolsScannerTests.swift`](../Tests/ToolkitScanningTests/AIToolsScannerTests.swift).

---

## Verify Locally & Open Your PR

```bash
swift test --parallel
./build_app.sh
open build/ClearMyMac.app --args --demo
```

Once `swift test` and `./build_app.sh` succeed, open a pull request — CI on `macos-26` will automatically build a universal (`arm64` + `x86_64`) bundle and run the full test suite!
