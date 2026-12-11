import CoreServices
import Foundation
import ScanningCore

public struct LeftoverLocator: Sendable {
    public init() {}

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
        libraryRoot: URL? = nil,
        sink: ProgressSink? = nil
    ) async -> [AppFileGroup] {
        let root = libraryRoot ?? Self.defaultLibraryRoot
        let needles = Self.needles(for: app)
        var matched: [String] = []
        var byKind: [AppFileKind: [AppFile]] = [:]

        let directories = Self.librarySubdirectories
        for (index, entry) in directories.enumerated() {
            if let sink {
                await sink.report(Double(index) / Double(directories.count), "Searching \(entry.path)…")
            }
            let base = root.appendingPathComponent(entry.path, isDirectory: true)
            for url in Self.candidates(in: base, kind: entry.kind) {
                guard url.path != app.url.path,
                      Self.matches(url.lastPathComponent, needles: needles),
                      !matched.contains(where: { url.path.hasPrefix($0 + "/") }) else { continue }
                guard let attributes = DirectoryWalker.attributes(of: url), attributes.size > 0 else { continue }
                matched.append(url.path)
                byKind[entry.kind, default: []].append(
                    AppFile(url: url, bytes: attributes.size, isBundle: attributes.isDirectory)
                )
            }
        }

        return AppFileKind.allCases.compactMap { kind in
            byKind[kind].map { AppFileGroup(kind: kind, items: $0.sorted { $0.bytes > $1.bytes }) }
        }
    }

    public func locateLeftovers(
        installedBundleIDs: Set<String>,
        libraryRoot: URL? = nil,
        sink: ProgressSink? = nil
    ) async -> [Leftover] {
        let root = libraryRoot ?? Self.defaultLibraryRoot
        var seen = Set<String>()
        var leftovers: [Leftover] = []

        let directories = Self.librarySubdirectories
        for (index, entry) in directories.enumerated() {
            if let sink {
                await sink.report(Double(index) / Double(directories.count), "Searching \(entry.path)…")
            }
            let base = root.appendingPathComponent(entry.path, isDirectory: true)
            for url in Self.candidates(in: base, kind: entry.kind) {
                guard let bundleID = Self.orphanBundleID(of: url.lastPathComponent),
                      !Self.belongsToInstalledApp(bundleID, installed: installedBundleIDs),
                      !seen.contains(url.path) else { continue }
                seen.insert(url.path)
                guard let attributes = DirectoryWalker.attributes(of: url), attributes.size > 0 else { continue }
                leftovers.append(Leftover(url: url, bundleID: bundleID, name: url.lastPathComponent, bytes: attributes.size))
            }
        }

        return leftovers.sorted { $0.bytes > $1.bytes }
    }

    /// The bundle ID a Library entry is named after, or nil when the name is not
    /// clearly a reverse-DNS bundle ID (e.g. "Claude-api.local") or belongs to Apple.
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
        // Reverse-DNS: a short alphabetic first label ("com", "net", "io"…), then at least two more.
        guard parts.count >= 3,
              let first = parts.first, (2...6).contains(first.count), first.allSatisfy(\.isLetter),
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } })
        else { return nil }
        let lower = id.lowercased()
        guard !systemPrefixes.contains(where: { lower.hasPrefix($0) }) else { return nil }
        return stem
    }

    /// Strips what macOS adds around a bundle ID in Library names:
    /// "group." prefixes and Team ID prefixes ("6N38VWS5BX.ru.keepcoder.Telegram").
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

    /// Bundle ID families that belong to macOS itself or to developer tools, not to removable apps.
    static let systemPrefixes = ["com.apple.", "apple.", "is.workflow.", "org.swift."]

    /// True when the entry could belong to anything still on this Mac: the same
    /// app, one of its helpers/extensions/update caches ("….ShipIt", "….shared"),
    /// any app from the same vendor, or an app macOS knows about elsewhere.
    /// Deleting a live app's data is far worse than missing a leftover.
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
        guard let urls = LSCopyApplicationURLsForBundleIdentifier(bundleID as CFString, nil)?.takeRetainedValue() as? [URL] else {
            return false
        }
        return urls.contains { FileManager.default.fileExists(atPath: $0.path) }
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

    static func matches(_ fileName: String, needles: [String]) -> Bool {
        let lower = fileName.lowercased()
        for needle in needles {
            if needle.contains(".") {
                if lower.contains(needle) { return true }
            } else if lower == needle
                || lower.hasPrefix(needle + " ")
                || lower.hasPrefix(needle + ".")
                || lower.hasPrefix(needle + "-") {
                return true
            }
        }
        return false
    }

    private static func candidates(in base: URL, kind: AppFileKind) -> [URL] {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let entries = try? fm.contentsOfDirectory(
            at: base, includingPropertiesForKeys: [URLResourceKey](keys), options: []
        ) else { return [] }

        var urls: [URL] = []
        for entry in entries {
            let name = entry.lastPathComponent
            guard !name.hasPrefix(".") else { continue }
            guard let values = try? entry.resourceValues(forKeys: keys),
                  values.isSymbolicLink != true else { continue }
            urls.append(entry)
            if (kind == .containers || kind == .groupContainers), values.isDirectory == true {
                for subdirectory in containerDataSubdirectories {
                    urls.append(entry.appendingPathComponent(subdirectory))
                }
            }
        }
        return urls
    }
}
