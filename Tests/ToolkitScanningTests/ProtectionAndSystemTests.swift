import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import SQLite3
import UniformTypeIdentifiers
import XCTest
@testable import JunkScanning
@testable import ScanningCore
@testable import ToolkitScanning

final class ProtectionAndSystemTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClearMyMacTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testChromiumPushParsingRiskScoringAndBackupRevocation() throws {
        let profileDir = tempDir.appendingPathComponent("Default", isDirectory: true)
        try FileManager.default.createDirectory(at: profileDir, withIntermediateDirectories: true)
        let prefsURL = profileDir.appendingPathComponent("Preferences")

        let sampleJSON: [String: Any] = [
            "profile": [
                "name": "Person 1",
                "content_settings": [
                    "exceptions": [
                        "notifications": [
                            "https://virus-security-alert.xyz:443,*": ["setting": 1],
                            "https://calendar.google.com:443,*": ["setting": 1],
                            "https://already-blocked.top:443,*": ["setting": 2],
                        ]
                    ]
                ]
            ]
        ]
        let raw = try JSONSerialization.data(withJSONObject: sampleJSON, options: [.prettyPrinted])
        try raw.write(to: prefsURL)

        let parsed = BrowserPushScanner.parseChromiumPreferences(at: prefsURL, browser: .chrome)
        XCTAssertEqual(parsed.count, 2)

        let risky = try XCTUnwrap(parsed.first { $0.displayHost == "virus-security-alert.xyz" })
        XCTAssertEqual(risky.risk, .highRisk)

        let trusted = try XCTUnwrap(parsed.first { $0.displayHost == "calendar.google.com" })
        XCTAssertEqual(trusted.risk, .standard)

        // Revoke only the risky site and verify backup + calendar.google.com remains intact
        let backupDir = tempDir.appendingPathComponent("Backups", isDirectory: true)
        let outcome = BrowserPushCleaner.revoke([risky], backupRoot: backupDir)
        XCTAssertEqual(outcome.revokedCount, 1)
        XCTAssertEqual(outcome.failedCount, 0)

        let backupFiles = try FileManager.default.contentsOfDirectory(atPath: backupDir.path)
        XCTAssertEqual(backupFiles.count, 1)

        let after = BrowserPushScanner.parseChromiumPreferences(at: prefsURL, browser: .chrome)
        XCTAssertEqual(after.map(\.displayHost), ["calendar.google.com"])
    }

    func testFirefoxSQLitePushPermissionsAndRevocation() throws {
        let dbURL = tempDir.appendingPathComponent("permissions.sqlite")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &db), SQLITE_OK)
        let setupSQL = """
        CREATE TABLE moz_perms (id INTEGER PRIMARY KEY, origin TEXT, type TEXT, permission INTEGER);
        INSERT INTO moz_perms (origin, type, permission) VALUES ('https://verify-human-captcha.top', 'desktop-notification', 1);
        INSERT INTO moz_perms (origin, type, permission) VALUES ('https://github.com', 'desktop-notification', 1);
        """
        XCTAssertEqual(sqlite3_exec(db, setupSQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)

        let parsed = BrowserPushScanner.parseFirefoxPermissionsDB(at: dbURL, profileName: "default-release")
        XCTAssertEqual(parsed.count, 2)
        let scam = try XCTUnwrap(parsed.first { $0.displayHost == "verify-human-captcha.top" })
        XCTAssertEqual(scam.risk, .highRisk)

        let backupDir = tempDir.appendingPathComponent("FirefoxBackups", isDirectory: true)
        let outcome = BrowserPushCleaner.revoke([scam], backupRoot: backupDir)
        XCTAssertEqual(outcome.revokedCount, 1)

        let after = BrowserPushScanner.parseFirefoxPermissionsDB(at: dbURL, profileName: "default-release")
        XCTAssertEqual(after.map(\.displayHost), ["github.com"])
    }

    func testImageEXIFAndGPSScrubbing() throws {
        let imgURL = tempDir.appendingPathComponent("geotagged.jpg")
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = ctx.makeImage() else {
            return XCTFail("Could not create test CGImage")
        }

        guard let dest = CGImageDestinationCreateWithURL(imgURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            return XCTFail("Could not create JPEG destination")
        }
        let metadata: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 37.7749,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 122.4194,
                kCGImagePropertyGPSLongitudeRef: "W",
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "TestCam",
                kCGImagePropertyTIFFModel: "Phone 16",
            ]
        ]
        CGImageDestinationAddImage(dest, cgImage, metadata as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let before = try XCTUnwrap(PrivacyScrubber.inspect(imgURL))
        XCTAssertTrue(before.detectedTags.contains("GPS Coordinates"))
        XCTAssertTrue(before.detectedTags.contains("Device Make & Model"))

        let cleanURL = try PrivacyScrubber.scrubCopy(of: imgURL)
        let after = try XCTUnwrap(PrivacyScrubber.inspect(cleanURL))
        XCTAssertFalse(after.detectedTags.contains("GPS Coordinates"))
        XCTAssertFalse(after.detectedTags.contains("Device Make & Model"))
    }

    func testClipboardTrackingURLSanitizer() {
        let dirty = "Check this out: https://example.com/article?id=42&utm_source=twitter&utm_medium=social&fbclid=IwAR9928&keep=yes"
        let res = ClipboardSanitizer.sanitize(dirty)
        XCTAssertTrue(res.didClean)
        XCTAssertEqual(res.cleaned, "Check this out: https://example.com/article?id=42&keep=yes")
        XCTAssertEqual(Set(res.strippedParameters), Set(["utm_source", "utm_medium", "fbclid"]))
    }

    func testBrokenPreferencesAndMobileSyncBackupParsing() throws {
        let badPlist = tempDir.appendingPathComponent("corrupt.plist")
        try Data("not-a-valid-plist-<<>>".utf8).write(to: badPlist)
        XCTAssertNotNil(BrokenPreferencesScanTask.inspectPreferenceFile(at: badPlist))

        let goodPlist = tempDir.appendingPathComponent("valid.plist")
        let validData = try PropertyListSerialization.data(fromPropertyList: ["ok": true], format: .xml, options: 0)
        try validData.write(to: goodPlist)
        XCTAssertNil(BrokenPreferencesScanTask.inspectPreferenceFile(at: goodPlist))

        let backupDir = tempDir.appendingPathComponent("00008110-ABCD", isDirectory: true)
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "Device Name": "Jane's iPhone",
            "Product Version": "18.2",
        ]
        let infoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try infoData.write(to: backupDir.appendingPathComponent("Info.plist"))

        let desc = SystemDataScanTask.describeMobileSyncBackup(at: backupDir)
        XCTAssertEqual(desc.title, "Device Backup · Jane's iPhone (iOS 18.2)")
    }

    func testTimeMachineSnapshotParsing() {
        let sample = """
        Snapshots for disk /:
        com.apple.TimeMachine.2026-12-10-081500.local
        com.apple.TimeMachine.2026-12-12-143022.local
        """
        let snaps = SystemSnapshotsScanner.parseTmutilOutput(sample)
        XCTAssertEqual(snaps.count, 2)
        XCTAssertEqual(snaps.first?.dateToken, "2026-12-12-143022")
    }
}
