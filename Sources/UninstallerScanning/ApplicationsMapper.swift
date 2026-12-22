import Foundation
import ScanningCore

public struct ApplicationsMapper: Sendable {
    public static let defaultDirectories = [
        "/Applications",
        "/Applications/Utilities",
        "/System/Applications",
        "~/Applications",
    ]

    private let searchDirectories: [String]
    private let maxConcurrency: Int

    public init(searchDirectories: [String] = ApplicationsMapper.defaultDirectories, maxConcurrency: Int = 10) {
        self.searchDirectories = searchDirectories
        self.maxConcurrency = max(1, maxConcurrency)
    }

    public static func quickInstalledBundleIDs(searchDirectories: [String] = ApplicationsMapper.defaultDirectories) -> Set<String> {
        Set(quickInstalledApplications(searchDirectories: searchDirectories).compactMap(\.bundleID))
    }

    /// Names and bundle IDs only. Sizes and dates are left empty because they are slow to read.
    public static func quickInstalledApplications(
        searchDirectories: [String] = ApplicationsMapper.defaultDirectories
    ) -> [InstalledApplication] {
        var apps: [InstalledApplication] = []
        for directory in searchDirectories {
            let expanded = NSString(string: directory).expandingTildeInPath
            guard let entries = DirectoryWalker.readDirectory(atPath: expanded) else { continue }
            let base = URL(fileURLWithPath: expanded, isDirectory: true)
            for entry in entries where entry.kind == .directory && entry.name.hasSuffix(".app") && !entry.name.hasPrefix(".") {
                let appURL = base.appendingPathComponent(entry.name, isDirectory: true)
                apps.append(InstalledApplication(
                    url: appURL, name: appURL.deletingPathExtension().lastPathComponent,
                    bundleID: Bundle(url: appURL)?.bundleIdentifier, version: nil,
                    bytes: 0, isSystem: false, lastOpened: nil
                ))
            }
        }
        return apps
    }

    public func locateApplications(sink: ProgressSink) async -> [InstalledApplication] {
        var candidates: [URL] = []
        var seen = Set<String>()

        for directory in searchDirectories {
            let expanded = NSString(string: directory).expandingTildeInPath
            guard let entries = DirectoryWalker.readDirectory(atPath: expanded) else { continue }
            let base = URL(fileURLWithPath: expanded, isDirectory: true)
            for entry in entries {
                guard entry.kind == .directory,
                      entry.name.hasSuffix(".app"),
                      !entry.name.hasPrefix(".") else { continue }
                let fullURL = base.appendingPathComponent(entry.name, isDirectory: true)
                guard seen.insert(fullURL.path).inserted else { continue }
                candidates.append(fullURL)
            }
        }

        guard !candidates.isEmpty else { return [] }
        let total = candidates.count
        let links = HardLinkRegistry()

        // Rolling worker pool: large bundles (e.g. Xcode.app) never stall idle cores.
        let apps = await withTaskGroup(of: (String, InstalledApplication?).self) { group in
            var cursor = 0
            func enqueueNext() {
                guard cursor < total else { return }
                let url = candidates[cursor]
                cursor += 1
                group.addTask {
                    if Task.isCancelled { return (url.lastPathComponent, nil) }
                    return (url.lastPathComponent, Self.describe(url, links: links))
                }
            }

            for _ in 0..<min(maxConcurrency, total) { enqueueNext() }

            var collected: [InstalledApplication] = []
            collected.reserveCapacity(total)
            var finished = 0
            for await (appName, maybeApp) in group {
                finished += 1
                if let app = maybeApp { collected.append(app) }
                await sink.report(Double(finished) / Double(total), "Reading \(appName)…")
                if !Task.isCancelled { enqueueNext() }
            }
            return collected
        }

        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func describe(_ url: URL, links: HardLinkRegistry? = nil) -> InstalledApplication? {
        let isSystem = url.path.hasPrefix("/System/")
        var bytes: Int64 = 0
        if !isSystem {
            guard let attrs = DirectoryWalker.attributes(of: url, links: links) else { return nil }
            bytes = attrs.size
        } else {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return nil }
        }

        let bundle = Bundle(url: url)
        let bundleID = bundle?.bundleIdentifier
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let version = bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

        let values = try? url.resourceValues(forKeys: [.contentAccessDateKey, .contentModificationDateKey])
        let lastOpened = values?.contentAccessDate ?? values?.contentModificationDate

        return InstalledApplication(
            url: url,
            name: name,
            bundleID: bundleID,
            version: version,
            bytes: bytes,
            isSystem: isSystem,
            lastOpened: lastOpened
        )
    }
}
