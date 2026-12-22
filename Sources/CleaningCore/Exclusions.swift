import Foundation

/// The files, folders and apps a person asked the app to leave alone.
public struct Exclusions: Sendable {
    /// Where the app keeps the list. Settings writes it, every cleanup reads it.
    public static let storageKey = "excludedCleanupPaths"

    private let paths: [String]

    public init(paths: [String]) {
        self.paths = paths.map(Self.normalized)
    }

    public static func saved(in defaults: UserDefaults = .standard) -> Exclusions {
        Exclusions(paths: defaults.stringArray(forKey: storageKey) ?? [])
    }

    /// True when the item is excluded, lies inside an exclusion, or holds one: removing a folder
    /// also removes what is inside it.
    public func protects(path: String) -> Bool {
        guard !paths.isEmpty else { return false }
        let item = Self.normalized(path)
        return paths.contains { $0 == item || item.hasPrefix($0 + "/") || $0.hasPrefix(item + "/") }
    }

    /// Lowercased because Mac disks ignore case by default.
    private static func normalized(_ path: String) -> String {
        (path as NSString).standardizingPath.lowercased()
    }
}
