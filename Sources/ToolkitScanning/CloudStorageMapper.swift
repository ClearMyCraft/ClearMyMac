import Darwin
import Foundation
import ScanningCore

public struct CloudProviderSummary: Identifiable, Sendable {
    public let name: String
    public let url: URL
    public let localBytes: Int64
    public let cloudOnlyBytes: Int64
    public let itemCount: Int
    public let datalessCount: Int

    public init(
        name: String, url: URL, localBytes: Int64,
        cloudOnlyBytes: Int64, itemCount: Int, datalessCount: Int
    ) {
        self.name = name
        self.url = url
        self.localBytes = localBytes
        self.cloudOnlyBytes = cloudOnlyBytes
        self.itemCount = itemCount
        self.datalessCount = datalessCount
    }

    public var id: String { name }
}

public struct CloudStorageScanResults: Sendable {
    public let providers: [CloudProviderSummary]

    public init(providers: [CloudProviderSummary]) {
        self.providers = providers
    }

    public var totalLocalBytes: Int64 { providers.map(\.localBytes).reduce(0, +) }
    public var totalCloudOnlyBytes: Int64 { providers.map(\.cloudOnlyBytes).reduce(0, +) }
}

public struct CloudStorageMapper: Sendable {
    public init() {}

    private static func discoverProviders() -> [(String, URL)] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var list: [(String, URL)] = [
            ("iCloud Drive", home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")),
            ("Dropbox", home.appendingPathComponent("Dropbox")),
            ("Google Drive", home.appendingPathComponent("Google Drive")),
            ("OneDrive", home.appendingPathComponent("OneDrive")),
        ]
        let cloudStorage = home.appendingPathComponent("Library/CloudStorage")
        if let entries = DirectoryWalker.readDirectory(atPath: cloudStorage.path) {
            for entry in entries where entry.kind == .directory && !entry.name.hasPrefix(".") {
                let lower = entry.name.lowercased()
                let label: String
                if lower.contains("dropbox") { label = "Dropbox" }
                else if lower.contains("googledrive") || lower.contains("google") { label = "Google Drive" }
                else if lower.contains("onedrive") { label = "OneDrive" }
                else { label = entry.name }
                if !list.contains(where: { $0.0 == label && FileManager.default.fileExists(atPath: $0.1.path) }) {
                    list.append((label, cloudStorage.appendingPathComponent(entry.name)))
                }
            }
        }
        return list
    }

    public func scan(sink: ProgressSink) async -> CloudStorageScanResults {
        let candidates = Self.discoverProviders()
        var summaries: [CloudProviderSummary] = []
        var seenNames = Set<String>()
        let steps = max(candidates.count + 1, 1)

        for (index, provider) in candidates.enumerated() {
            if Task.isCancelled { break }
            let (name, url) = provider
            guard !seenNames.contains(name) else { continue }
            var st = stat()
            guard lstat(url.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { continue }
            seenNames.insert(name)

            await sink.report(Double(index) / Double(steps), "Measuring \(name)…")

            let rootDev = Int32(st.st_dev)
            let links = HardLinkRegistry()
            var localBytes: Int64 = 0
            var cloudOnlyBytes: Int64 = 0
            var itemCount = 0
            var datalessCount = 0
            var stack: [String] = [url.path]

            while let dirPath = stack.popLast() {
                if Task.isCancelled { break }
                guard let entries = DirectoryWalker.readDirectory(atPath: dirPath) else { continue }
                let prefix = dirPath.hasSuffix("/") ? dirPath : dirPath + "/"
                for entry in entries {
                    switch entry.kind {
                    case .symlink, .other:
                        continue
                    case .directory:
                        guard entry.dev == rootDev else { continue }
                        stack.append(prefix + entry.name)
                    case .regularFile:
                        itemCount += 1
                        let first = entry.linkCount > 1 ? links.isFirstSighting(dev: entry.dev, ino: entry.ino) : true
                        if entry.onDiskBytes == 0 && entry.logicalBytes >= 4096 {
                            datalessCount += 1
                            if first { cloudOnlyBytes += entry.logicalBytes }
                        } else if first {
                            localBytes += entry.onDiskBytes
                        }
                    }
                }
            }

            summaries.append(CloudProviderSummary(
                name: name,
                url: url,
                localBytes: localBytes,
                cloudOnlyBytes: cloudOnlyBytes,
                itemCount: itemCount,
                datalessCount: datalessCount
            ))
        }

        await sink.report(1, "Scan complete")
        return CloudStorageScanResults(providers: summaries)
    }
}
