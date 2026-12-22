import Foundation

/// The last check before anything is removed.
///
/// Scanners decide what is worth offering. This list decides what is never removed, whoever asks:
/// a scanner with a bad rule, a stale selection, the command line, or a person who picked the wrong
/// folder in Space Lens. A refused item is reported as failed and stays where it is.
public struct ProtectedPaths: Sendable {
    private let home: String

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = Self.normalized(home)
    }

    /// Folders that are protected together with everything inside them.
    private static let systemTrees = [
        "/system", "/bin", "/sbin", "/etc", "/dev", "/cores", "/var",
        "/library/apple", "/library/keychains", "/library/systemextensions",
        "/library/security", "/library/privilegedhelpertools",
    ]

    /// Exceptions inside the trees above: per-user temporary files.
    private static let removableSystemTrees = ["/var/folders", "/var/tmp"]

    /// Relative to the home folder. Protected together with everything inside them.
    private static let homeTrees = [
        ".ssh", ".gnupg", ".aws", ".kube", ".password-store", ".config/gcloud", ".config/gh",
        "library/keychains", "library/accounts", "library/identityservices", "library/passes",
    ]

    /// Relative to the home folder. The folder itself is protected, what is inside it is not.
    private static let homeFolders = [
        "applications", "desktop", "documents", "downloads", "library", "movies", "music",
        "pictures", "public", ".trash", ".config", ".cache", ".local", ".local/share",
        "library/application support", "library/caches", "library/containers",
        "library/group containers", "library/logs", "library/preferences",
        "library/saved application state", "library/launchagents", "library/mobile documents",
        "library/mobile documents/com~apple~clouddocs",
        "library/cloudstorage", "library/mail", "library/messages", "library/calendars",
        "library/safari", "library/photos", "library/developer", "library/webkit",
        "library/httpstorages", "library/cookies",
    ]

    /// Folders outside the home folder. The folder itself is protected, what is inside it is not.
    private static let systemFolders = [
        "/", "/applications", "/applications/utilities", "/library", "/users", "/users/shared",
        "/volumes", "/private", "/opt", "/opt/homebrew", "/tmp", "/var/tmp", "/var/folders",
        "/usr/local",
    ]

    /// Saved browser passwords.
    private static let passwordFiles: Set<String> = [
        "login data", "login data for account", "key4.db", "logins.json",
    ]

    /// Library packages that break when a file inside them disappears. The package itself can go.
    private static let libraryPackages = [".photoslibrary/", ".musiclibrary/", ".tvlibrary/"]

    public func isProtected(_ url: URL) -> Bool {
        Self.spellings(of: url).contains(where: isProtected(normalizedPath:))
    }

    private func isProtected(normalizedPath path: String) -> Bool {
        if Self.systemFolders.contains(path) || path == home { return true }

        if Self.libraryPackages.contains(where: { path.contains($0) }) { return true }

        // A whole disk (`/Volumes/Backup`) or another person's whole home folder.
        let parts = path.split(separator: "/")
        if let name = parts.last, Self.passwordFiles.contains(String(name)) { return true }
        if parts.count == 2, parts[0] == "volumes" || parts[0] == "users" { return true }
        // Direct children of /Library are shared by every app on the Mac.
        if parts.count == 2, parts[0] == "library" { return true }

        if Self.isInside(path, anyOf: ["/usr"]) && !path.hasPrefix("/usr/local/") { return true }
        if Self.isInside(path, anyOf: Self.systemTrees),
           !Self.removableSystemTrees.contains(where: { path.hasPrefix($0 + "/") }) {
            return true
        }

        guard path.hasPrefix(home + "/") else { return false }
        let relative = String(path.dropFirst(home.count + 1))
        return Self.homeFolders.contains(relative) || Self.isInside(relative, anyOf: Self.homeTrees)
    }

    private static func isInside(_ path: String, anyOf trees: [String]) -> Bool {
        trees.contains { path == $0 || path.hasPrefix($0 + "/") }
    }

    /// The path as written, and with symlinks in its parent folders followed. The last component is
    /// never followed, because removing a symlink removes the link and not what it points to.
    private static func spellings(of url: URL) -> Set<String> {
        let standardized = url.standardizedFileURL
        let parent = standardized.deletingLastPathComponent().resolvingSymlinksInPath()
        return [
            normalized(standardized),
            normalized(parent.appendingPathComponent(standardized.lastPathComponent)),
        ]
    }

    /// Lowercased because Mac disks ignore case by default, and without the `/private` that macOS
    /// puts in front of `/etc`, `/tmp` and `/var`.
    private static func normalized(_ url: URL) -> String {
        var path = url.standardizedFileURL.path.lowercased()
        for name in ["etc", "tmp", "var"] where path == "/private/\(name)" || path.hasPrefix("/private/\(name)/") {
            path = String(path.dropFirst("/private".count))
        }
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }
}

/// Recognises items that are already in a Trash folder, where "move to Trash" has nothing left to do.
public enum TrashLocation {
    public static func contains(_ url: URL) -> Bool {
        let parents = url.standardizedFileURL.deletingLastPathComponent().pathComponents
        return parents.contains(".Trash") || parents.contains(".Trashes")
    }
}
