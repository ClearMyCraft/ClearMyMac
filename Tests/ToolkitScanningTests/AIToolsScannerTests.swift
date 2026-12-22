import XCTest
import ScanningCore
import CleaningCore
@testable import ToolkitScanning

final class AIToolsScannerTests: XCTestCase {
    private func makeTempHome() throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("aitools-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func writeBytes(_ count: Int, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: count).write(to: url)
    }

    private func runGit(_ args: [String], in cwd: URL) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        proc.currentDirectoryURL = cwd
        proc.arguments = args
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0, "git \(args.joined(separator: " ")) failed")
    }

    func testDetectsAllProvidersSeparatesTranscriptsFromMemoriesAndProtectsCredentials() async throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        // 1. Safe reconstructible caches & logs across providers
        try writeBytes(16_384, to: home.appendingPathComponent("Library/Application Support/Claude/vm_bundles/rootfs.img"))
        try writeBytes(4_096, to: home.appendingPathComponent("Library/Caches/claude-cli-nodejs/pkg.bin"))
        try writeBytes(8_192, to: home.appendingPathComponent("Library/Caches/com.openai.chat/http.cache"))
        try writeBytes(4_096, to: home.appendingPathComponent(".codex/logs_2.sqlite"))
        try writeBytes(6_144, to: home.appendingPathComponent("Library/Caches/com.google.GeminiMacOS/asset.bin"))
        try writeBytes(5_120, to: home.appendingPathComponent(".grok/cache/index.bin"))
        try writeBytes(12_288, to: home.appendingPathComponent("Library/Application Support/Cursor/CachedData/v8.bin"))
        try writeBytes(7_168, to: home.appendingPathComponent(".continue/index/lancedb/chunks.lance"))

        // 2. Opt-in memories, transcripts, generated media & model weights
        try writeBytes(10_240, to: home.appendingPathComponent(".claude/projects/-Users-jane-Sites-demo/session-1.jsonl"))
        try writeBytes(2_048, to: home.appendingPathComponent(".claude/projects/-Users-jane-Sites-demo/memory/MEMORY.md"))
        try writeBytes(9_216, to: home.appendingPathComponent(".codex/generated_images/mockup.png"))
        try writeBytes(3_072, to: home.appendingPathComponent(".grok/sessions/chat-01.jsonl"))
        try writeBytes(4_096, to: home.appendingPathComponent("Library/Application Support/Code/User/globalStorage/saoudrizwan.claude-dev/tasks/1712/ui_messages.json"))
        try writeBytes(32_768, to: home.appendingPathComponent(".cache/huggingface/hub/models--demo/weights.safetensors"))

        // 3. Protected credentials, configs & rule files that MUST NEVER be surfaced
        let protectedPaths = [
            ".claude/.credentials.json",
            ".claude/settings.json",
            ".claude/CLAUDE.md",
            ".codex/auth.json",
            ".codex/config.toml",
            ".codex/AGENTS.md",
            ".grok/auth.json",
            ".grok/config.toml",
            ".gemini/oauth_creds.json",
            ".gemini/GEMINI.md",
            ".aider/oauth-keys.env",
            ".continue/config.yaml",
        ]
        for rel in protectedPaths {
            try writeBytes(512, to: home.appendingPathComponent(rel))
        }

        // 4. Symlink cache directory (must be skipped so external targets are never traversed/deleted)
        let outsideTarget = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: outsideTarget) }
        try writeBytes(20_480, to: outsideTarget.appendingPathComponent("secret.bin"))
        try FileManager.default.createSymbolicLink(
            at: home.appendingPathComponent("Library/Caches/copilot"),
            withDestinationURL: outsideTarget
        )

        let scanner = AIToolsScanner(home: home, workspaceRoots: [], inspectGitStatus: false)
        let results = await scanner.scan()

        // Every provider should be represented
        let providers = Set(results.artifacts.map(\.provider))
        XCTAssertEqual(providers, Set(AIProvider.allCases))

        // Safety tiering: ONLY cachesAndLogs are default-selected; memories, worktrees & modelWeights are opt-in
        let caches = results.items(in: .cachesAndLogs)
        XCTAssertFalse(caches.isEmpty)
        XCTAssertTrue(caches.allSatisfy(\.isDefaultSelected))

        let memories = results.items(in: .memoriesAndHistory)
        XCTAssertFalse(memories.isEmpty)
        XCTAssertTrue(memories.allSatisfy { !$0.isDefaultSelected })

        let weights = results.items(in: .modelWeights)
        XCTAssertEqual(weights.count, 1)
        XCTAssertFalse(weights[0].isDefaultSelected)

        // Claude project transcripts and auto-memory must be surfaced independently with `memory` excluded from transcript cleanup
        let transcriptItem = memories.first { $0.title.hasPrefix("Claude Code Transcripts") }
        let memoryItem = memories.first { $0.title.hasPrefix("Claude Auto-Memory") }
        XCTAssertNotNil(transcriptItem)
        XCTAssertNotNil(memoryItem)
        XCTAssertEqual(transcriptItem?.excludedChildNames, ["memory"])
        XCTAssertTrue(transcriptItem?.cleanChildrenOnly == true)
        XCTAssertGreaterThan(transcriptItem?.bytes ?? 0, 0)
        XCTAssertGreaterThan(memoryItem?.bytes ?? 0, 0)

        // Protected filenames and symlinked copilot dir must never appear in results
        for item in results.artifacts {
            XCTAssertFalse(AIToolsScanner.protectedFileNames.contains(item.url.lastPathComponent), "Leaked protected file \(item.url)")
            XCTAssertNotEqual(item.url.lastPathComponent, "copilot", "Symlinked directory should be skipped")
        }
    }

    func testDiscoversNestedCentralLinkedAndStaleGitWorktreesWithDirtyDetection() async throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let sites = home.appendingPathComponent("Sites", isDirectory: true)
        let primaryRepo = sites.appendingPathComponent("clearmy-demo", isDirectory: true)
        try FileManager.default.createDirectory(at: primaryRepo, withIntermediateDirectories: true)

        try runGit(["init", "-b", "main"], in: primaryRepo)
        try runGit(["config", "user.email", "jane@example.com"], in: primaryRepo)
        try runGit(["config", "user.name", "Jane Doe"], in: primaryRepo)
        try writeBytes(2_048, to: primaryRepo.appendingPathComponent("README.md"))
        try runGit(["add", "README.md"], in: primaryRepo)
        try runGit(["commit", "-m", "Initial commit"], in: primaryRepo)

        // 1. Clean external linked worktree (simulating `/tmp/claude-.../worktree` linked via `.git/worktrees/*/gitdir`)
        let cleanExternalWT = home.appendingPathComponent("scratch-claude/feat-clean", isDirectory: true)
        try FileManager.default.createDirectory(at: cleanExternalWT.deletingLastPathComponent(), withIntermediateDirectories: true)
        try runGit(["worktree", "add", "-b", "claude/feat-clean", cleanExternalWT.path], in: primaryRepo)

        // 2. Dirty 2-level nested central Codex worktree (`~/.codex/worktrees/8a2c/clearmy-demo`)
        let dirtyCodexWT = home.appendingPathComponent(".codex/worktrees/8a2c/clearmy-demo", isDirectory: true)
        try FileManager.default.createDirectory(at: dirtyCodexWT.deletingLastPathComponent(), withIntermediateDirectories: true)
        try runGit(["worktree", "add", "-b", "codex/wip-dirty", dirtyCodexWT.path], in: primaryRepo)
        try writeBytes(1_024, to: dirtyCodexWT.appendingPathComponent("UNCOMMITTED.swift"))

        // 3. Stale worktree metadata whose checkout directory was deleted without `git worktree prune`
        let vanishingWT = home.appendingPathComponent("scratch-claude/vanished-wt", isDirectory: true)
        try runGit(["worktree", "add", "-b", "claude/vanished", vanishingWT.path], in: primaryRepo)
        try FileManager.default.removeItem(at: vanishingWT)

        let scanner = AIToolsScanner(home: home, workspaceRoots: [sites], inspectGitStatus: true)
        let results = await scanner.scan()
        let worktrees = results.items(in: .worktrees)

        XCTAssertEqual(worktrees.count, 3)

        // Primary repo itself must never be targeted
        XCTAssertFalse(worktrees.contains { $0.url.standardizedFileURL.path == primaryRepo.standardizedFileURL.path })

        let cleanItem = worktrees.first { $0.url.standardizedFileURL.path == cleanExternalWT.standardizedFileURL.path }
        XCTAssertNotNil(cleanItem)
        XCTAssertEqual(cleanItem?.worktree?.hasUncommittedChanges, false)
        XCTAssertEqual(cleanItem?.worktree?.branchLabel, "claude/feat-clean")
        XCTAssertEqual(cleanItem?.isDefaultSelected, false) // worktrees are always opt-in

        let dirtyItem = worktrees.first { $0.url.standardizedFileURL.path == dirtyCodexWT.standardizedFileURL.path }
        XCTAssertNotNil(dirtyItem)
        XCTAssertEqual(dirtyItem?.provider, .chatgptCodex)
        XCTAssertEqual(dirtyItem?.worktree?.hasUncommittedChanges, true)
        XCTAssertEqual(dirtyItem?.worktree?.branchLabel, "codex/wip-dirty")
        XCTAssertEqual(dirtyItem?.isDefaultSelected, false)

        let staleMetaItem = worktrees.first { $0.worktree?.isBrokenMetadataOnly == true }
        XCTAssertNotNil(staleMetaItem)
        XCTAssertEqual(staleMetaItem?.worktree?.branchLabel, "claude/vanished")
    }

    func testSkipsActiveGeminiAntigravitySessionAndFindsInactiveOnes() async throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let activeEvidence = home.appendingPathComponent(".gemini/antigravity/brain/11111111-active/browser_evidence/shot.png")
        let staleConvDir = home.appendingPathComponent(".gemini/antigravity/brain/22222222-stale", isDirectory: true)
        let staleEvidenceDir = staleConvDir.appendingPathComponent("browser_evidence", isDirectory: true)
        let staleShot = staleEvidenceDir.appendingPathComponent("old-shot.png")

        try writeBytes(700 * 1024, to: activeEvidence)
        try writeBytes(700 * 1024, to: staleShot)

        // Age the stale session to 6 hours ago (beyond the 2-hour grace window)
        let sixHoursAgo = Date().addingTimeInterval(-6 * 3600)
        let fm = FileManager.default
        try fm.setAttributes([.modificationDate: sixHoursAgo], ofItemAtPath: staleShot.path)
        try fm.setAttributes([.modificationDate: sixHoursAgo], ofItemAtPath: staleEvidenceDir.path)
        try fm.setAttributes([.modificationDate: sixHoursAgo], ofItemAtPath: staleConvDir.path)

        let scanner = AIToolsScanner(
            home: home,
            workspaceRoots: [],
            activeSessionGraceInterval: 2 * 3600,
            inspectGitStatus: false
        )
        let results = await scanner.scan()
        let geminiItems = results.items(for: .gemini)

        XCTAssertEqual(geminiItems.count, 1)
        XCTAssertTrue(geminiItems[0].title.contains("22222222"))
        XCTAssertFalse(geminiItems.contains { $0.url.path.contains("11111111-active") })
    }

    func testBulkDirectoryWalkerDeduplicatesHardLinksAndSkipsSymlinks() throws {
        let root = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: root) }

        let fileA = root.appendingPathComponent("sub/original.bin")
        try writeBytes(16_384, to: fileA)

        // Hard link to original.bin inside the same tree must only be counted once!
        let hardLinkB = root.appendingPathComponent("sub/hardlink.bin")
        try FileManager.default.linkItem(at: fileA, to: hardLinkB)

        // Symlink to outside directory must be ignored
        let outside = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: outside) }
        try writeBytes(65_536, to: outside.appendingPathComponent("external.bin"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("sub/escaped-link"),
            withDestinationURL: outside
        )

        let attrs = DirectoryWalker.attributes(of: root)
        XCTAssertNotNil(attrs)
        XCTAssertEqual(attrs?.size, 16_384)

        var walkedBytes: Int64 = 0
        var walkedCount = 0
        DirectoryWalker.walk(root) { item in
            walkedBytes += item.size
            walkedCount += 1
        }
        XCTAssertEqual(walkedCount, 2)
        XCTAssertEqual(walkedBytes, 16_384)
    }

    func testInstalledPluginsAndSavedChatsAreNotTreatedAsCaches() async throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try writeBytes(4_096, to: home.appendingPathComponent(".claude/plugins/cache/market/plugin/1.0.0/plugin.json"))
        try writeBytes(4_096, to: home.appendingPathComponent(".gemini/tmp/a1b2/chats/session-1.json"))

        let artifacts = await AIToolsScanner(home: home, workspaceRoots: [], inspectGitStatus: false).scan().artifacts
        XCTAssertFalse(artifacts.contains { $0.url.path.contains(".claude/plugins") })
        let chats = try XCTUnwrap(artifacts.first { $0.url.path.contains(".gemini/tmp") })
        XCTAssertEqual(chats.category, .memoriesAndHistory)
        XCTAssertFalse(chats.isDefaultSelected)
    }

    func testCodingAgentsSurfaceCachesByDefaultAndKeepHistoryOptIn() async throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let sites = home.appendingPathComponent("Sites", isDirectory: true)
        let repo = sites.appendingPathComponent("weather-app", isDirectory: true)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try writeBytes(8_192, to: repo.appendingPathComponent(".aider.tags.cache.v4/cache.db"))

        try writeBytes(2_048, to: home.appendingPathComponent(".aider/caches/model_prices_and_context_window.json"))
        try writeBytes(1_024, to: home.appendingPathComponent(".aider/oauth-keys.env"))
        try writeBytes(4_096, to: home.appendingPathComponent(".local/state/goose/logs/cli/2026-12-16/run.log"))
        try writeBytes(6_144, to: home.appendingPathComponent(".local/share/goose/sessions/sessions.db"))
        try writeBytes(3_072, to: home.appendingPathComponent(".local/share/opencode/log/opencode.log"))
        try writeBytes(9_216, to: home.appendingPathComponent(".local/share/opencode/snapshot/abc/objects.pack"))
        try writeBytes(512, to: home.appendingPathComponent(".local/share/opencode/auth.json"))
        try writeBytes(5_120, to: home.appendingPathComponent("Library/Caches/Zed/blob.bin"))
        try writeBytes(4_096, to: home.appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/rooveterinaryinc.roo-cline/tasks/42/api_conversation_history.json"))
        try writeBytes(2_048, to: home.appendingPathComponent("Library/Application Support/Code/User/globalStorage/saoudrizwan.claude-dev/checkpoints/9f/HEAD"))

        let scanner = AIToolsScanner(home: home, workspaceRoots: [sites], inspectGitStatus: false)
        let agents = await scanner.scan().items(for: .codingAgents)

        func item(_ prefix: String) -> AIToolArtifact? { agents.first { $0.title.hasPrefix(prefix) } }

        let repoCache = try XCTUnwrap(item("Aider Repo Map Cache"))
        XCTAssertEqual(repoCache.category, .cachesAndLogs)
        XCTAssertTrue(repoCache.isDefaultSelected)
        XCTAssertEqual(repoCache.url.lastPathComponent, ".aider.tags.cache.v4")

        XCTAssertEqual(item("Aider Model & Help Cache")?.category, .cachesAndLogs)
        XCTAssertEqual(item("goose CLI & Server Logs")?.category, .cachesAndLogs)
        XCTAssertEqual(item("OpenCode Logs")?.category, .cachesAndLogs)
        XCTAssertEqual(item("Zed Cache")?.category, .cachesAndLogs)

        for opt in ["goose Session History", "OpenCode Undo Snapshots", "Roo Code Task History (Cursor)", "Cline Workspace Checkpoints (Code)"] {
            let found = try XCTUnwrap(item(opt), "Missing \(opt)")
            XCTAssertEqual(found.category, .memoriesAndHistory)
            XCTAssertFalse(found.isDefaultSelected, "\(opt) must be opt-in")
        }

        XCTAssertFalse(agents.contains { $0.url.lastPathComponent == "oauth-keys.env" || $0.url.lastPathComponent == "auth.json" })
        XCTAssertTrue(AIToolsScanner.protectedFileNames.contains("oauth-keys.env"))
    }
}
