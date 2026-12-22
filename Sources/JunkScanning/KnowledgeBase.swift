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
            developer.appendingPathComponent("Xcode/watchOS DeviceSupport"),
            developer.appendingPathComponent("Xcode/tvOS DeviceSupport"),
            developer.appendingPathComponent("Xcode/visionOS DeviceSupport"),
            developer.appendingPathComponent("CoreSimulator/Caches"),
        ]
    }
}

/// Archives hold the shipped build and its debug symbols. Xcode cannot rebuild them, so they are
/// listed for review and never selected.
public struct XcodeArchivesKnowledgeBase: JunkKnowledgeBase {
    public let scanRoots: [URL]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        scanRoots = [home.appendingPathComponent("Library/Developer/Xcode/Archives")]
    }
}

/// Safe-to-rebuild developer package and build toolchain caches outside `~/Library/Caches`
/// and outside AI model caches (`~/.ollama`, `~/.lmstudio`, `~/.cache/huggingface`).
public struct DeveloperToolchainsKnowledgeBase: Sendable {
    public struct Target: Sendable {
        public let name: String
        public let url: URL

        public init(name: String, url: URL) {
            self.name = name
            self.url = url
        }
    }

    public let targets: [Target]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        targets = [
            Target(name: "npm Package Cache", url: home.appendingPathComponent(".npm/_cacache")),
            Target(name: "pnpm Content Store", url: home.appendingPathComponent("Library/pnpm/store")),
            Target(name: "Bun Install Cache", url: home.appendingPathComponent(".bun/install/cache")),
            Target(name: "Yarn Berry Cache", url: home.appendingPathComponent(".yarn/berry/cache")),
            Target(name: "Cargo Registry Cache", url: home.appendingPathComponent(".cargo/registry/cache")),
            Target(name: "Gradle Build Cache", url: home.appendingPathComponent(".gradle/caches")),
            Target(name: "Python uv Cache", url: home.appendingPathComponent(".cache/uv")),
            Target(name: "Python pip Cache", url: home.appendingPathComponent(".cache/pip")),
            Target(name: "Go Build Cache", url: home.appendingPathComponent(".cache/go-build")),
            Target(name: "SwiftPM Cache", url: home.appendingPathComponent(".swiftpm/cache")),
        ]
    }
}

public struct TrashBinsKnowledgeBase: JunkKnowledgeBase {
    public let scanRoots: [URL]

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        volumesRoot: URL = URL(fileURLWithPath: "/Volumes"),
        userID: uid_t = getuid()
    ) {
        var roots = [home.appendingPathComponent(".Trash")]
        let fm = FileManager.default
        if let volumes = try? fm.contentsOfDirectory(
            at: volumesRoot, includingPropertiesForKeys: [.isSymbolicLinkKey]
        ) {
            // The startup disk appears here as a symlink to `/`. Other disks keep one Trash per user.
            for volume in volumes
            where (try? volume.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true {
                roots.append(volume.appendingPathComponent(".Trashes/\(userID)"))
            }
        }
        scanRoots = roots
    }
}
