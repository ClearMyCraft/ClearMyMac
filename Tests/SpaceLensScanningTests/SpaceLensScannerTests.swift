import XCTest
import ScanningCore
import SpaceLensScanning

final class SpaceLensScannerTests: XCTestCase {
    private func makeFixture() throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("lens-\(UUID().uuidString)")
        let caches = root.appendingPathComponent("Caches/com.app")
        let support = root.appendingPathComponent("Application Support/App")
        let huge = root.appendingPathComponent("Huge")
        for dir in [caches, support, huge] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try Data(repeating: 1, count: 8192).write(to: caches.appendingPathComponent("cache.bin"))
        try Data(repeating: 1, count: 12288).write(to: support.appendingPathComponent("settings.bin"))
        try Data(repeating: 1, count: 16384).write(to: huge.appendingPathComponent("big.bin"))
        let oldLog = root.appendingPathComponent("old.log")
        try Data(repeating: 1, count: 4096).write(to: oldLog)
        try fm.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -120 * 86400)],
            ofItemAtPath: oldLog.path
        )
        return root
    }

    func testScanBuildsSizedClassifiedTree() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let scanner = SpaceLensScanner(largeFileBytes: 5000, largeFolderBytes: 8000)
        let sink = ProgressSink { _, _ in }
        let tree = try await scanner.scan(root: .custom(root), sink: sink)

        XCTAssertEqual(tree.size, 40960)
        XCTAssertEqual(tree.children.map(\.name), ["Huge", "Application Support", "Caches", "old.log"])

        XCTAssertTrue(tree.children[0].tags.contains(.large))
        XCTAssertTrue(tree.children[0].tags.contains(.hot))
        XCTAssertTrue(tree.children[1].tags.contains(.config))
        XCTAssertTrue(tree.children[2].tags.contains(.churn))
        XCTAssertTrue(tree.children[3].tags.contains(.dormant))
        XCTAssertFalse(tree.children[3].tags.contains(.large))

        XCTAssertTrue(SpaceLensFilter.churn.matches(tree.children[2]))
        XCTAssertTrue(SpaceLensFilter.dormant.matches(tree.children[3]))
        XCTAssertFalse(SpaceLensFilter.config.matches(tree.children[0]))

        XCTAssertEqual(tree.children[2].children.first?.name, "com.app")
        XCTAssertEqual(tree.children[2].children.first?.children.first?.name, "cache.bin")
    }

    func testPruneRemovesSubtreeAndRecomputesSizes() async throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let scanner = SpaceLensScanner(largeFileBytes: 5000, largeFolderBytes: 8000)
        let sink = ProgressSink { _, _ in }
        let tree = try await scanner.scan(root: .custom(root), sink: sink)

        let cachesNode = tree.children.first { $0.name == "Caches" }
        let comAppPath = cachesNode?.children.first?.id

        SpaceLensTree.prune(tree, [comAppPath ?? ""])

        XCTAssertEqual(cachesNode?.size, 0)
        XCTAssertTrue(cachesNode?.children.isEmpty ?? false)
        XCTAssertEqual(tree.size, 32768)
        XCTAssertEqual(SpaceLensTree.flatten(tree)[tree.id]?.size, 32768)
    }
}
