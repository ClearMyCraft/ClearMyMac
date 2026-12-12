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
    public let safetyReason: String

    public init(
        path: URL, name: String, detail: String = "",
        category: JunkCategory, bytes: Int64, isSelected: Bool = true,
        safetyReason: String? = nil
    ) {
        self.path = path
        self.name = name
        self.detail = detail
        self.category = category
        self.bytes = bytes
        self.isSelected = isSelected
        self.safetyReason = safetyReason ?? Self.defaultSafetyReason(path: path, name: name, category: category, isSelected: isSelected)
    }

    public var id: String { path.path }

    public static func defaultSafetyReason(path: URL, name: String, category: JunkCategory, isSelected: Bool) -> String {
        let p = path.path
        if p.contains("/DerivedData") {
            return "Rebuilt automatically by Xcode on your next build; source code and project settings are untouched."
        }
        if p.contains("DeviceSupport") || p.contains("CoreSimulator/Caches") {
            return "Cached debug symbols and simulator caches; Xcode re-downloads them on demand when a device connects."
        }
        if p.contains("/Xcode/Archives") {
            return "Old packaged .xcarchive build bundles; remove once distributed or backed up."
        }
        if p.contains("_cacache") || p.contains("pnpm/store") || p.contains(".cargo/registry") || p.contains(".gradle/caches") || p.contains(".cache/uv") || p.contains(".cache/pip") {
            return "Downloaded package archive cache; package managers fetch needed versions again automatically."
        }
        if p.contains("MobileSync/Backup") {
            return "Opt-in local iOS/iPadOS backup; kept unselected by default so you only remove old device backups."
        }
        if p.contains("Mail Downloads") {
            return "Local copy of opened email attachments; original messages and attachments remain on your mail server."
        }
        if p.contains("Messages/Attachments") {
            return "Opt-in local Messages media archive; kept unselected by default to protect chat photos."
        }
        if p.contains("/Logs/") || p.hasPrefix("/private/var/log") {
            return "Diagnostic and crash log history; apps create fresh log files automatically when needed."
        }
        switch category {
        case .systemJunk:
            return "Temporary application cache; macOS and apps regenerate needed cache files automatically."
        case .creativeAndMessaging:
            return "Regenerable media preview/render cache; project files and chat histories are never touched."
        case .systemData:
            return isSelected
                ? "Reconstructible local attachment or update archive inside macOS System Data."
                : "Opt-in System Data archive; unselected by default until you review it."
        case .trashBins:
            return "Files you previously moved to the Trash bin."
        case .devJunk:
            return "Rebuildable developer toolchain cache; source repositories and credentials remain untouched."
        case .appLanguages:
            return "Unused localization strings outside your active macOS system languages."
        case .brokenPrefs:
            return "Malformed or broken settings file; moving it to Trash lets the app write clean defaults."
        }
    }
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
