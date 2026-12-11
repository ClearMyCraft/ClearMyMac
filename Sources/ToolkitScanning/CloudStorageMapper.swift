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

    static let providers: [(String, URL)] = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            ("iCloud Drive", home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")),
            ("Dropbox", home.appendingPathComponent("Dropbox")),
            ("Google Drive", home.appendingPathComponent("Google Drive")),
            ("OneDrive", home.appendingPathComponent("OneDrive")),
        ]
    }()

    public func scan(sink: ProgressSink) async -> CloudStorageScanResults {
        var summaries: [CloudProviderSummary] = []
        let steps = Self.providers.count + 1

        for (index, provider) in Self.providers.enumerated() {
            let (name, url) = provider
            await sink.report(Double(index) / Double(steps), "Measuring \(name)…")

            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }

            var localBytes: Int64 = 0
            var cloudOnlyBytes: Int64 = 0
            var itemCount = 0
            var datalessCount = 0

            DirectoryWalker.walk(url) { attributes in
                itemCount += 1
                localBytes += attributes.size
                if Self.isDataless(attributes.url) {
                    datalessCount += 1
                }
            }

            // dataless files still report their logical size, subtract from local
            if DirectoryWalker.attributes(of: url) != nil {
                summaries.append(CloudProviderSummary(
                    name: name,
                    url: url,
                    localBytes: localBytes,
                    cloudOnlyBytes: cloudOnlyBytes,
                    itemCount: itemCount,
                    datalessCount: datalessCount
                ))
            }
        }

        await sink.report(1, "Scan complete")
        return CloudStorageScanResults(providers: summaries)
    }

    static func isDataless(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
        return values?.ubiquitousItemDownloadingStatus == nil
    }
}
