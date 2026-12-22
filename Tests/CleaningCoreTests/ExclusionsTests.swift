import XCTest
import ScanningCore
@testable import CleaningCore

final class ExclusionsTests: XCTestCase {
    func testProtectsTheItemWhatIsInsideItAndWhatHoldsIt() {
        let exclusions = Exclusions(paths: ["/Users/alex/Library/Caches/Studio/renders"])
        for path in [
            "/Users/alex/Library/Caches/Studio/renders",
            "/Users/alex/Library/Caches/Studio/renders/final.mov",
            "/Users/alex/Library/Caches/Studio",
            "/users/alex/library/caches/studio/Renders/",
        ] {
            XCTAssertTrue(exclusions.protects(path: path), path)
        }
        for path in [
            "/Users/alex/Library/Caches/Studio/renders-old",
            "/Users/alex/Library/Caches/Studio 2",
            "/Users/alex/Library/Caches/Other",
        ] {
            XCTAssertFalse(exclusions.protects(path: path), path)
        }
        XCTAssertFalse(Exclusions(paths: []).protects(path: "/Users/alex"))
    }

    func testCleaningLeavesAFolderThatHoldsAnExclusion() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("exclusions-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let keep = root.appendingPathComponent("cache/keep.bin")
        let junk = root.appendingPathComponent("junk/old.bin")
        for file in [keep, junk] {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data(count: 8).write(to: file)
        }

        let outcome = await CleaningProcessor.clean(
            [keep, junk].map { RemovalTarget(url: $0.deletingLastPathComponent(), bytes: 8) },
            remover: DirectFileRemover(),
            sink: ProgressSink { _, _ in },
            recordHistory: false,
            exclusions: Exclusions(paths: [keep.path])
        )

        XCTAssertTrue(FileManager.default.fileExists(atPath: keep.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: junk.path))
        XCTAssertEqual(outcome.freed, 8)
        XCTAssertEqual(outcome.failed.count, 1)
    }
}
