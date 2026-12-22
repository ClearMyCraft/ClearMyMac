import XCTest
@testable import ToolkitScanning

final class CLIOptionsTests: XCTestCase {
    func testPreviewIsTheDefaultAndDryRunWins() throws {
        XCTAssertFalse(try CLIOptions(arguments: ["--cli"]).clean)
        XCTAssertTrue(try CLIOptions(arguments: ["--cli", "--clean"]).clean)
        XCTAssertFalse(try CLIOptions(arguments: ["--cli", "--clean", "--dry-run"]).clean)
    }

    func testRootsTakesSeveralFolders() throws {
        let folder = FileManager.default.temporaryDirectory.path
        let options = try CLIOptions(arguments: ["--cli", "--project-purge", "--roots", folder, "/", "--json"])
        XCTAssertEqual(options.roots?.count, 2)
        XCTAssertTrue(options.json)
    }

    func testMistakesAreErrors() {
        func error(_ arguments: String...) -> CLIOptions.ParseError? {
            do { _ = try CLIOptions(arguments: arguments) } catch { return error as? CLIOptions.ParseError }
            return nil
        }
        XCTAssertEqual(error("--claen"), .unknownOption("--claen"))
        XCTAssertEqual(error("--project-purge", "--roots"), .missingValue("--roots"))
        XCTAssertEqual(error("--roots", "/"), .rootsWithoutProjectPurge)
        XCTAssertEqual(error("--project-purge", "--roots", "/no/such/folder"), .folderNotFound("/no/such/folder"))
        XCTAssertEqual(error("--low-storage-gb", "ten"), .invalidNumber(option: "--low-storage-gb", value: "ten"))
    }
}
