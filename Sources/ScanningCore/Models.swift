import Foundation

public enum JunkCategory: String, Codable, Hashable, CaseIterable, Sendable {
    case systemJunk = "System Junk"
    case trashBins = "Trash Bins"
    case devJunk = "Development Junk"
    case appLanguages = "App Languages"
    case brokenPrefs = "Broken Preferences"

    public var symbol: String {
        switch self {
        case .systemJunk: return "trash.circle"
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
    public var items: [ScannedItem]
    public var scannedAt: Date

    public init(items: [ScannedItem], scannedAt: Date = Date()) {
        self.items = items
        self.scannedAt = scannedAt
    }

    public var totalBytes: Int64 { items.map(\.bytes).reduce(0, +) }

    public func items(in category: JunkCategory) -> [ScannedItem] {
        items.filter { $0.category == category }
    }

    public func bytes(in category: JunkCategory) -> Int64 {
        items(in: category).map(\.bytes).reduce(0, +)
    }

    public var categories: [JunkCategory] {
        JunkCategory.allCases.filter { !items(in: $0).isEmpty }
    }
}
