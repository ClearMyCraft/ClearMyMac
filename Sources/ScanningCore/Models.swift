import Foundation

public enum JunkCategory: String, Codable, Hashable, CaseIterable, Sendable {
    case systemJunk = "System Junk"
    case creativeAndMessaging = "Creative & Messaging Caches"
    case systemData = "System Data & Backups"
    case trashBins = "Trash Bins"
    case devJunk = "Development Junk"
    case appLanguages = "App Languages"
    case brokenPrefs = "Broken Preferences"

    public var symbol: String {
        switch self {
        case .systemJunk: return "trash.circle"
        case .creativeAndMessaging: return "film.stack"
        case .systemData: return "externaldrive.badge.timemachine"
        case .trashBins: return "trash"
        case .devJunk: return "hammer"
        case .appLanguages: return "globe"
        case .brokenPrefs: return "gear.badge.questionmark"
        }
    }
}

public struct ScannedItem: Identifiable, Hashable, Codable, Sendable {
    public let path: URL
    public let name: String
    public let detail: String
    public let category: JunkCategory
    public let bytes: Int64
    public var isSelected: Bool

    public init(
        path: URL, name: String, detail: String = "",
        category: JunkCategory, bytes: Int64, isSelected: Bool = true
    ) {
        self.path = path
        self.name = name
        self.detail = detail
        self.category = category
        self.bytes = bytes
        self.isSelected = isSelected
    }

    public var id: String { path.path }
}

public struct ScanResults: Sendable {
    public var items: [ScannedItem] {
        didSet { rebuildIndex() }
    }
    public var scannedAt: Date

    public private(set) var totalBytes: Int64 = 0
    public private(set) var selectedBytes: Int64 = 0
    public private(set) var selectedCount: Int = 0
    public private(set) var categories: [JunkCategory] = []
    private var byCategory: [JunkCategory: [ScannedItem]] = [:]
    private var bytesByCategory: [JunkCategory: Int64] = [:]

    public init(items: [ScannedItem], scannedAt: Date = Date()) {
        self.items = items
        self.scannedAt = scannedAt
        rebuildIndex()
    }

    private mutating func rebuildIndex() {
        var total: Int64 = 0
        var selBytes: Int64 = 0
        var selCount = 0
        var grouped: [JunkCategory: [ScannedItem]] = [:]
        var catBytes: [JunkCategory: Int64] = [:]

        for item in items {
            total += item.bytes
            if item.isSelected {
                selBytes += item.bytes
                selCount += 1
            }
            grouped[item.category, default: []].append(item)
            catBytes[item.category, default: 0] += item.bytes
        }

        totalBytes = total
        selectedBytes = selBytes
        selectedCount = selCount
        byCategory = grouped
        bytesByCategory = catBytes
        categories = JunkCategory.allCases.filter { !(grouped[$0]?.isEmpty ?? true) }
    }

    public func items(in category: JunkCategory) -> [ScannedItem] {
        byCategory[category] ?? []
    }

    public func bytes(in category: JunkCategory) -> Int64 {
        bytesByCategory[category] ?? 0
    }
}
