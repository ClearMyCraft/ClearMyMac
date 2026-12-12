import Foundation
import ScanningCore

public enum ProjectArtifactKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case nodeModules = "node_modules"
    case frontendBuild = "Frontend Build (.next / dist / build)"
    case rustOrJavaTarget = "Rust / Maven target"
    case pythonVenv = "Python Virtualenv (.venv)"
    case cocoaPods = "CocoaPods (Pods)"
    case gradleBuild = "Gradle Project Cache (.gradle)"
    case swiftBuild = "SwiftPM Build (.build)"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .nodeModules: return "shippingbox.fill"
        case .frontendBuild: return "globe"
        case .rustOrJavaTarget: return "gearshape.2.fill"
        case .pythonVenv: return "terminal.fill"
        case .cocoaPods: return "cube.box.fill"
        case .gradleBuild: return "hammer.fill"
        case .swiftBuild: return "swift"
        }
    }

    public var safetyReason: String {
        switch self {
        case .nodeModules:
            return "Dependency tree recreated anytime via npm, pnpm, yarn, or bun install; package.json & lockfiles stay untouched."
        case .frontendBuild:
            return "Compiled bundler output recreated on next build; source components and configs stay untouched."
        case .rustOrJavaTarget:
            return "Compiled target artifacts recreated by cargo build or mvn package; source code is untouched."
        case .pythonVenv:
            return "Isolated Python virtual environment recreated from pyproject.toml or requirements.txt."
        case .cocoaPods:
            return "Downloaded CocoaPods frameworks recreated via pod install; Podfile & Podfile.lock stay untouched."
        case .gradleBuild:
            return "Local project Gradle cache recreated automatically by ./gradlew."
        case .swiftBuild:
            return "Local Swift Package Manager build artifacts recreated by swift build."
        }
    }
}

public struct PurgableProjectArtifact: Identifiable, Hashable, Sendable {
    public let projectName: String
    public let projectDirectory: URL
    public let artifactDirectory: URL
    public let kind: ProjectArtifactKind
    public let bytes: Int64
    public let lastModified: Date
    public let ageDays: Int
    public let hasUncommittedGitChanges: Bool

    public init(
        projectName: String,
        projectDirectory: URL,
        artifactDirectory: URL,
        kind: ProjectArtifactKind,
        bytes: Int64,
        lastModified: Date,
        ageDays: Int,
        hasUncommittedGitChanges: Bool
    ) {
        self.projectName = projectName
        self.projectDirectory = projectDirectory
        self.artifactDirectory = artifactDirectory
        self.kind = kind
        self.bytes = bytes
        self.lastModified = lastModified
        self.ageDays = ageDays
        self.hasUncommittedGitChanges = hasUncommittedGitChanges
    }

    public var id: String { artifactDirectory.path }

    /// Default-selected ONLY when untouched for 30+ days AND free of uncommitted git changes.
    public var isDefaultSelected: Bool {
        ageDays >= 30 && !hasUncommittedGitChanges
    }

    public var safetyReason: String { kind.safetyReason }
}

/// Discovers heavy rebuildable developer project folders (`node_modules`, `target`, `.venv`, `.next`, `dist`,
/// `Pods`, `.gradle`, `.build`), verifies sibling project manifests so non-project folders are never matched,
/// computes project inactivity age, and flags repositories with uncommitted git changes.
public struct ProjectPurgeScanner: Sendable {
    public static let staleThresholdDays = 30
    public let maxDepth: Int

    public init(maxDepth: Int = 5) {
        self.maxDepth = maxDepth
    }

    public static func defaultSearchRoots(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        let candidates = [
            "Developer", "Projects", "Sites", "Code", "Workspace", "Work", "Repos", "src", "dev"
        ].map { home.appendingPathComponent($0, isDirectory: true) }

        let fm = FileManager.default
        let existing = candidates.filter { url in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        }
        return existing
    }

