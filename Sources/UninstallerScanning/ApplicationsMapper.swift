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

    public init(searchDirectories: [String] = ApplicationsMapper.defaultDirectories, maxConcurrency: Int = 6) {
        self.searchDirectories = searchDirectories
        self.maxConcurrency = maxConcurrency
    }

    public func locateApplications(sink: ProgressSink) async -> [InstalledApplication] {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        var candidates: [URL] = []
        var seen = Set<String>()

        for directory in searchDirectories {
            let expanded = NSString(string: directory).expandingTildeInPath
            let entries = (try? fm.contentsOfDirectory(
                at: URL(fileURLWithPath: expanded),
                includingPropertiesForKeys: [URLResourceKey](keys),
                options: []
            )) ?? []
            for entry in entries {
                let name = entry.lastPathComponent
                guard name.hasSuffix(".app"), !name.hasPrefix(".") else { continue }
                guard let values = try? entry.resourceValues(forKeys: keys),
                      values.isSymbolicLink != true else { continue }
                guard !seen.contains(entry.path) else { continue }
                seen.insert(entry.path)
                candidates.append(entry)
            }
        }

        var apps: [InstalledApplication] = []
        let chunks = Self.chunk(candidates, maxConcurrency)
        for (index, chunk) in chunks.enumerated() {
            let described = await withTaskGroup(of: InstalledApplication?.self) { group in
                for url in chunk {
                    group.addTask { Self.describe(url) }
                }
                var out: [InstalledApplication] = []
                for await part in group {
                    if let part { out.append(part) }
                }
                return out
            }
            apps.append(contentsOf: described)
            await sink.report(
                Double(index + 1) / Double(max(chunks.count, 1)),
                "Reading \(chunk.first?.lastPathComponent ?? "applications")…"
            )
        }

        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func describe(_ url: URL) -> InstalledApplication? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return nil }

        let bundle = Bundle(url: url)
        let bundleID = bundle?.bundleIdentifier
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let version = bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let isSystem = url.path.hasPrefix("/System/")

        var bytes: Int64 = 0
        if !isSystem {
            DirectoryWalker.walk(url) { attributes in
                bytes += attributes.size
            }
        }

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

    private static func chunk<T>(_ items: [T], _ size: Int) -> [[T]] {
        guard size > 0 else { return [items] }
        return stride(from: 0, to: items.count, by: size).map {
            Array(items[$0..<Swift.min($0 + size, items.count)])
        }
    }
}
