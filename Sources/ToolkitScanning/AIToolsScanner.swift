import Foundation
import ScanningCore

public enum AIProvider: String, CaseIterable, Sendable, Identifiable {
    case claude = "Claude & Claude Code"
    case chatgptCodex = "ChatGPT & Codex"
    case gemini = "Gemini & Antigravity"
    case grok = "xAI Grok"
    case editors = "Cursor, Windsurf & Copilot"
    case localModels = "Ollama, LM Studio & HF"
    case codingAgents = "Aider, Cline, Roo, Zed, Continue, goose & OpenCode"

    public var id: String { rawValue }

    public var shortName: String {
        switch self {
        case .claude: return "Claude"
        case .chatgptCodex: return "OpenAI"
        case .gemini: return "Gemini"
        case .grok: return "Grok"
        case .editors: return "AI Editors"
        case .localModels: return "Local LLMs"
        case .codingAgents: return "Coding Agents"
        }
    }

    public var symbol: String {
        switch self {
        case .claude: return "sparkles.rectangle.stack.fill"
        case .chatgptCodex: return "bubble.left.and.text.bubble.right.fill"
        case .gemini: return "wand.and.stars"
        case .grok: return "bolt.horizontal.circle.fill"
        case .editors: return "chevron.left.forwardslash.chevron.right"
        case .localModels: return "cpu.fill"
        case .codingAgents: return "terminal.fill"
        }
    }
}

public enum AICleanupCategory: String, CaseIterable, Sendable, Identifiable {
    case cachesAndLogs = "Caches, Logs & Sandboxes"
    case worktrees = "Agent Git Worktrees"
    case memoriesAndHistory = "Memories, Sessions & Media"
    case modelWeights = "Local Model Weights"

    public var id: String { rawValue }

    /// Only 100% reconstructible caches, logs, and VM sandboxes are selected by default.
    /// Worktrees, memories/chat history, and downloaded model weights require explicit opt-in.
    public var defaultSelected: Bool {
        switch self {
        case .cachesAndLogs: return true
        case .worktrees, .memoriesAndHistory, .modelWeights: return false
        }
    }

    public var symbol: String {
        switch self {
        case .cachesAndLogs: return "arrow.triangle.2.circlepath.circle.fill"
        case .worktrees: return "arrow.triangle.branch"
        case .memoriesAndHistory: return "brain.head.profile"
        case .modelWeights: return "internaldrive.fill"
        }
    }

    public var summaryBlurb: String {
        switch self {
        case .cachesAndLogs:
            return "Rebuilt automatically by apps & CLIs — never logs you out."
        case .worktrees:
            return "Parallel git checkouts from Claude Code, Codex & Cursor."
        case .memoriesAndHistory:
            return "Local prompt transcripts, auto-memories & generated media."
        case .modelWeights:
            return "Downloaded HuggingFace, Ollama & LM Studio model weights."
        }
    }
}

public struct WorktreeStatus: Sendable, Equatable {
    public let parentRepoName: String
    public let branchLabel: String
    public let hasUncommittedChanges: Bool
    public let isBrokenMetadataOnly: Bool

    public init(
        parentRepoName: String,
        branchLabel: String,
        hasUncommittedChanges: Bool,
        isBrokenMetadataOnly: Bool = false
    ) {
        self.parentRepoName = parentRepoName
        self.branchLabel = branchLabel
        self.hasUncommittedChanges = hasUncommittedChanges
        self.isBrokenMetadataOnly = isBrokenMetadataOnly
    }
}

public struct AIToolArtifact: Sendable, Identifiable, Equatable {
    public let id: String
    public let provider: AIProvider
    public let category: AICleanupCategory
    public let title: String
    public let subtitle: String
    public let url: URL
    public let bytes: Int64
    public let modified: Date?
    /// When true, cleaning removes the contents of `url` rather than the top folder itself,
    /// or removes `url` directly when false.
    public let cleanChildrenOnly: Bool
    /// Child directory/file names skipped when `cleanChildrenOnly` is true (e.g. preserving `memory` when clearing transcripts).
    public let excludedChildNames: Set<String>
    public let worktree: WorktreeStatus?

    public init(
        provider: AIProvider,
        category: AICleanupCategory,
        title: String,
        subtitle: String,
        url: URL,
        bytes: Int64,
        modified: Date? = nil,
        cleanChildrenOnly: Bool = false,
        excludedChildNames: Set<String> = [],
        worktree: WorktreeStatus? = nil
    ) {
        self.id = url.standardizedFileURL.path + (excludedChildNames.isEmpty ? "" : "#excluding:" + excludedChildNames.sorted().joined(separator: ","))
        self.provider = provider
        self.category = category
        self.title = title
        self.subtitle = subtitle
        self.url = url
        self.bytes = bytes
        self.modified = modified
        self.cleanChildrenOnly = cleanChildrenOnly
        self.excludedChildNames = excludedChildNames
        self.worktree = worktree
    }

    public var isDefaultSelected: Bool {
        guard category.defaultSelected else { return false }
        if worktree?.hasUncommittedChanges == true { return false }
        return true
    }
}

public struct AIToolsScanResults: Sendable {
    public let artifacts: [AIToolArtifact]

    public init(artifacts: [AIToolArtifact]) {
        self.artifacts = artifacts.sorted { $0.bytes > $1.bytes }
    }

    public var totalBytes: Int64 {
        artifacts.reduce(0) { $0 + $1.bytes }
    }

    public func items(in category: AICleanupCategory) -> [AIToolArtifact] {
        artifacts.filter { $0.category == category }
    }

    public func bytes(in category: AICleanupCategory) -> Int64 {
        items(in: category).reduce(0) { $0 + $1.bytes }
    }

    public func items(for provider: AIProvider) -> [AIToolArtifact] {
        artifacts.filter { $0.provider == provider }
    }
}

public struct AIToolsScanner: Sendable {
    public let home: URL
    public let workspaceRoots: [URL]
    /// Skip active scratch/browser-evidence folders modified more recently than this window.
    public let activeSessionGraceInterval: TimeInterval
    public let inspectGitStatus: Bool

