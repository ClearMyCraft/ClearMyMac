import XCTest
import ScanningCore
@testable import JunkScanning

final class SmartCareDefaultsTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("smartcare-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    private func write(_ path: String) throws {
        let url = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 4_096).write(to: url)
    }

    private func scan() async throws -> [ScannedItem] {
        var items: [ScannedItem] = []
        for task in SmartScanTaskFactory(home: home).folderTasks() {
            items += try await task.run(sink: ProgressSink { _, _ in })
        }
        return items.filter { $0.path.path.hasPrefix(home.path) }
    }

    func testOnlyRebuildableItemsAreSelected() async throws {
        try write("Library/Caches/com.example.tool/blob")
        try write("Library/Caches/com.apple.example/state")
        try write("Library/Logs/Tool/today.log")
        try write("Library/Developer/Xcode/DerivedData/App-abc/build.db")
        try write("Library/Developer/Xcode/Archives/2026-12-01/App.xcarchive/Info.plist")
        try write(".Trash/holiday.mov")

        let items = try await scan()
        XCTAssertEqual(Set(items.filter(\.isSelected).map(\.name)), ["com.example.tool", "Tool", "App-abc"])
        XCTAssertEqual(Set(items.filter { !$0.isSelected }.map(\.name)), ["com.apple.example", "2026-12-01", "holiday.mov"])
    }

    func testOpenedMailAttachmentsAreNotSelected() async throws {
        try write("Library/Containers/com.apple.mail/Data/Library/Mail Downloads/A1/contract-edited.docx")
        let items = try await SystemDataScanTask(home: home).run(sink: ProgressSink { _, _ in })
        XCTAssertEqual(items.map(\.name), ["Mail Downloaded Attachments"])
        XCTAssertFalse(items.contains(where: \.isSelected))
    }

    func testTrashIsListedItemByItem() async throws {
        try write(".Trash/one.dmg")
        try write(".Trash/two/file.bin")
        let trash = try await scan().filter { $0.category == .trashBins }
        XCTAssertEqual(Set(trash.map(\.name)), ["one.dmg", "two"])
        XCTAssertFalse(trash.contains { $0.path.lastPathComponent == ".Trash" })
    }

    func testOtherDisksUseThisPersonsTrashOnly() throws {
        let volumes = home.appendingPathComponent("Volumes")
        try FileManager.default.createDirectory(at: volumes.appendingPathComponent("Backup"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: volumes.appendingPathComponent("Macintosh HD"), withDestinationURL: URL(fileURLWithPath: "/")
        )
        let roots = TrashBinsKnowledgeBase(home: home, volumesRoot: volumes, userID: 501).scanRoots.map(\.path)
        XCTAssertEqual(roots.count, 2)
        XCTAssertTrue(roots[0].hasSuffix("/.Trash"))
        XCTAssertTrue(roots[1].hasSuffix("/Volumes/Backup/.Trashes/501"), roots[1])
    }
}
