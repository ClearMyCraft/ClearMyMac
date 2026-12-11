import Foundation
import ScanningCore

public protocol JunkKnowledgeBase: Sendable {
    var scanRoots: [URL] { get }
}

public struct CachesKnowledgeBase: JunkKnowledgeBase {
    public let scanRoots: [URL]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let library = home.appendingPathComponent("Library")
        scanRoots = [
            library.appendingPathComponent("Caches"),
        ]
    }
}

public struct LogsKnowledgeBase: JunkKnowledgeBase {
    public let scanRoots: [URL]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        scanRoots = [
            home.appendingPathComponent("Library/Logs"),
            URL(fileURLWithPath: "/private/var/log", isDirectory: true),
        ]
    }
}

public struct XcodeJunkKnowledgeBase: JunkKnowledgeBase {
    public let scanRoots: [URL]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let developer = home.appendingPathComponent("Library/Developer")
        scanRoots = [
            developer.appendingPathComponent("Xcode/DerivedData"),
            developer.appendingPathComponent("Xcode/iOS DeviceSupport"),
            developer.appendingPathComponent("Xcode/Archives"),
            developer.appendingPathComponent("CoreSimulator/Caches"),
        ]
    }
}

public struct TrashBinsKnowledgeBase: JunkKnowledgeBase {
    public let scanRoots: [URL]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        var roots = [home.appendingPathComponent(".Trash")]
        let fm = FileManager.default
        if let volumes = try? fm.contentsOfDirectory(
            at: URL(fileURLWithPath: "/Volumes"), includingPropertiesForKeys: [.isDirectoryKey]
        ) {
            for volume in volumes where volume.lastPathComponent != "Macintosh HD" {
                roots.append(volume.appendingPathComponent(".Trashes"))
            }
        }
        scanRoots = roots
    }
}