    public func scan(
        roots: [URL]? = nil,
        sink: ProgressSink,
        now: Date = Date()
    ) async -> [PurgableProjectArtifact] {
        let searchRoots = roots ?? Self.defaultSearchRoots()
        guard !searchRoots.isEmpty else {
            await sink.report(1.0, "No developer folders found")
            return []
        }

        var matches: [(projectDir: URL, artifactDir: URL, kind: ProjectArtifactKind)] = []
        let fm = FileManager.default

        for (rIndex, root) in searchRoots.enumerated() {
            if Task.isCancelled { break }
            await sink.report(Double(rIndex) / Double(max(searchRoots.count, 1)) * 0.4, "Searching \(root.lastPathComponent)…")
            Self.collectArtifacts(in: root, depth: 0, maxDepth: maxDepth, fm: fm, into: &matches)
        }

        guard !matches.isEmpty else {
            await sink.report(1.0, "No build folders found")
            return []
        }

        // Deduplicate by artifact path
        var seen = Set<String>()
        let uniqueMatches = matches.filter { seen.insert($0.artifactDir.standardizedFileURL.path).inserted }
        let total = uniqueMatches.count
        let links = HardLinkRegistry()

        // Cache git dirty status per project directory so multiple artifacts in one project only run git once
        var gitCache: [String: Bool] = [:]
        var ageCache: [String: Date] = [:]
        var results: [PurgableProjectArtifact] = []

        for (index, match) in uniqueMatches.enumerated() {
            if Task.isCancelled { break }
            await sink.report(
                0.4 + (Double(index) / Double(max(total, 1))) * 0.6,
                "Sizing \(match.projectDir.lastPathComponent)/\(match.artifactDir.lastPathComponent)…"
            )
            guard let attrs = DirectoryWalker.attributes(of: match.artifactDir, links: links),
                  attrs.size > 0 else { continue }

            let projKey = match.projectDir.path
            let dirty: Bool
            if let cached = gitCache[projKey] {
                dirty = cached
            } else {
                let computed = Self.hasUncommittedGitChanges(in: match.projectDir)
                gitCache[projKey] = computed
                dirty = computed
            }

            let modified: Date
            if let cachedDate = ageCache[projKey] {
                modified = cachedDate
            } else {
                let computedDate = Self.estimateProjectLastModified(in: match.projectDir, fm: fm)
                ageCache[projKey] = computedDate
                modified = computedDate
            }

            let ageDays = max(0, Int(now.timeIntervalSince(modified) / 86_400))
            results.append(PurgableProjectArtifact(
                projectName: match.projectDir.lastPathComponent,
                projectDirectory: match.projectDir,
                artifactDirectory: match.artifactDir,
                kind: match.kind,
                bytes: attrs.size,
                lastModified: modified,
                ageDays: ageDays,
                hasUncommittedGitChanges: dirty
            ))
        }

        await sink.report(1.0, "Developer project scan complete")
        return results.sorted { $0.bytes > $1.bytes }
    }

    private static let skippedTraversalFolders: Set<String> = [
        ".git", ".hg", ".svn", "Library", "Applications", "Pictures", "Movies", "Music", ".Trash"
    ]

    private static func collectArtifacts(
        in directory: URL,
        depth: Int,
        maxDepth: Int,
        fm: FileManager,
        into out: inout [(projectDir: URL, artifactDir: URL, kind: ProjectArtifactKind)]
    ) {
        guard depth <= maxDepth else { return }
        guard let entries = DirectoryWalker.readDirectory(atPath: directory.path) else { return }

        let entryNames = Set(entries.map(\.name))

        for entry in entries where entry.kind == .directory {
            let name = entry.name
            if skippedTraversalFolders.contains(name) { continue }

            let childURL = directory.appendingPathComponent(name, isDirectory: true)
            if let matchedKind = classifyArtifactFolder(name: name, dirURL: childURL, siblingNames: entryNames, fm: fm) {
                out.append((directory, childURL, matchedKind))
                // Do NOT recurse inside a matched build/dependency folder (avoids nested node_modules)
                continue
            }

            if name.hasPrefix(".") { continue }
            collectArtifacts(in: childURL, depth: depth + 1, maxDepth: maxDepth, fm: fm, into: &out)
        }
    }