    /// Filenames that hold credentials, API keys, MCP configs, or user instructions and MUST NEVER be targeted.
    public static let protectedFileNames: Set<String> = [
        "auth.json",
        "auth.json.lock",
        "auth.lock",
        ".credentials.json",
        "credentials.json",
        "credentials.toml",
        "oauth_creds.json",
        "settings.json",
        "config.toml",
        "config.json",
        ".claude.json",
        "mcp.json",
        "CLAUDE.md",
        "AGENTS.md",
        "GEMINI.md",
        "installed_plugins.json",
        "known_marketplaces.json",
        "Cookies",
        "Cookies-journal",
        // Coding-agent credentials & configs (Aider, Continue, goose, OpenCode)
        "oauth-keys.env",
        ".aider.conf.yml",
        "config.yaml",
        "config.yml",
        "service.json",
        ".env",
    ]

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        workspaceRoots: [URL]? = nil,
        activeSessionGraceInterval: TimeInterval = 2 * 3600,
        inspectGitStatus: Bool = true
    ) {
        self.home = home
        if let workspaceRoots {
            self.workspaceRoots = workspaceRoots
        } else {
            let candidates = ["Sites", "Developer", "Projects", "Code", "Workspace", "Repositories"]
            self.workspaceRoots = candidates.map { home.appendingPathComponent($0, isDirectory: true) }
        }
        self.activeSessionGraceInterval = activeSessionGraceInterval
        self.inspectGitStatus = inspectGitStatus
    }

    private struct Spec {
        let provider: AIProvider
        let category: AICleanupCategory
        let relativePath: String
        let title: String
        let subtitle: String
        let cleanChildrenOnly: Bool
    }

    private static let specs: [Spec] = [
        // MARK: 1. Claude Desktop & Claude Code CLI
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Application Support/Claude/vm_bundles",
             title: "Claude Desktop Linux VM Sandbox", subtitle: "Headless Cowork VM image; recreated on demand if Cowork runs", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Application Support/Claude/simulator-builds",
             title: "Claude Desktop Simulator Builds", subtitle: "Cached local preview & simulator bundles", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Application Support/Claude/claude-code-vm",
             title: "Claude Desktop Code VM Cache", subtitle: "Cached agent VM runtime binaries", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Caches/com.anthropic.claudefordesktop",
             title: "Claude Desktop App Cache", subtitle: "HTTP & asset cache rebuilt automatically", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Caches/com.anthropic.claudefordesktop.ShipIt",
             title: "Claude Desktop Updater Cache", subtitle: "Downloaded update packages after install", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Caches/claude-cli-nodejs",
             title: "Claude Code CLI Node Cache", subtitle: "Claude CLI package & runtime cache", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Logs/Claude",
             title: "Claude Diagnostic & MCP Logs", subtitle: "Desktop and MCP server log files", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Application Support/Claude/Cache.noindex",
             title: "Claude Chromium Cache", subtitle: "Renderer network cache (preserves login)", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Application Support/Claude/Cache",
             title: "Claude Web Cache", subtitle: "Renderer asset cache (preserves login)", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Application Support/Claude/Code Cache",
             title: "Claude V8 Code Cache", subtitle: "Compiled JS bytecode cache", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Application Support/Claude/GPUCache",
             title: "Claude GPU Shader Cache", subtitle: "Metal/Dawn shader cache", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: "Library/Application Support/Claude/GraphiteDawnCache",
             title: "Claude Graphite Dawn Cache", subtitle: "WebGPU graphics cache", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: ".claude/cache",
             title: "Claude Code Global Cache", subtitle: "~/.claude/cache temporary data", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: ".claude/plugins/cache",
             title: "Claude Code Plugin Download Cache", subtitle: "Cached marketplace archive downloads (keeps installed skills/plugins)", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: ".claude/shell-snapshots",
             title: "Claude Code Shell Snapshots", subtitle: "Captured shell environment scripts from past sessions", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: ".claude/debug",
             title: "Claude Code Debug Logs", subtitle: "Verbose CLI debug traces", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: ".claude/tmp",
             title: "Claude Code Temp Directory", subtitle: "Temporary CLI scratch files", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: ".claude/telemetry",
             title: "Claude Code Local Telemetry Queue", subtitle: "Queued diagnostic event files", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .cachesAndLogs, relativePath: ".claude/statsig",
             title: "Claude Code Feature Flag Cache", subtitle: "Cached Statsig evaluations rebuilt on launch", cleanChildrenOnly: true),

        // Claude Opt-in Memories & Transcripts
        Spec(provider: .claude, category: .memoriesAndHistory, relativePath: ".claude/file-history",
             title: "Claude Code File Edit Checkpoints", subtitle: "Historical undo snapshots of edited files", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .memoriesAndHistory, relativePath: ".claude/backups",
             title: "Claude Code State Backups", subtitle: "Automatic config & session backup snapshots", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .memoriesAndHistory, relativePath: ".claude/plans",
             title: "Claude Code Saved Plans", subtitle: "Markdown implementation plans from past sessions", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .memoriesAndHistory, relativePath: "Library/Application Support/Claude/claude-code-sessions",
             title: "Claude Desktop Code Session Logs", subtitle: "Desktop-hosted coding session transcripts", cleanChildrenOnly: true),
        Spec(provider: .claude, category: .memoriesAndHistory, relativePath: "Library/Application Support/Claude/local-agent-mode-sessions",
             title: "Claude Local Agent Mode Sessions", subtitle: "Archived local agent run transcripts", cleanChildrenOnly: true),

        // MARK: 2. OpenAI ChatGPT & Codex
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Caches/com.openai.chat",
             title: "ChatGPT Desktop Cache", subtitle: "macOS ChatGPT app network & media cache", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Caches/ChatGPTHelper",
             title: "ChatGPT Helper Cache", subtitle: "Background helper cache", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Logs/com.openai.chat",
             title: "ChatGPT Desktop Diagnostic Logs", subtitle: "macOS ChatGPT app log files", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Application Support/com.openai.chat/Crashpad",
             title: "ChatGPT Crash Reports", subtitle: "Crashpad minidumps (preserves login & chats)", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Caches/Codex",
             title: "OpenAI Codex App Cache", subtitle: "Desktop Codex app cache & update bundles", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Caches/com.openai.codex",
             title: "OpenAI Codex Bundle Cache", subtitle: "URL & Sparkle cache for Codex", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Caches/com.openai.sky.CUAService",
             title: "OpenAI Computer-Use Service Cache", subtitle: "Temporary computer-use helper cache", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Logs/com.openai.codex",
             title: "OpenAI Codex Diagnostic Logs", subtitle: "Application and worker log files", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Application Support/Codex/component_crx_cache",
             title: "Codex Chromium Component Cache", subtitle: "Reconstructible CRX component cache", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Application Support/Codex/GraphiteDawnCache",
             title: "Codex WebGPU Shader Cache", subtitle: "Graphite Dawn graphics cache", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Application Support/Codex/Cache",
             title: "Codex Renderer Cache", subtitle: "Chromium HTTP cache", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Application Support/Codex/Code Cache",
             title: "Codex V8 Code Cache", subtitle: "Compiled JS bytecode cache", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Application Support/Codex/GPUCache",
             title: "Codex GPU Cache", subtitle: "GPU shader cache", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: "Library/Application Support/Codex/Crashpad",
             title: "Codex Crash Reports", subtitle: "Crashpad minidumps", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: ".codex/cache",
             title: "Codex CLI Cache", subtitle: "~/.codex/cache operational data (keeps auth.json & skills)", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: ".codex/tmp",
             title: "Codex Temp Scratch", subtitle: "~/.codex/tmp scratch files", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: ".codex/shell_snapshots",
             title: "Codex Shell Snapshots", subtitle: "Captured shell environment snapshots", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .cachesAndLogs, relativePath: ".codex/logs_2.sqlite",
             title: "Codex Local Log Database", subtitle: "SQLite operational log store (~/.codex/logs_2.sqlite)", cleanChildrenOnly: false),

        // ChatGPT / Codex Opt-in Memories, History & Generated Media
        Spec(provider: .chatgptCodex, category: .memoriesAndHistory, relativePath: ".codex/generated_images",
             title: "Codex Generated Images", subtitle: "Local images generated during Codex sessions", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .memoriesAndHistory, relativePath: ".codex/thread_history_1.sqlite",
             title: "Codex Thread History Database", subtitle: "Full local conversation thread archive (opt-in)", cleanChildrenOnly: false),
        Spec(provider: .chatgptCodex, category: .memoriesAndHistory, relativePath: ".codex/sessions",
             title: "Codex CLI Session Logs", subtitle: "Recorded CLI session transcripts", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .memoriesAndHistory, relativePath: ".codex/archived_sessions",
             title: "Codex Archived Sessions", subtitle: "Older archived agent sessions", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .memoriesAndHistory, relativePath: ".codex/memories",
             title: "Codex Agent Memories", subtitle: "Saved Codex memory entries (opt-in)", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .memoriesAndHistory, relativePath: ".codex/memories_1.sqlite",
             title: "Codex Memories SQLite Store", subtitle: "Structured local memory database (opt-in)", cleanChildrenOnly: false),
        Spec(provider: .chatgptCodex, category: .memoriesAndHistory, relativePath: ".codex/computer-use",
             title: "Codex Computer-Use Captures", subtitle: "Screenshots & traces from computer-use runs", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .memoriesAndHistory, relativePath: ".codex/dictation-history",
             title: "Codex Voice Dictation History", subtitle: "Cached local voice dictation clips/transcripts", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .memoriesAndHistory, relativePath: ".codex/attachments",
             title: "Codex Prompt Attachments", subtitle: "Staged attachment copies in ~/.codex/attachments", cleanChildrenOnly: true),
        Spec(provider: .chatgptCodex, category: .memoriesAndHistory, relativePath: ".codex/design-previews",
             title: "Codex Design Previews", subtitle: "Rendered UI preview snapshots", cleanChildrenOnly: true),

        // MARK: 3. Google Gemini & Antigravity
        Spec(provider: .gemini, category: .cachesAndLogs, relativePath: "Library/Caches/com.google.GeminiMacOS",
             title: "Google Gemini macOS Cache", subtitle: "Official Gemini desktop app cache", cleanChildrenOnly: true),
        Spec(provider: .gemini, category: .cachesAndLogs, relativePath: "Library/Caches/com.google.GeminiMacOS.launcher",
             title: "Google Gemini Launcher Cache", subtitle: "Launcher helper cache", cleanChildrenOnly: true),
        Spec(provider: .gemini, category: .cachesAndLogs, relativePath: "Library/Caches/antigravity",
             title: "Antigravity Cache", subtitle: "Reconstructible IDE cache", cleanChildrenOnly: true),
        Spec(provider: .gemini, category: .cachesAndLogs, relativePath: "Library/Logs/Antigravity",
             title: "Antigravity Logs", subtitle: "Application diagnostic logs", cleanChildrenOnly: true),
        Spec(provider: .gemini, category: .cachesAndLogs, relativePath: ".gemini/tmp",
             title: "Gemini CLI Temp Files", subtitle: "~/.gemini/tmp temporary working files", cleanChildrenOnly: true),
        Spec(provider: .gemini, category: .cachesAndLogs, relativePath: ".gemini/sandbox",
             title: "Gemini Sandbox Scratch", subtitle: "~/.gemini/sandbox temporary data", cleanChildrenOnly: true),
        Spec(provider: .gemini, category: .cachesAndLogs, relativePath: ".gemini/logs",
             title: "Gemini CLI Logs", subtitle: "~/.gemini/logs diagnostic logs", cleanChildrenOnly: true),
        Spec(provider: .gemini, category: .memoriesAndHistory, relativePath: ".gemini/antigravity-backup",
             title: "Antigravity State Backup Archive", subtitle: "~/.gemini/antigravity-backup snapshot folder", cleanChildrenOnly: true),

        // MARK: 4. xAI Grok
        Spec(provider: .grok, category: .cachesAndLogs, relativePath: "Library/Caches/ai.x.grok",
             title: "xAI Grok Desktop Cache", subtitle: "Grok macOS app cache", cleanChildrenOnly: true),
        Spec(provider: .grok, category: .cachesAndLogs, relativePath: "Library/Caches/com.xai.grok",
             title: "xAI Grok Bundle Cache", subtitle: "Grok network & media cache", cleanChildrenOnly: true),
        Spec(provider: .grok, category: .cachesAndLogs, relativePath: "Library/Caches/com.grokapp.desktop",
             title: "Grok Desktop Wrapper Cache", subtitle: "Desktop shell cache", cleanChildrenOnly: true),
        Spec(provider: .grok, category: .cachesAndLogs, relativePath: "Library/Logs/Grok",
             title: "Grok Diagnostic Logs", subtitle: "Grok log files", cleanChildrenOnly: true),
        Spec(provider: .grok, category: .cachesAndLogs, relativePath: "Library/Application Support/Grok/Cache",
             title: "Grok Renderer Cache", subtitle: "Web cache (preserves auth)", cleanChildrenOnly: true),
        Spec(provider: .grok, category: .cachesAndLogs, relativePath: "Library/Application Support/Grok/Code Cache",
             title: "Grok V8 Code Cache", subtitle: "Compiled script cache", cleanChildrenOnly: true),
        Spec(provider: .grok, category: .cachesAndLogs, relativePath: "Library/Application Support/Grok/GPUCache",
             title: "Grok GPU Cache", subtitle: "Shader cache", cleanChildrenOnly: true),
        Spec(provider: .grok, category: .cachesAndLogs, relativePath: ".grok/cache",
             title: "Grok CLI Cache", subtitle: "~/.grok/cache (preserves auth.json & config.toml)", cleanChildrenOnly: true),
        Spec(provider: .grok, category: .cachesAndLogs, relativePath: ".grok/logs",
             title: "Grok CLI Logs", subtitle: "~/.grok/logs diagnostic logs", cleanChildrenOnly: true),
        Spec(provider: .grok, category: .memoriesAndHistory, relativePath: ".grok/sessions",
             title: "Grok CLI Session History", subtitle: "Saved terminal chat transcripts (opt-in)", cleanChildrenOnly: true),
        Spec(provider: .grok, category: .memoriesAndHistory, relativePath: ".grok/memories",
             title: "Grok Saved Memories", subtitle: "Local Grok context memories (opt-in)", cleanChildrenOnly: true),

        // MARK: 5. Cursor, Windsurf & GitHub Copilot
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Application Support/Cursor/Cache",
             title: "Cursor Renderer Cache", subtitle: "Chromium cache (preserves chats & settings)", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Application Support/Cursor/Code Cache",
             title: "Cursor V8 Code Cache", subtitle: "Compiled JS cache", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Application Support/Cursor/CachedData",
             title: "Cursor CachedData", subtitle: "Versioned Electron V8 snapshots", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Application Support/Cursor/GPUCache",
             title: "Cursor GPU Cache", subtitle: "Shader cache", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Application Support/Cursor/CachedExtensionVSIXs",
             title: "Cursor Downloaded Extension VSIXs", subtitle: "Installer archives for already-installed extensions", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Application Support/Cursor/logs",
             title: "Cursor Extension Host Logs", subtitle: "Session log directories", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Application Support/Cursor/Crashpad",
             title: "Cursor Crashpad Dumps", subtitle: "Crash minidump reports", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Logs/Cursor",
             title: "Cursor System Logs", subtitle: "~/Library/Logs/Cursor", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: ".cursor/browser-logs",
             title: "Cursor Agent Browser Logs", subtitle: "~/.cursor/browser-logs", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Application Support/Windsurf/Cache",
             title: "Windsurf Renderer Cache", subtitle: "Chromium HTTP cache", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Application Support/Windsurf/CachedData",
             title: "Windsurf CachedData", subtitle: "Electron V8 snapshots", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Application Support/Windsurf/Code Cache",
             title: "Windsurf Code Cache", subtitle: "Compiled script cache", cleanChildrenOnly: true),
        Spec(provider: .editors, category: .cachesAndLogs, relativePath: "Library/Caches/copilot",
             title: "GitHub Copilot Cache", subtitle: "~/Library/Caches/copilot", cleanChildrenOnly: true),

        // MARK: 6. Local LLM Runtimes (Ollama, LM Studio, HuggingFace)
        Spec(provider: .localModels, category: .cachesAndLogs, relativePath: "Library/Caches/com.electron.ollama",
             title: "Ollama Desktop App Cache", subtitle: "Desktop UI & updater cache (keeps models)", cleanChildrenOnly: true),
        Spec(provider: .localModels, category: .cachesAndLogs, relativePath: "Library/Caches/ollama",
             title: "Ollama CLI Cache", subtitle: "~/Library/Caches/ollama", cleanChildrenOnly: true),
        Spec(provider: .localModels, category: .cachesAndLogs, relativePath: ".ollama/logs",
             title: "Ollama Server Logs", subtitle: "Local inference server logs", cleanChildrenOnly: true),
        Spec(provider: .localModels, category: .cachesAndLogs, relativePath: ".cache/lm-studio",
             title: "LM Studio App Cache", subtitle: "~/.cache/lm-studio temporary cache", cleanChildrenOnly: true),
        Spec(provider: .localModels, category: .modelWeights, relativePath: ".cache/huggingface/hub",
             title: "HuggingFace Hub Downloaded Models", subtitle: "Cached weights & datasets in ~/.cache/huggingface/hub (opt-in)", cleanChildrenOnly: true),
        Spec(provider: .localModels, category: .modelWeights, relativePath: ".cache/huggingface/xet",
             title: "HuggingFace Xet Chunk Cache", subtitle: "Xet transfer chunk cache in ~/.cache/huggingface/xet (opt-in)", cleanChildrenOnly: true),
        Spec(provider: .localModels, category: .modelWeights, relativePath: ".ollama/models",
             title: "Ollama Local LLM Weights", subtitle: "Pulled Ollama models in ~/.ollama/models (opt-in)", cleanChildrenOnly: true),
        Spec(provider: .localModels, category: .modelWeights, relativePath: ".lmstudio/models",
             title: "LM Studio GGUF / MLX Models", subtitle: "Downloaded models in ~/.lmstudio/models (opt-in)", cleanChildrenOnly: true),

        // MARK: 7. CLI & IDE Coding Agents (Aider, Continue, goose, OpenCode, Zed)
        Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: ".aider/caches",
             title: "Aider Model & Help Cache", subtitle: "~/.aider/caches model lists & help index (keeps oauth-keys.env)", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .memoriesAndHistory, relativePath: ".aider.chat.history.md",
             title: "Aider Home Chat Transcript", subtitle: "~/.aider.chat.history.md Markdown chat log (opt-in)", cleanChildrenOnly: false),
        Spec(provider: .codingAgents, category: .memoriesAndHistory, relativePath: ".aider.input.history",
             title: "Aider Home Prompt History", subtitle: "~/.aider.input.history past prompts (opt-in)", cleanChildrenOnly: false),
        Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: ".continue/index",
             title: "Continue Codebase Index", subtitle: "Local embeddings rebuilt on next index (keeps config.yaml)", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: ".continue/logs",
             title: "Continue Logs", subtitle: "~/.continue/logs diagnostic logs", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: ".continue/dev_data",
             title: "Continue Development Data", subtitle: "Local JSONL usage events in ~/.continue/dev_data", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .memoriesAndHistory, relativePath: ".continue/sessions",
             title: "Continue Chat Sessions", subtitle: "Saved chat sessions in ~/.continue/sessions (opt-in)", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: ".local/state/goose/logs",
             title: "goose CLI & Server Logs", subtitle: "~/.local/state/goose/logs (keeps ~/.config/goose)", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: "Library/Application Support/Goose/logs",
             title: "goose Desktop Logs", subtitle: "goose desktop app log files", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .memoriesAndHistory, relativePath: ".local/share/goose/sessions",
             title: "goose Session History", subtitle: "Saved goose sessions database (opt-in; quit goose first)", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: ".local/share/opencode/log",
             title: "OpenCode Logs", subtitle: "~/.local/share/opencode/log server logs & profiles", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: ".cache/opencode",
             title: "OpenCode Package Cache", subtitle: "~/.cache/opencode provider & plugin packages", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .memoriesAndHistory, relativePath: ".local/share/opencode/snapshot",
             title: "OpenCode Undo Snapshots", subtitle: "Git snapshots used for /undo (opt-in; keeps opencode.db & auth.json)", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .memoriesAndHistory, relativePath: ".local/share/opencode/storage",
             title: "OpenCode Legacy Session Storage", subtitle: "Pre-database JSON sessions & diffs (opt-in)", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: "Library/Caches/Zed",
             title: "Zed Cache", subtitle: "~/Library/Caches/Zed rebuilt automatically", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: "Library/Caches/dev.zed.Zed",
             title: "Zed Bundle Cache", subtitle: "URL & updater cache for Zed", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: "Library/Logs/Zed",
             title: "Zed Logs", subtitle: "~/Library/Logs/Zed diagnostic logs", cleanChildrenOnly: true),
        Spec(provider: .codingAgents, category: .memoriesAndHistory, relativePath: ".config/zed/conversations",
             title: "Zed AI Saved Conversations", subtitle: "Text-thread conversations in ~/.config/zed/conversations (opt-in)", cleanChildrenOnly: true),
    ] + AIToolsScanner.vscodeAgentSpecs

    /// Cline and Roo Code store per-task transcripts and git checkpoints inside each VS Code-family host's globalStorage.
    private static let vscodeAgentSpecs: [Spec] = {
        let hosts = ["Code", "Code - Insiders", "VSCodium", "Cursor", "Windsurf"]
        let agents: [(id: String, name: String)] = [
            ("saoudrizwan.claude-dev", "Cline"),
            ("rooveterinaryinc.roo-cline", "Roo Code"),
        ]
        var out: [Spec] = []
        for host in hosts {
            for agent in agents {
                let base = "Library/Application Support/\(host)/User/globalStorage/\(agent.id)"
                out.append(Spec(provider: .codingAgents, category: .cachesAndLogs, relativePath: "\(base)/cache",
                                title: "\(agent.name) Model Cache (\(host))", subtitle: "Cached provider model lists, refreshed automatically", cleanChildrenOnly: true))
                out.append(Spec(provider: .codingAgents, category: .memoriesAndHistory, relativePath: "\(base)/tasks",
                                title: "\(agent.name) Task History (\(host))", subtitle: "Saved task transcripts & per-task checkpoints (opt-in)", cleanChildrenOnly: true))
                out.append(Spec(provider: .codingAgents, category: .memoriesAndHistory, relativePath: "\(base)/checkpoints",
                                title: "\(agent.name) Workspace Checkpoints (\(host))", subtitle: "Shadow git repos used to restore past edits (opt-in)", cleanChildrenOnly: true))
            }
        }
        out.append(Spec(provider: .codingAgents, category: .memoriesAndHistory, relativePath: ".cline/data/tasks",
                        title: "Cline CLI Task History", subtitle: "~/.cline/data/tasks transcripts (opt-in)", cleanChildrenOnly: true))
        return out
    }()

    public func scan(sink: ProgressSink? = nil) async -> AIToolsScanResults {
        let links = HardLinkRegistry()
        let concurrency = 10

        await sink?.report(0.05, "Scanning AI tool caches, worktrees & local models…")

        async let specArtifacts = scanFixedSpecs(links: links, concurrency: concurrency, sink: sink)
        async let claudeProjectArtifacts = scanClaudeProjects(links: links, concurrency: concurrency)
        async let geminiArtifacts = scanInactiveGeminiBrainArtifacts(links: links)
        async let worktreeArtifacts = scanWorktrees(links: links, concurrency: concurrency)
        async let aiderArtifacts = scanAiderRepoMapCaches(links: links)

        let (sItems, cItems, gItems, wItems, aItems) = await (specArtifacts, claudeProjectArtifacts, geminiArtifacts, worktreeArtifacts, aiderArtifacts)

        var found: [AIToolArtifact] = []
        var seenIDs = Set<String>()

        func record(_ artifact: AIToolArtifact) {
            guard artifact.bytes > 0 else { return }
            let fileName = artifact.url.lastPathComponent
            guard !Self.protectedFileNames.contains(fileName) else { return }
            guard seenIDs.insert(artifact.id).inserted else { return }
            found.append(artifact)
        }

        for item in sItems { record(item) }
        for item in cItems { record(item) }
        for item in gItems { record(item) }
        for item in wItems { record(item) }
        for item in aItems { record(item) }

        await sink?.report(1.0, "Done")
        return AIToolsScanResults(artifacts: found)
    }

    private func scanFixedSpecs(links: HardLinkRegistry, concurrency: Int, sink: ProgressSink?) async -> [AIToolArtifact] {
        let specs = Self.specs
        let total = specs.count
        guard total > 0 else { return [] }

        return await withTaskGroup(of: (String, AIToolArtifact?).self) { group in
            var cursor = 0
            func enqueueNext() {
                guard cursor < total else { return }
                let spec = specs[cursor]
                cursor += 1
                let targetURL = home.appendingPathComponent(spec.relativePath)
                group.addTask {
                    if Task.isCancelled { return (spec.provider.shortName, nil) }
                    guard let attrs = Self.safeAttributes(of: targetURL, links: links), attrs.size > 0 else {
                        return (spec.provider.shortName, nil)
                    }
                    return (spec.provider.shortName, AIToolArtifact(
                        provider: spec.provider,
                        category: spec.category,
                        title: spec.title,
                        subtitle: spec.subtitle,
                        url: targetURL,
                        bytes: attrs.size,
                        modified: attrs.modified,
                        cleanChildrenOnly: spec.cleanChildrenOnly
                    ))
                }
            }

            for _ in 0..<min(concurrency, total) { enqueueNext() }

            var results: [AIToolArtifact] = []
            var finished = 0
            for await (shortName, item) in group {
                finished += 1
                if let item { results.append(item) }
                await sink?.report(0.05 + Double(finished) / Double(total) * 0.75, "Scanning \(shortName)…")
                if !Task.isCancelled { enqueueNext() }
            }
            return results
        }
    }

    // MARK: - Claude Project Memories & Transcripts

    private func scanClaudeProjects(links: HardLinkRegistry, concurrency: Int) async -> [AIToolArtifact] {
        let projectsRoot = home.appendingPathComponent(".claude/projects", isDirectory: true)
        let fm = FileManager.default
        guard let projectDirs = (try? fm.contentsOfDirectory(
            at: projectsRoot,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ))?.filter({ Self.isRealDirectory($0) }), !projectDirs.isEmpty else { return [] }

        return await withTaskGroup(of: [AIToolArtifact].self) { group in
            var cursor = 0
            func enqueueNext() {
                guard cursor < projectDirs.count else { return }
                let dir = projectDirs[cursor]
                cursor += 1
                group.addTask {
                    if Task.isCancelled { return [] }
                    var local: [AIToolArtifact] = []
                    let prettyName = Self.prettyClaudeProjectSlug(dir.lastPathComponent)
                    let memoryDir = dir.appendingPathComponent("memory", isDirectory: true)
                    var memBytes: Int64 = 0
                    if Self.isRealDirectory(memoryDir),
                       let mAttrs = DirectoryWalker.attributes(of: memoryDir, links: links),
                       mAttrs.size > 0 {
                        memBytes = mAttrs.size
                        local.append(AIToolArtifact(
                            provider: .claude,
                            category: .memoriesAndHistory,
                            title: "Claude Auto-Memory · \(prettyName)",
                            subtitle: "Project MEMORY.md notes in ~/.claude/projects/\(dir.lastPathComponent)/memory",
                            url: memoryDir,
                            bytes: mAttrs.size,
                            modified: mAttrs.modified,
                            cleanChildrenOnly: true
                        ))
                    }

                    if let dAttrs = DirectoryWalker.attributes(of: dir) {
                        let transcriptBytes = max(0, dAttrs.size - memBytes)
                        if transcriptBytes > 0 {
                            local.append(AIToolArtifact(
                                provider: .claude,
                                category: .memoriesAndHistory,
                                title: "Claude Code Transcripts · \(prettyName)",
                                subtitle: "JSONL conversation & subagent logs in ~/.claude/projects/\(dir.lastPathComponent)",
                                url: dir,
                                bytes: transcriptBytes,
                                modified: dAttrs.modified,
                                cleanChildrenOnly: true,
                                excludedChildNames: ["memory"]
                            ))
                        }
                    }
                    return local
                }
            }

            for _ in 0..<min(concurrency, projectDirs.count) { enqueueNext() }
            var results: [AIToolArtifact] = []
            for await batch in group {
                results.append(contentsOf: batch)
                if !Task.isCancelled { enqueueNext() }
            }
            return results
        }
    }

    private static func prettyClaudeProjectSlug(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let parts = trimmed.split(separator: "-")
        if parts.count >= 3 {
            return parts.suffix(2).joined(separator: "/")
        }
        return trimmed.isEmpty ? raw : trimmed
    }

    // MARK: - Inactive Gemini / Antigravity Scratch & Browser Evidence

    private func scanInactiveGeminiBrainArtifacts(links: HardLinkRegistry) -> [AIToolArtifact] {
        let brainRoot = home.appendingPathComponent(".gemini/antigravity/brain", isDirectory: true)
        let fm = FileManager.default
        guard let convDirs = try? fm.contentsOfDirectory(
            at: brainRoot,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let cutoff = Date().addingTimeInterval(-activeSessionGraceInterval)
        var results: [AIToolArtifact] = []

        for conv in convDirs {
            guard Self.isRealDirectory(conv) else { continue }
            // Skip any conversation touched within the grace window so active sessions stay untouched!
            if let mod = (try? conv.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               mod > cutoff {
                continue
            }
            for subName in ["browser_evidence", "scratch"] {
                let sub = conv.appendingPathComponent(subName, isDirectory: true)
                guard Self.isRealDirectory(sub),
                      let attrs = DirectoryWalker.attributes(of: sub, links: links),
                      attrs.size >= 512 * 1024 else { continue }
                if let mod = attrs.modified, mod > cutoff { continue }
                let shortID = String(conv.lastPathComponent.prefix(8))
                let label = subName == "browser_evidence" ? "Browser Screenshot Evidence" : "Scratch Workspace"
                results.append(AIToolArtifact(
                    provider: .gemini,
                    category: .memoriesAndHistory,
                    title: "Antigravity \(label) (\(shortID))",
                    subtitle: "Past session \(subName) in ~/.gemini/antigravity/brain/\(shortID)…",
                    url: sub,
                    bytes: attrs.size,
                    modified: attrs.modified,
                    cleanChildrenOnly: true
                ))
            }
        }
        return results
    }

    // MARK: - AI Agent & Linked Git Worktree Discovery

    private enum WorktreeJob: Sendable {
        case central(provider: AIProvider, wtURL: URL, fallbackParent: String, label: String)
        case inRepoClaude(wtURL: URL, repoName: String)
        case linkedLive(provider: AIProvider, wtDir: URL, repoName: String, branch: String)
        case staleMeta(provider: AIProvider, entryDir: URL, missingPath: String, repoName: String, branch: String)
    }

    private func scanWorktrees(links: HardLinkRegistry, concurrency: Int) async -> [AIToolArtifact] {
        let fm = FileManager.default
        var jobs: [WorktreeJob] = []
        var visitedWorktreeDirs = Set<String>()

        // A. Direct central agent worktree pools (~/.codex/worktrees/*, ~/.cursor/worktrees/*, ~/.claude/worktrees/*)
        let centralPools: [(AIProvider, String)] = [
            (.chatgptCodex, ".codex/worktrees"),
            (.editors, ".cursor/worktrees"),
            (.claude, ".claude/worktrees"),
        ]
        for (provider, rel) in centralPools {
            let poolURL = home.appendingPathComponent(rel, isDirectory: true)
            guard let children = try? fm.contentsOfDirectory(at: poolURL, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) else { continue }
            for child in children where Self.isRealDirectory(child) {
                var candidates: [URL] = []
                if fm.fileExists(atPath: child.appendingPathComponent(".git").path) {
                    candidates = [child]
                } else if let grandChildren = try? fm.contentsOfDirectory(at: child, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) {
                    let nestedWorktrees = grandChildren.filter { Self.isRealDirectory($0) && fm.fileExists(atPath: $0.appendingPathComponent(".git").path) }
                    candidates = nestedWorktrees.isEmpty ? [child] : nestedWorktrees
                } else {
                    candidates = [child]
                }

                for wtURL in candidates {
                    let canonical = wtURL.standardizedFileURL.path
                    guard visitedWorktreeDirs.insert(canonical).inserted else { continue }
                    let label = wtURL == child ? child.lastPathComponent : "\(child.lastPathComponent)/\(wtURL.lastPathComponent)"
                    jobs.append(.central(provider: provider, wtURL: wtURL, fallbackParent: child.lastPathComponent, label: label))
                }
            }
        }

        // B. Discover repositories inside workspaceRoots
        let repos = discoverGitRepositories(in: workspaceRoots)
        for repo in repos {
            let repoName = repo.lastPathComponent

            // B1. <repo>/.claude/worktrees/*
            let inRepoClaudeWT = repo.appendingPathComponent(".claude/worktrees", isDirectory: true)
            if let children = try? fm.contentsOfDirectory(at: inRepoClaudeWT, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) {
                for child in children where Self.isRealDirectory(child) {
                    let canonical = child.standardizedFileURL.path
                    guard visitedWorktreeDirs.insert(canonical).inserted else { continue }
                    jobs.append(.inRepoClaude(wtURL: child, repoName: repoName))
                }
            }

            // B2. Linked <repo>/.git/worktrees/<entry>/gitdir
            let gitWorktreesRoot = repo.appendingPathComponent(".git/worktrees", isDirectory: true)
            guard let entries = try? fm.contentsOfDirectory(at: gitWorktreesRoot, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) else { continue }

            for entry in entries where Self.isRealDirectory(entry) {
                let gitdirFile = entry.appendingPathComponent("gitdir")
                guard let rawTarget = try? String(contentsOf: gitdirFile, encoding: .utf8)
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawTarget.isEmpty else { continue }

                let targetGitFile = URL(fileURLWithPath: rawTarget, relativeTo: entry).standardizedFileURL
                let wtDir = targetGitFile.deletingLastPathComponent()
                let canonical = wtDir.path

                guard canonical != repo.standardizedFileURL.path,
                      canonical != home.standardizedFileURL.path else { continue }

                let inferredProvider = Self.inferWorktreeProvider(path: canonical)
                let branch = Self.readBranchLabel(fromAdminDir: entry)

                if Self.isRealDirectory(wtDir) {
                    guard visitedWorktreeDirs.insert(canonical).inserted else { continue }
                    jobs.append(.linkedLive(provider: inferredProvider, wtDir: wtDir, repoName: repoName, branch: branch))
                } else {
                    let metaCanonical = entry.standardizedFileURL.path
                    guard visitedWorktreeDirs.insert(metaCanonical).inserted else { continue }
                    jobs.append(.staleMeta(provider: inferredProvider, entryDir: entry, missingPath: canonical, repoName: repoName, branch: branch))
                }
            }
        }

        guard !jobs.isEmpty else { return [] }

        return await withTaskGroup(of: AIToolArtifact?.self) { group in
            var cursor = 0
            func enqueueNext() {
                guard cursor < jobs.count else { return }
                let job = jobs[cursor]
                cursor += 1
                group.addTask {
                    if Task.isCancelled { return nil }
                    switch job {
                    case let .central(provider, wtURL, fallbackParent, label):
                        guard let attrs = DirectoryWalker.attributes(of: wtURL, links: links), attrs.size > 0 else { return nil }
                        let status = self.inspectWorktreeDirectory(wtURL, fallbackParentName: fallbackParent)
                        return AIToolArtifact(
                            provider: provider,
                            category: .worktrees,
                            title: "\(provider.shortName) Worktree · \(label)",
                            subtitle: Self.worktreeSubtitle(status: status, path: wtURL.standardizedFileURL.path),
                            url: wtURL,
                            bytes: attrs.size,
                            modified: attrs.modified,
                            cleanChildrenOnly: false,
                            worktree: status
                        )
                    case let .inRepoClaude(wtURL, repoName):
                        guard let attrs = DirectoryWalker.attributes(of: wtURL, links: links), attrs.size > 0 else { return nil }
                        let status = self.inspectWorktreeDirectory(wtURL, fallbackParentName: repoName)
                        return AIToolArtifact(
                            provider: .claude,
                            category: .worktrees,
                            title: "Claude Worktree · \(repoName)/\(wtURL.lastPathComponent)",
                            subtitle: Self.worktreeSubtitle(status: status, path: wtURL.standardizedFileURL.path),
                            url: wtURL,
                            bytes: attrs.size,
                            modified: attrs.modified,
                            cleanChildrenOnly: false,
                            worktree: status
                        )
                    case let .linkedLive(provider, wtDir, repoName, branch):
                        guard let attrs = DirectoryWalker.attributes(of: wtDir, links: links), attrs.size > 0 else { return nil }
                        let dirty = self.inspectGitStatus ? Self.hasUncommittedGitChanges(at: wtDir) : false
                        let status = WorktreeStatus(
                            parentRepoName: repoName,
                            branchLabel: branch,
                            hasUncommittedChanges: dirty,
                            isBrokenMetadataOnly: false
                        )
                        return AIToolArtifact(
                            provider: provider,
                            category: .worktrees,
                            title: "Worktree · \(repoName) (\(wtDir.lastPathComponent))",
                            subtitle: Self.worktreeSubtitle(status: status, path: wtDir.standardizedFileURL.path),
                            url: wtDir,
                            bytes: attrs.size,
                            modified: attrs.modified,
                            cleanChildrenOnly: false,
                            worktree: status
                        )
                    case let .staleMeta(provider, entryDir, missingPath, repoName, branch):
                        guard let metaAttrs = DirectoryWalker.attributes(of: entryDir, links: links), metaAttrs.size > 0 else { return nil }
                        let status = WorktreeStatus(
                            parentRepoName: repoName,
                            branchLabel: branch,
                            hasUncommittedChanges: false,
                            isBrokenMetadataOnly: true
                        )
                        return AIToolArtifact(
                            provider: provider,
                            category: .worktrees,
                            title: "Stale Worktree Metadata · \(repoName)/\(entryDir.lastPathComponent)",
                            subtitle: "Missing checkout (\(missingPath)) · safe to prune .git/worktrees/\(entryDir.lastPathComponent)",
                            url: entryDir,
                            bytes: metaAttrs.size,
                            modified: metaAttrs.modified,
                            cleanChildrenOnly: false,
                            worktree: status
                        )
                    }
                }
            }

            for _ in 0..<min(concurrency, jobs.count) { enqueueNext() }
            var results: [AIToolArtifact] = []
            for await item in group {
                if let item { results.append(item) }
                if !Task.isCancelled { enqueueNext() }
            }
            return results
        }
    }

    // MARK: - Aider Per-Repository Repo-Map Caches

    /// Aider writes a SQLite repo-map cache (`.aider.tags.cache.v4`) into every git root it runs in.
    /// It is rebuilt on the next aider run, so it is a safe default-selected cache.
    private func scanAiderRepoMapCaches(links: HardLinkRegistry) async -> [AIToolArtifact] {
        var found: [AIToolArtifact] = []
        for repo in discoverGitRepositories(in: workspaceRoots) {
            if Task.isCancelled { break }
            let cache = repo.appendingPathComponent(".aider.tags.cache.v4", isDirectory: true)
            guard Self.isRealDirectory(cache),
                  let attrs = Self.safeAttributes(of: cache, links: links),
                  attrs.size > 0 else { continue }
            found.append(AIToolArtifact(
                provider: .codingAgents,
                category: .cachesAndLogs,
                title: "Aider Repo Map Cache · \(repo.lastPathComponent)",
                subtitle: "Rebuilt on next aider run · \(cache.path)",
                url: cache,
                bytes: attrs.size,
                modified: attrs.modified,
                cleanChildrenOnly: false
            ))
        }
        return found
    }

    private func discoverGitRepositories(in roots: [URL]) -> [URL] {
        let fm = FileManager.default
        var repos: [URL] = []
        var seen = Set<String>()

        for root in roots where Self.isRealDirectory(root) {
            // Check depth 1 and depth 2 inside each workspace root
            guard let level1 = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for dir1 in level1 where Self.isRealDirectory(dir1) {
                let git1 = dir1.appendingPathComponent(".git", isDirectory: true)
                if Self.isRealDirectory(git1) {
                    let key = dir1.standardizedFileURL.path
                    if seen.insert(key).inserted { repos.append(dir1) }
                    continue
                }
                guard let level2 = try? fm.contentsOfDirectory(
                    at: dir1,
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }
                for dir2 in level2 where Self.isRealDirectory(dir2) {
                    let git2 = dir2.appendingPathComponent(".git", isDirectory: true)
                    if Self.isRealDirectory(git2) {
                        let key = dir2.standardizedFileURL.path
                        if seen.insert(key).inserted { repos.append(dir2) }
                    }
                }
            }
        }
        return repos
    }

    private func inspectWorktreeDirectory(_ wtDir: URL, fallbackParentName: String) -> WorktreeStatus {
        var branch = "detached"
        var parentName = fallbackParentName
        let dotGit = wtDir.appendingPathComponent(".git")
        if let content = try? String(contentsOf: dotGit, encoding: .utf8),
           let range = content.range(of: "gitdir:") {
            let raw = content[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            let adminDir = URL(fileURLWithPath: raw, relativeTo: wtDir).standardizedFileURL
            branch = Self.readBranchLabel(fromAdminDir: adminDir)
            // adminDir is typically <parentRepo>/.git/worktrees/<name>
            let maybeRepo = adminDir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            if !maybeRepo.lastPathComponent.isEmpty && maybeRepo.lastPathComponent != "/" {
                parentName = maybeRepo.lastPathComponent
            }
        }
        let dirty = inspectGitStatus ? Self.hasUncommittedGitChanges(at: wtDir) : false
        return WorktreeStatus(parentRepoName: parentName, branchLabel: branch, hasUncommittedChanges: dirty)
    }

    private static func readBranchLabel(fromAdminDir adminDir: URL) -> String {
        let headFile = adminDir.appendingPathComponent("HEAD")
        guard let head = try? String(contentsOf: headFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) else {
            return "worktree"
        }
        if head.hasPrefix("ref: refs/heads/") {
            return String(head.dropFirst("ref: refs/heads/".count))
        }
        return String(head.prefix(8))
    }

    private static func inferWorktreeProvider(path: String) -> AIProvider {
        let lower = path.lowercased()
        if lower.contains("claude") { return .claude }
        if lower.contains("codex") || lower.contains("openai") { return .chatgptCodex }
        if lower.contains("gemini") || lower.contains("antigravity") { return .gemini }
        if lower.contains("grok") { return .grok }
        if lower.contains("cursor") || lower.contains("windsurf") { return .editors }
        if lower.contains("cline") || lower.contains("roo") || lower.contains("opencode") || lower.contains("goose") { return .codingAgents }
        return .claude
    }

    private static func worktreeSubtitle(status: WorktreeStatus, path: String) -> String {
        let state = status.hasUncommittedChanges ? "⚠️ Has uncommitted edits" : "Clean checkout"
        return "\(state) · branch \(status.branchLabel) · \(path)"
    }

    private static func hasUncommittedGitChanges(at directory: URL) -> Bool {
        let gitPath = "/usr/bin/git"
        guard FileManager.default.isExecutableFile(atPath: gitPath) else { return false }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: gitPath)
        proc.arguments = ["-C", directory.path, "status", "--porcelain", "--untracked-files=normal"]
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
        } catch {
            return false
        }
        let sample = out.fileHandleForReading.readData(ofLength: 64)
        if proc.isRunning {
            proc.terminate()
        }
        proc.waitUntilExit()
        let text = String(decoding: sample, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty
    }

    // MARK: - Filesystem Helpers

    private static func isRealDirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else {
            return false
        }
        return values.isDirectory == true && values.isSymbolicLink != true
    }

    private static func safeAttributes(of url: URL, links: HardLinkRegistry? = nil) -> FileAttributes? {
        DirectoryWalker.attributes(of: url, links: links)
    }
}
