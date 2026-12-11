import Foundation

public enum SpaceLensTag: String, CaseIterable, Sendable {
    case hot
    case warm
    case dormant
    case churn
    case config
    case large
}

public final class SpaceLensNode: Identifiable, @unchecked Sendable {
    public let url: URL
    public let name: String
    public let isFolder: Bool
    public private(set) var size: Int64 = 0
    public private(set) var modified: Date?
    public private(set) var tags: Set<SpaceLensTag> = []
    public private(set) var children: [SpaceLensNode] = []
    /// Smaller files in this folder that are counted in `size` but not listed
    /// one by one (keeps the map light for folders with thousands of files).
    public private(set) var looseFileCount = 0
    public private(set) var looseFileBytes: Int64 = 0

    public init(url: URL, name: String, isFolder: Bool) {
        self.url = url
        self.name = name
        self.isFolder = isFolder
    }

    public var id: String { url.path }

    func addSize(_ delta: Int64) { size = max(0, size + delta) }

    func setModified(_ date: Date?) { modified = date }

    func absorb(child: SpaceLensNode) {
        addSize(child.size)
        if let laterDate = laterDate(modified, child.modified) {
            modified = laterDate
        }
    }

    func seal(children: [SpaceLensNode]) { self.children = children }

    func setLooseFiles(count: Int, bytes: Int64) {
        looseFileCount = count
        looseFileBytes = bytes
    }

    func applyTags(largeFileBytes: Int64, largeFolderBytes: Int64) {
        var computed: Set<SpaceLensTag> = []
        let path = url.path
        let lowerName = name.lowercased()

        if path.contains("/Caches")
            || lowerName.contains("cache")
            || lowerName.contains("temporary")
            || lowerName == "tmp"
            || lowerName == "logs"
            || lowerName == "log"
            || lowerName.contains("crashreport") {
            computed.insert(.churn)
        }
        if path.contains("/Application Support")
            || path.contains("/Preferences")
            || path.contains("/Containers")
            || path.contains("/Group Containers")
            || path.contains("/Saved Application State") {
            computed.insert(.config)
        }
        if let modified {
            let age = Date().timeIntervalSince(modified)
            if age <= 7 * 86400 {
                computed.insert(.hot)
            } else if age <= 60 * 86400 {
                computed.insert(.warm)
            } else {
                computed.insert(.dormant)
            }
        }
        if isFolder ? size >= largeFolderBytes : size >= largeFileBytes {
            computed.insert(.large)
        }
        tags = computed
    }
}

func laterDate(_ a: Date?, _ b: Date?) -> Date? {
    switch (a, b) {
    case (nil, _): return b
    case (_, nil): return a
    case (let x?, let y?): return x > y ? x : y
    }
}

public enum SpaceLensTree {
    @discardableResult
    public static func prune(_ node: SpaceLensNode, _ removed: Set<String>) -> Int64 {
        var kept: [SpaceLensNode] = []
        var removedBytes: Int64 = 0
        kept.reserveCapacity(node.children.count)
        for child in node.children {
            if removed.contains(child.id) {
                removedBytes += child.size
            } else {
                removedBytes += prune(child, removed)
                kept.append(child)
            }
        }
        if removedBytes > 0 {
            node.addSize(-removedBytes)
        }
        node.seal(children: kept)
        return removedBytes
    }

    /// Builds a finished node from known sizes instead of walking the disk
    /// (demo data, previews). A folder's size is its children plus `looseBytes`,
    /// and its date is the latest of theirs unless one is given.
    public static func make(
        url: URL,
        name: String? = nil,
        isFolder: Bool,
        bytes: Int64 = 0,
        modified: Date? = nil,
        children: [SpaceLensNode] = [],
        looseCount: Int = 0,
        looseBytes: Int64 = 0,
        largeFileBytes: Int64 = 100_000_000,
        largeFolderBytes: Int64 = 500_000_000
    ) -> SpaceLensNode {
        let node = SpaceLensNode(url: url, name: name ?? url.lastPathComponent, isFolder: isFolder)
        node.setModified(modified)
        node.addSize(isFolder ? looseBytes : bytes)
        for child in children { node.absorb(child: child) }
        if modified != nil { node.setModified(modified) }
        node.setLooseFiles(count: looseCount, bytes: looseBytes)
        node.seal(children: children.sorted { $0.size > $1.size })
        node.applyTags(largeFileBytes: largeFileBytes, largeFolderBytes: largeFolderBytes)
        return node
    }

    public static func flatten(_ node: SpaceLensNode) -> [String: SpaceLensNode] {
        var map = [node.id: node]
        for child in node.children {
            map.merge(flatten(child)) { _, new in new }
        }
        return map
    }
}

public enum SpaceLensFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case hot = "Active Workspaces"
    case warm = "Regularly Used"
    case dormant = "Rarely Changed"
    case large = "Large Stores"
    case churn = "Caches & Temporary"
    case config = "App Settings & Data"

    public var id: String { rawValue }

    public func matches(_ node: SpaceLensNode) -> Bool {
        switch self {
        case .all: return true
        case .hot: return node.tags.contains(.hot)
        case .warm: return node.tags.contains(.warm)
        case .dormant: return node.tags.contains(.dormant)
        case .large: return node.tags.contains(.large)
        case .churn: return node.tags.contains(.churn)
        case .config: return node.tags.contains(.config)
        }
    }
}
