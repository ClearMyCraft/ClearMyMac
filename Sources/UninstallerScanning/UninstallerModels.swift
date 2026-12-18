import Foundation

public struct InstalledApplication: Identifiable, Hashable, Sendable {
    public let url: URL
    public let name: String
    public let bundleID: String?
    public let version: String?
    public let bytes: Int64
    public let isSystem: Bool
    public let lastOpened: Date?

    public init(
        url: URL, name: String, bundleID: String?, version: String?,
        bytes: Int64, isSystem: Bool, lastOpened: Date?
    ) {
        self.url = url
        self.name = name
        self.bundleID = bundleID
        self.version = version
        self.bytes = bytes
        self.isSystem = isSystem
        self.lastOpened = lastOpened
    }

    public var id: String { url.path }
}

public struct AppFileGroup: Identifiable, Hashable, Sendable {
    public let kind: AppFileKind
    public let items: [AppFile]

    public init(kind: AppFileKind, items: [AppFile]) {
        self.kind = kind
        self.items = items
    }

    public var id: String { kind.rawValue }

    public var totalBytes: Int64 { items.map(\.bytes).reduce(0, +) }
}

public struct AppFile: Hashable, Sendable {
    public let url: URL
    public let bytes: Int64
    public let isBundle: Bool

    public init(url: URL, bytes: Int64, isBundle: Bool) {
        self.url = url
        self.bytes = bytes
        self.isBundle = isBundle
    }
}

public enum AppFileKind: String, CaseIterable, Sendable {
    case preferences = "Preferences"
    case caches = "Caches"
    case appSupport = "Application Support"
    case savedState = "Saved Application State"
    case containers = "Containers"
    case groupContainers = "Group Containers"
    case logs = "Logs"
    case launchAgents = "Launch Agents"
    case launchDaemons = "Launch Daemons"
    case privacy = "Privacy Files"
    /// Projects, libraries, VMs, settings and extensions the user may want to keep.
    /// Surfaced for a complete uninstall but never selected by default.
    case userData = "User Data & Settings"
    case other = "Other Files"

    /// Every kind except `.userData` is pre-selected when an uninstall plan is built.
    public var isSelectedByDefault: Bool { self != .userData }

    public var searchDirectories: [String] {
        switch self {
        case .preferences: return ["Preferences"]
        case .caches: return ["Caches"]
        case .appSupport: return ["Application Support"]
        case .savedState: return ["Saved Application State"]
        case .containers: return ["Containers"]
        case .groupContainers: return ["Group Containers"]
        case .logs: return ["Logs"]
        case .launchAgents: return ["LaunchAgents"]
        case .launchDaemons: return ["LaunchDaemons"]
        case .privacy: return ["WebKit", "Cookies", "HTTPStorages", "Suggestions"]
        case .userData, .other: return []
        }
    }
}

public struct Leftover: Identifiable, Hashable, Sendable {
    public let url: URL
    public let bundleID: String
    public let name: String
    public let bytes: Int64

    public init(url: URL, bundleID: String, name: String, bytes: Int64) {
        self.url = url
        self.bundleID = bundleID
        self.name = name
        self.bytes = bytes
    }

    public var id: String { url.path }
}

public struct UninstallPlan: Sendable {
    public let app: InstalledApplication
    public let groups: [AppFileGroup]

    public init(app: InstalledApplication, groups: [AppFileGroup]) {
        self.app = app
        self.groups = groups
    }

    public var totalBytes: Int64 {
        app.bytes + groups.map(\.totalBytes).reduce(0, +)
    }

    public var relatedFileCount: Int {
        groups.map(\.items.count).reduce(0, +)
    }
}
