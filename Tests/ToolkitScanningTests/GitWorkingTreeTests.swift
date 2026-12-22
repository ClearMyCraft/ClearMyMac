import XCTest
@testable import ToolkitScanning

final class GitWorkingTreeTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("gittree-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func git(_ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", root.path, "-c", "user.name=T", "-c", "user.email=t@example.com"] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, arguments.joined(separator: " "))
    }

    private func write(_ path: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url)
    }

    func testFolderOutsideAnyRepositoryIsClean() {
        XCTAssertFalse(GitWorkingTree.mayHaveUncommittedChanges(in: root))
    }

    func testChangesAreFoundFromAFolderDeepInsideTheRepository() throws {
        try git("init")
        try write("apps/web/client/package/package.json")
        try git("add", ".")
        try git("commit", "-m", "first")
        let deep = root.appendingPathComponent("apps/web/client/package")
        XCTAssertFalse(GitWorkingTree.mayHaveUncommittedChanges(in: deep))
        try write("apps/web/client/package/draft.txt")
        XCTAssertTrue(GitWorkingTree.mayHaveUncommittedChanges(in: deep))
    }

    func testEveryFailureCountsAsChanges() throws {
        // A `.git` that Git cannot read.
        try write(".git")
        XCTAssertTrue(GitWorkingTree.mayHaveUncommittedChanges(in: root))
        XCTAssertTrue(GitWorkingTree.mayHaveUncommittedChanges(in: root, git: root.appendingPathComponent("no-git")))
        XCTAssertTrue(GitWorkingTree.mayHaveUncommittedChanges(in: root, git: URL(fileURLWithPath: "/usr/bin/false")))
    }

    func testAGitThatNeverAnswersCountsAsChanges() throws {
        try write(".git")
        let slow = root.appendingPathComponent("slow-git")
        try Data("#!/bin/sh\nexec sleep 30\n".utf8).write(to: slow)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: slow.path)
        let start = Date()
        XCTAssertTrue(GitWorkingTree.mayHaveUncommittedChanges(in: root, git: slow, timeout: 0.3))
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testALongListOfChangesDoesNotHang() throws {
        try git("init")
        for index in 0..<1_500 { try write("untracked-file-with-a-rather-long-name-\(index).txt") }
        XCTAssertTrue(GitWorkingTree.mayHaveUncommittedChanges(in: root))
    }
}