    public static func classifyArtifactFolder(
        name: String,
        dirURL: URL,
        siblingNames: Set<String>,
        fm: FileManager = .default
    ) -> ProjectArtifactKind? {
        switch name {
        case "node_modules":
            return siblingNames.contains("package.json") ? .nodeModules : nil
        case ".next", ".nuxt", ".turbo", ".svelte-kit":
            return siblingNames.contains("package.json") ? .frontendBuild : nil
        case "dist", "build":
            let jsMarkers = ["package.json", "tsconfig.json", "vite.config.ts", "vite.config.js", "webpack.config.js"]
            return jsMarkers.contains(where: { siblingNames.contains($0) }) ? .frontendBuild : nil
        case "target":
            return (siblingNames.contains("Cargo.toml") || siblingNames.contains("pom.xml")) ? .rustOrJavaTarget : nil
        case ".venv", "venv":
            return fm.fileExists(atPath: dirURL.appendingPathComponent("pyvenv.cfg").path) ? .pythonVenv : nil
        case "Pods":
            return siblingNames.contains("Podfile") ? .cocoaPods : nil
        case ".gradle":
            let gradleMarkers = ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"]
            return gradleMarkers.contains(where: { siblingNames.contains($0) }) ? .gradleBuild : nil
        case ".build":
            return siblingNames.contains("Package.swift") ? .swiftBuild : nil
        default:
            return nil
        }
    }

    private static let artifactNamesToIgnoreForAge: Set<String> = [
        "node_modules", ".next", ".nuxt", ".turbo", "dist", "build", "target", ".venv", "venv", "Pods", ".gradle", ".build", ".git"
    ]

    public static func estimateProjectLastModified(in projectDir: URL, fm: FileManager = .default) -> Date {
        var latest = (try? projectDir.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        guard let children = try? fm.contentsOfDirectory(
            at: projectDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: []
        ) else {
            return latest == .distantPast ? Date() : latest
        }

        for child in children {
            let name = child.lastPathComponent
            if artifactNamesToIgnoreForAge.contains(name) { continue }
            if let mtime = (try? child.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               mtime > latest {
                latest = mtime
            }
            // Check 1 level inside common source folders (src, Sources, app, lib) for accurate recent edit age
            if ["src", "Sources", "app", "App", "lib", "packages"].contains(name),
               let subChildren = try? fm.contentsOfDirectory(at: child, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
                for sub in subChildren.prefix(40) {
                    if let subTime = (try? sub.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                       subTime > latest {
                        latest = subTime
                    }
                }
            }
        }
        return latest == .distantPast ? Date() : latest
    }

    public static func hasUncommittedGitChanges(in projectDir: URL) -> Bool {
        // Walk up at most 3 levels to check if projectDir lives inside a git repository
        var candidate = projectDir
        var foundGit = false
        for _ in 0..<3 {
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent(".git").path) {
                foundGit = true
                break
            }
            let parent = candidate.deletingLastPathComponent()
            if parent.path == candidate.path { break }
            candidate = parent
        }
        guard foundGit else { return false }

        let gitExec = URL(fileURLWithPath: "/usr/bin/git")
        guard FileManager.default.isExecutableFile(atPath: gitExec.path) else { return false }
        let proc = Process()
        proc.executableURL = gitExec
        proc.arguments = ["-C", projectDir.path, "status", "--porcelain", "--untracked-files=normal", "--", "."]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return false }
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            return !out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } catch {
            return false
        }
    }
}
