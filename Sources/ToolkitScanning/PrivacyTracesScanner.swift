import Foundation
import ScanningCore

public enum PrivacyTraceCategory: String, CaseIterable, Sendable, Identifiable {
    case recentItems = "Recent Items"
    case downloadsHistory = "Downloads History"
    case cookies = "Cookies & Website Data"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .recentItems: return "clock.arrow.circlepath"
        case .downloadsHistory: return "arrow.down.circle"
        case .cookies: return "hand.raised"
        }
    }
}

public struct TraceRecord: Identifiable, Hashable, Sendable {
    public let url: URL
    public let name: String
    public let bytes: Int64

    public init(url: URL, name: String, bytes: Int64) {
        self.url = url
        self.name = name
        self.bytes = bytes
    }

    public var id: String { url.path }
}

public struct PrivacyTraceGroup: Identifiable, Sendable {
    public let category: PrivacyTraceCategory
    public let traces: [TraceRecord]

    public init(category: PrivacyTraceCategory, traces: [TraceRecord]) {
        self.category = category
        self.traces = traces
    }

    public var id: String { category.rawValue }
    public var totalBytes: Int64 { traces.map(\.bytes).reduce(0, +) }
}

public struct PrivacyTracesScanResults: Sendable {
    public let groups: [PrivacyTraceGroup]

    public init(groups: [PrivacyTraceGroup]) {
        self.groups = groups
    }

    public var totalBytes: Int64 { groups.map(\.totalBytes).reduce(0, +) }
    public var traceCount: Int { groups.map { $0.traces.count }.reduce(0, +) }
    public func group(_ category: PrivacyTraceCategory) -> PrivacyTraceGroup? {
        groups.first { $0.category == category }
    }
}

public enum PrivacyTraceCleaner {
    public static func remove(_ traces: [TraceRecord]) -> [String] {
        var failures: [String] = []
        for trace in traces {
            do {
                try FileManager.default.removeItem(at: trace.url)
            } catch {
                failures.append(trace.url.path)
            }
        }
        return failures
    }
}

public struct PrivacyTracesScanner: Sendable {
    public init() {}

    static let traceFiles: [(PrivacyTraceCategory, String)] = [
        (.recentItems, "~/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.RecentApplications.sfl2"),
        (.recentItems, "~/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.RecentApplications.sfl3"),
        (.recentItems, "~/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.RecentDocuments.sfl2"),
        (.recentItems, "~/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.RecentDocuments.sfl3"),
        (.recentItems, "~/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.RecentServers.sfl2"),
        (.recentItems, "~/Library/Preferences/com.apple.recentitems.plist"),
        (.downloadsHistory, "~/Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2"),
        (.cookies, "~/Library/Cookies/Cookies.binarycookies"),
    ]

    static func traceURLs(home: URL) -> [URL] {
        traceFiles.map { _, rawPath in
            let expanded = rawPath.hasPrefix("~/")
                ? home.appendingPathComponent(String(rawPath.dropFirst(2)))
                : URL(fileURLWithPath: rawPath)
            return expanded
        }
    }

    public func scan(sink: ProgressSink, home: URL = FileManager.default.homeDirectoryForCurrentUser) async -> PrivacyTracesScanResults {
        var byCategory: [PrivacyTraceCategory: [TraceRecord]] = [:]
        let urls = Self.traceURLs(home: home)
        let steps = urls.count + 1

        for (index, url) in urls.enumerated() {
            await sink.report(
                Double(index) / Double(steps),
                "Checking \(url.lastPathComponent)…"
            )
            guard let attributes = DirectoryWalker.attributes(of: url), attributes.size > 0 else { continue }
            let category = Self.traceFiles[index].0
            byCategory[category, default: []].append(
                TraceRecord(url: url, name: url.lastPathComponent, bytes: attributes.size)
            )
        }

        await sink.report(1, "Scan complete")
        let groups = PrivacyTraceCategory.allCases.compactMap { category -> PrivacyTraceGroup? in
            guard let traces = byCategory[category], !traces.isEmpty else { return nil }
            return PrivacyTraceGroup(category: category, traces: traces.sorted { $0.bytes > $1.bytes })
        }
        return PrivacyTracesScanResults(groups: groups)
    }
}
