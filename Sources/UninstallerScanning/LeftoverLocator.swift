import CoreServices
import Foundation
import ScanningCore

public struct LeftoverLocator: Sendable {
    private let maxConcurrency: Int

    public init(maxConcurrency: Int = 10) {
        self.maxConcurrency = max(1, maxConcurrency)
    }

    private static let librarySubdirectories: [(kind: AppFileKind, path: String)] = [
        (.preferences, "Preferences"),
        (.caches, "Caches"),
        (.appSupport, "Application Support"),
        (.savedState, "Saved Application State"),
        (.containers, "Containers"),
        (.groupContainers, "Group Containers"),
        (.logs, "Logs"),
        (.launchAgents, "LaunchAgents"),
        (.launchDaemons, "LaunchDaemons"),
        (.privacy, "WebKit"),
        (.privacy, "Cookies"),
        (.privacy, "HTTPStorages"),
        (.privacy, "Suggestions"),
    ]

    private static let containerDataSubdirectories = [
        "Data/Library/Caches",
        "Data/Library/Preferences",
        "Data/Library/HTTPStorages",
        "Data/Library/WebKit",
        "Data/Library/Saved Application State",
    ]

    private static var defaultLibraryRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
    }

    public func relatedFiles(
        for app: InstalledApplication,
        otherApps: [InstalledApplication] = [],
        libraryRoot: URL? = nil,
        homeRoot: URL? = nil,
        sink: ProgressSink? = nil
    ) async -> [AppFileGroup] {
        let root = libraryRoot ?? Self.defaultLibraryRoot
        let home = homeRoot ?? root.deletingLastPathComponent()
        let needles = Self.needles(for: app)
        let siblings = Self.siblingNeedles(of: app, among: otherApps)
        let footprints = KnownAppFootprint.footprints(forBundleID: app.bundleID)
        guard !needles.isEmpty || !footprints.isEmpty else { return [] }

        var matchedPaths: [String] = []
        var pending: [(kind: AppFileKind, url: URL)] = []

        for entry in Self.librarySubdirectories {
            let base = root.appendingPathComponent(entry.path, isDirectory: true)
            for url in Self.candidates(in: base, kind: entry.kind, includeContainerSubdirs: true) {
                guard url.path != app.url.path,
                      Self.matches(url.lastPathComponent, needles: needles),
                      !Self.matches(url.lastPathComponent, needles: siblings),
                      !Self.isRegisteredToAnotherApp(url.lastPathComponent, than: app),
                      !matchedPaths.contains(where: { url.path.hasPrefix($0 + "/") }) else { continue }
                matchedPaths.append(url.path)
                pending.append((entry.kind, url))
            }
        }

        // Curated footprints: add paths the name/bundle-ID match cannot see, and reclassify
        // name-matched folders that hold user data (VMs, game libraries, projects) as `.userData`.
        for footprint in footprints {
            for path in footprint.paths {
                for url in Self.resolve(path, libraryRoot: root, home: home) where url.path != app.url.path {
                    if let index = pending.firstIndex(where: { $0.url.path == url.path }) {
                        if path.kind == .userData { pending[index].kind = .userData }
                        continue
                    }
                    guard !matchedPaths.contains(where: { url.path.hasPrefix($0 + "/") }) else { continue }
                    // A curated parent replaces any children already matched beneath it.
                    pending.removeAll { $0.url.path.hasPrefix(url.path + "/") }
                    matchedPaths.removeAll { $0.hasPrefix(url.path + "/") }
                    matchedPaths.append(url.path)
                    pending.append((path.kind, url))
                }
            }
        }

        guard !pending.isEmpty else { return [] }
        let links = HardLinkRegistry()
        let total = pending.count

        let sized = await withTaskGroup(of: (AppFileKind, AppFile?).self) { group in
            var cursor = 0
            func enqueueNext() {
                guard cursor < total else { return }
                let job = pending[cursor]
                cursor += 1
                group.addTask {
                    if Task.isCancelled { return (job.kind, nil) }
                    guard let attrs = DirectoryWalker.attributes(of: job.url, links: links), attrs.size > 0 else {
                        return (job.kind, nil)
                    }
                    return (job.kind, AppFile(url: job.url, bytes: attrs.size, isBundle: attrs.isDirectory))
                }
            }

            for _ in 0..<min(maxConcurrency, total) { enqueueNext() }

            var byKind: [AppFileKind: [AppFile]] = [:]
            var finished = 0
            for await (kind, maybeFile) in group {
                finished += 1
                if let file = maybeFile {
                    byKind[kind, default: []].append(file)
                }
                await sink?.report(Double(finished) / Double(total), "Searching \(kind.rawValue)…")
                if !Task.isCancelled { enqueueNext() }
            }
            return byKind
        }

        return AppFileKind.allCases.compactMap { kind in
            sized[kind].map { AppFileGroup(kind: kind, items: $0.sorted { $0.bytes > $1.bytes }) }
        }
    }

    public func locateLeftovers(
        installedBundleIDs: Set<String>,
        libraryRoot: URL? = nil,
        sink: ProgressSink? = nil
    ) async -> [Leftover] {
        let root = libraryRoot ?? Self.defaultLibraryRoot
        let lowerInstalled = Set(installedBundleIDs.map { $0.lowercased() })
        let installedVendors = Set(lowerInstalled.map { $0.split(separator: ".").prefix(2).joined(separator: ".") })

        var seenPaths = Set<String>()
        var registeredCache: [String: Bool] = [:]
        var candidatesToSize: [(url: URL, bundleID: String, name: String)] = []

        for entry in Self.librarySubdirectories {
            let base = root.appendingPathComponent(entry.path, isDirectory: true)
            for url in Self.candidates(in: base, kind: entry.kind, includeContainerSubdirs: false) {
                let fileName = url.lastPathComponent
                guard let bundleID = Self.orphanBundleID(of: fileName),
                      seenPaths.insert(url.path).inserted else { continue }

                let norm = Self.normalizedID(bundleID)
                let lowerNorm = norm.lowercased()
                let vendor = lowerNorm.split(separator: ".").prefix(2).joined(separator: ".")
                if installedVendors.contains(vendor) { continue }
                if lowerInstalled.contains(where: { lowerNorm == $0 || lowerNorm.hasPrefix($0 + ".") || $0.hasPrefix(lowerNorm + ".") }) {
                    continue
                }
                let isReg: Bool
                if let cached = registeredCache[norm] {
                    isReg = cached
                } else {
                    let probed = Self.isRegisteredWithLaunchServices(norm)
                    registeredCache[norm] = probed
                    isReg = probed
                }
                if isReg { continue }

                candidatesToSize.append((url, bundleID, fileName))
            }
        }

        guard !candidatesToSize.isEmpty else { return [] }
        let total = candidatesToSize.count
        let links = HardLinkRegistry()

        let leftovers = await withTaskGroup(of: (String, Leftover?).self) { group in
            var cursor = 0
            func enqueueNext() {
                guard cursor < total else { return }
                let job = candidatesToSize[cursor]
                cursor += 1
                group.addTask {
                    if Task.isCancelled { return (job.name, nil) }
                    guard let attrs = DirectoryWalker.attributes(of: job.url, links: links), attrs.size > 0 else {
                        return (job.name, nil)
                    }
                    return (job.name, Leftover(url: job.url, bundleID: job.bundleID, name: job.name, bytes: attrs.size))
                }
            }

            for _ in 0..<min(maxConcurrency, total) { enqueueNext() }

            var out: [Leftover] = []
            var finished = 0
            for await (name, maybeLeftover) in group {
                finished += 1
                if let item = maybeLeftover { out.append(item) }
                await sink?.report(Double(finished) / Double(total), "Sizing \(name)…")
                if !Task.isCancelled { enqueueNext() }
            }
            return out
        }

        return leftovers.sorted { $0.bytes > $1.bytes }
    }

    static func orphanBundleID(of fileName: String) -> String? {
        let fileExtension = (fileName as NSString).pathExtension.lowercased()
        let stem: String
        switch fileExtension {
        case "plist", "containerbundle", "log", "savedstate", "binarycookies", "csstore":
            stem = (fileName as NSString).deletingPathExtension
        default:
            stem = fileName
        }
        let id = normalizedID(stem)
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3,
              let first = parts.first, (2...6).contains(first.count), first.allSatisfy(\.isLetter),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } })
        else { return nil }
        let lower = id.lowercased()
        guard !systemPrefixes.contains(where: { lower.hasPrefix($0) }) else { return nil }
        return stem
    }

    static func normalizedID(_ raw: String) -> String {
        var id = raw
        while true {
            let before = id
            for prefix in ["group.", "groups."] where id.hasPrefix(prefix) {
                id = String(id.dropFirst(prefix.count))
            }
            let parts = id.split(separator: ".", maxSplits: 1)
            if parts.count == 2, parts[0].count == 10,
               parts[0].allSatisfy({ $0.isUppercase || $0.isNumber }) {
                id = String(parts[1])
            }
            if id == before { return id }
        }
    }

    static let systemPrefixes = ["com.apple.", "apple.", "is.workflow.", "org.swift."]

    static func belongsToInstalledApp(_ rawID: String, installed: Set<String>) -> Bool {
        let id = normalizedID(rawID).lowercased()
        let vendor = id.split(separator: ".").prefix(2).joined(separator: ".")
        for installedID in installed {
            let other = installedID.lowercased()
            if id == other || id.hasPrefix(other + ".") || other.hasPrefix(id + ".") { return true }
            if other.split(separator: ".").prefix(2).joined(separator: ".") == vendor { return true }
        }
        return isRegisteredWithLaunchServices(normalizedID(rawID))
    }

    static func isRegisteredWithLaunchServices(_ bundleID: String) -> Bool {
        !registeredURLs(for: bundleID).isEmpty
    }

    private static func registeredURLs(for bundleID: String) -> [URL] {
        let urls = LSCopyApplicationURLsForBundleIdentifier(bundleID as CFString, nil)?.takeRetainedValue() as? [URL]
        return (urls ?? []).filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func strippedGroupPrefix(_ bundleID: String) -> String {
        bundleID.hasPrefix("group.") ? String(bundleID.dropFirst("group.".count)) : bundleID
    }

    static func needles(for app: InstalledApplication) -> [String] {
        var needles: [String] = []
        if let bundleID = app.bundleID?.lowercased(), !bundleID.isEmpty {
            needles.append(bundleID)
        }
        let name = app.name.lowercased()
        if name.count >= 4 {
            needles.append(name)
        }
        return needles
    }

    /// Needles of installed apps whose name or bundle ID starts with this app's, such as
    /// "Google Chrome Canary" for "Google Chrome". Their files are not leftovers of this app.
    static func siblingNeedles(of app: InstalledApplication, among otherApps: [InstalledApplication]) -> [String] {
        let own = needles(for: app)
        return otherApps
            .filter { $0.url != app.url }
            .flatMap(needles(for:))
            .filter { other in own.contains { other.count > $0.count && other.hasPrefix($0) } }
    }

    /// Catches siblings installed outside the folders the app list covers. A helper that lives
    /// inside the app itself does not count as another app.
    static func isRegisteredToAnotherApp(_ fileName: String, than app: InstalledApplication) -> Bool {
        guard let bundleID = app.bundleID?.lowercased(), !bundleID.isEmpty,
              let rawID = orphanBundleID(of: fileName) else { return false }
        var candidate = normalizedID(rawID)
        while candidate.lowercased().hasPrefix(bundleID + ".") {
            if registeredURLs(for: candidate).contains(where: { !$0.path.hasPrefix(app.url.path + "/") }) {
                return true
            }
            guard let lastDot = candidate.lastIndex(of: ".") else { break }
            candidate = String(candidate[..<lastDot])
        }
        return false
    }

    static func matches(_ fileName: String, needles: [String]) -> Bool {
        let lower = fileName.lowercased()
        for needle in needles {
            if needle.contains(".") {
                if containsBundleID(needle, in: lower) { return true }
            } else if lower == needle
                || lower.hasPrefix(needle + " ")
                || lower.hasPrefix(needle + ".")
                || lower.hasPrefix(needle + "-") {
                return true
            }
        }
        return false
    }

    /// True when the bundle ID appears as whole dot-separated parts. `com.microsoft.vscode` is in
    /// `com.microsoft.vscode.shipit` and `group.com.microsoft.vscode`, not in `com.microsoft.vscodeinsiders`.
    private static func containsBundleID(_ bundleID: String, in fileName: String) -> Bool {
        ("." + fileName + ".").contains("." + bundleID + ".")
    }

    /// Resolves a curated footprint path to existing, non-symlink URLs. `Library/…` paths are
    /// resolved against `libraryRoot` so tests and alternate roots stay isolated.
    static func resolve(_ path: KnownAppFootprint.Path, libraryRoot: URL, home: URL) -> [URL] {
        let rel = path.relativePath
        let base: URL
        if rel.hasPrefix("Library/") {
            base = libraryRoot.appendingPathComponent(String(rel.dropFirst("Library/".count)))
        } else {
            base = home.appendingPathComponent(rel)
        }
        func isRealItem(_ url: URL) -> Bool {
            guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]),
                  FileManager.default.fileExists(atPath: url.path) else { return false }
            return values.isSymbolicLink != true
        }
        guard let prefix = path.childPrefix else {
            return isRealItem(base) ? [base] : []
        }
        guard let entries = DirectoryWalker.readDirectory(atPath: base.path) else { return [] }
        return entries
            .filter { entry in
                // Versioned folders only (`PyCharm2025.1`), so `PyCharm` never claims `PyCharmCE2025.1`.
                guard entry.kind != .symlink, entry.name.hasPrefix(prefix) else { return false }
                return entry.name.dropFirst(prefix.count).first?.isNumber == true
            }
            .map { base.appendingPathComponent($0.name, isDirectory: $0.kind == .directory) }
    }

    private static func candidates(in base: URL, kind: AppFileKind, includeContainerSubdirs: Bool) -> [URL] {
        guard let entries = DirectoryWalker.readDirectory(atPath: base.path) else { return [] }
        var urls: [URL] = []
        urls.reserveCapacity(entries.count)
        for entry in entries {
            guard !entry.name.hasPrefix("."), entry.kind != .symlink else { continue }
            let entryURL = base.appendingPathComponent(entry.name, isDirectory: entry.kind == .directory)
            urls.append(entryURL)
            if includeContainerSubdirs,
               (kind == .containers || kind == .groupContainers),
               entry.kind == .directory {
                for subdirectory in containerDataSubdirectories {
                    urls.append(entryURL.appendingPathComponent(subdirectory))
                }
            }
        }
        return urls
    }
}
