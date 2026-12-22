import XCTest
import ScanningCore
@testable import CleaningCore

final class ProtectedPathsTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/jane", isDirectory: true)
    private var paths: ProtectedPaths { ProtectedPaths(home: home) }

    private func isProtected(_ path: String) -> Bool {
        let url = path.hasPrefix("~/")
            ? home.appendingPathComponent(String(path.dropFirst(2)))
            : URL(fileURLWithPath: path)
        return paths.isProtected(url)
    }

    func testSystemAndCredentialPathsAreProtected() {
        for path in [
            "/", "/System/Library/Fonts", "/usr/bin/git", "/bin/ls", "/private/etc/hosts", "/var/db/receipts",
            "/private/var/log/system.log", "/Library", "/Library/Keychains/System.keychain", "/Library/LaunchDaemons",
            "/Applications", "/Users", "/Users/jane", "/Users/sam", "/Volumes/Backup",
            "~/Library/Keychains/login.keychain-db", "~/.ssh/id_ed25519", "~/.gnupg", "~/.aws/credentials", "~/.kube/config",
            "~/Library/Application Support/Google/Chrome/Default/Login Data",
            "~/Pictures/Photos Library.photoslibrary/originals/0/a.heic",
        ] {
            XCTAssertTrue(isProtected(path), path)
        }
    }

    func testSharedFoldersAreProtectedButTheirContentsAreNot() {
        for folder in ["~/Documents", "~/Desktop", "~/Downloads", "~/Library", "~/Library/Caches", "~/Library/Containers", "~/.Trash", "/usr/local"] {
            XCTAssertTrue(isProtected(folder), folder)
            XCTAssertFalse(isProtected(folder + "/com.example.tool"), folder)
        }
    }

    func testOrdinaryTargetsStayRemovable() {
        for path in [
            "/Applications/Editor.app", "/Library/LaunchDaemons/com.example.helper.plist", "/opt/homebrew/Cellar/old",
            "~/Library/Caches/com.spotify.client", "~/Library/Developer/Xcode/DerivedData", "~/Projects/web/node_modules",
            "/Volumes/Backup/.Trashes/501/old.dmg", "/private/var/folders/ab/T/scratch",
        ] {
            XCTAssertFalse(isProtected(path), path)
        }
    }

    func testSpellingTricksDoNotGetAround() throws {
        XCTAssertTrue(isProtected("~/Library/Caches/../Keychains/login.keychain-db"))
        XCTAssertTrue(isProtected("~/LIBRARY/KEYCHAINS/login.keychain-db"))

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("protected-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let ssh = root.appendingPathComponent(".ssh")
        try fm.createDirectory(at: ssh, withIntermediateDirectories: true)
        let link = root.appendingPathComponent("shortcut")
        try fm.createSymbolicLink(at: link, withDestinationURL: ssh)
        let policy = ProtectedPaths(home: root)
        XCTAssertTrue(policy.isProtected(link.appendingPathComponent("id_ed25519")))
        XCTAssertFalse(policy.isProtected(link), "removing a link leaves its target alone")
    }

    func testCleaningRefusesProtectedTargetsAndReportsThem() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("protected-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let key = root.appendingPathComponent(".ssh/id_ed25519")
        let cache = root.appendingPathComponent("Library/Caches/com.example.tool")
        for file in [key, cache] {
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: file)
        }

        let outcome = await CleaningProcessor.clean(
            [RemovalTarget(url: key, bytes: 1), RemovalTarget(url: cache, bytes: 1)],
            remover: DirectFileRemover(),
            sink: ProgressSink { _, _ in },
            recordHistory: false,
            protectedPaths: ProtectedPaths(home: root)
        )

        XCTAssertTrue(fm.fileExists(atPath: key.path))
        XCTAssertFalse(fm.fileExists(atPath: cache.path))
        XCTAssertEqual(outcome.failed, [key.path])
        XCTAssertEqual(outcome.freed, 1)
        XCTAssertEqual(outcome.bytesInTrash, 0)
    }

    func testItemsAlreadyInTheTrashAreDeletedInsteadOfTrashedAgain() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("trash-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let old = root.appendingPathComponent(".Trash/old.dmg")
        try fm.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: old)

        XCTAssertTrue(TrashLocation.contains(old))
        XCTAssertFalse(TrashLocation.contains(root.appendingPathComponent("old.dmg")))
        let trashed = try ConfigDependentFileRemover(moveToTrash: true).remove(RemovalTarget(url: old, bytes: 1))
        XCTAssertNil(trashed)
        XCTAssertFalse(fm.fileExists(atPath: old.path))
    }
}
