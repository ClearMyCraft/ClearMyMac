import XCTest
import ScanningCore
import CleaningCore
@testable import UninstallerScanning

final class LeftoverLocatorTests: XCTestCase {
    private func makeLibraryFixture() throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("uninst-\(UUID().uuidString)")
        let preferences = root.appendingPathComponent("Preferences")
        let caches = root.appendingPathComponent("Caches")
        let support = root.appendingPathComponent("Application Support")
        let containers = root.appendingPathComponent("Containers")
        for dir in [preferences, caches, support, containers] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        // Related to installed app: com.example.editor
        try Data(repeating: 1, count: 400).write(to: preferences.appendingPathComponent("com.example.editor.plist"))
        try fm.createDirectory(at: caches.appendingPathComponent("com.example.editor"), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 4096).write(to: caches.appendingPathComponent("com.example.editor/cache.bin"))
        try Data(repeating: 1, count: 150).write(to: support.appendingPathComponent("Editor Support"))

        // Orphans: app is not installed
        try Data(repeating: 1, count: 250).write(to: preferences.appendingPathComponent("org.dead.app.plist"))
        try fm.createDirectory(at: containers.appendingPathComponent("com.zombie.toolkit"), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 4096).write(to: containers.appendingPathComponent("com.zombie.toolkit/tmp.bin"))

        // Apple and dot-files must never be picked up
        try Data(repeating: 1, count: 40).write(to: preferences.appendingPathComponent("com.apple.finder.plist"))

        return root
    }

    private func makeApp(bundleID: String?, name: String, bytes: Int64) -> InstalledApplication {
        InstalledApplication(
            url: URL(fileURLWithPath: "/Applications/\(name).app"),
            name: name, bundleID: bundleID, version: "1.0",
            bytes: bytes, isSystem: false, lastOpened: nil
        )
    }

    func testRelatedFilesGroupsByKindAndMatchesBundleIDOrName() async throws {
        let root = try makeLibraryFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let app = makeApp(bundleID: "com.example.editor", name: "Editor", bytes: 10_000)
        let locator = LeftoverLocator()
        let sink = ProgressSink { _, _ in }
        let groups = await locator.relatedFiles(for: app, libraryRoot: root, sink: sink)

        let kinds = groups.map(\.kind)
        XCTAssertTrue(kinds.contains(.preferences))
        XCTAssertTrue(kinds.contains(.caches))
        XCTAssertTrue(kinds.contains(.appSupport))
        XCTAssertFalse(kinds.contains(.containers))

        let preferenceFiles = groups.first { $0.kind == .preferences }?.items ?? []
        XCTAssertEqual(preferenceFiles.map(\.url.lastPathComponent), ["com.example.editor.plist"])

        let cacheBytes = groups.first { $0.kind == .caches }?.totalBytes ?? 0
        XCTAssertEqual(cacheBytes, 4096)

        // Apple plist must not be matched by the "editor"/bundleID needles
        XCTAssertFalse(
            groups.contains { group in
                group.items.contains { $0.url.lastPathComponent == "com.apple.finder.plist" }
            }
        )
    }

    func testLocateLeftoversFindsOrphansOnly() async throws {
        let root = try makeLibraryFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let installed = Set([
            "com.example.editor",
            "com.apple.finder",
        ])
        let locator = LeftoverLocator()
        let sink = ProgressSink { _, _ in }
        let leftovers = await locator.locateLeftovers(installedBundleIDs: installed, libraryRoot: root, sink: sink)

        let names = leftovers.map(\.name).sorted()
        XCTAssertEqual(names, ["com.zombie.toolkit", "org.dead.app.plist"])
        XCTAssertTrue(leftovers.contains { $0.bundleID == "com.zombie.toolkit" && $0.bytes == 4096 })
        XCTAssertTrue(leftovers.contains { $0.bundleID == "org.dead.app" })
    }

    func testOrphanBundleIDParsesDotFilesAndSkipsApple() {
        XCTAssertEqual(LeftoverLocator.orphanBundleID(of: "org.dead.app.plist"), "org.dead.app")
        XCTAssertEqual(LeftoverLocator.orphanBundleID(of: "com.zombie.toolkit"), "com.zombie.toolkit")
        XCTAssertEqual(LeftoverLocator.orphanBundleID(of: "group.group.dead.share.partner"), "group.group.dead.share.partner")
        XCTAssertNil(LeftoverLocator.orphanBundleID(of: "com.apple.finder.plist"))
        XCTAssertNil(LeftoverLocator.orphanBundleID(of: "PlainFileWithoutDots.plist"))
    }

    func testInstalledAppDataIsNeverALeftover() {
        let installed: Set<String> = ["net.whatsapp.WhatsApp", "ru.keepcoder.Telegram", "com.microsoft.VSCode", "com.docker.docker"]
        // Shared group containers, Team ID prefixes, update caches and sibling helpers of installed apps.
        for name in ["group.net.whatsapp.WhatsApp.shared", "6N38VWS5BX.ru.keepcoder.Telegram",
                     "com.microsoft.VSCode.ShipIt", "com.docker.install"] {
            let id = LeftoverLocator.orphanBundleID(of: name)
            XCTAssertNotNil(id, name)
            XCTAssertTrue(LeftoverLocator.belongsToInstalledApp(id!, installed: installed), name)
        }
        // A truly removed app is still reported.
        XCTAssertFalse(LeftoverLocator.belongsToInstalledApp("org.zz-removed-vendor.tool", installed: installed))
    }

    func testOrphanBundleIDRejectsNonBundleNamesAndAppleGroups() {
        XCTAssertNil(LeftoverLocator.orphanBundleID(of: "Claude-api.local-3p"))
        XCTAssertNil(LeftoverLocator.orphanBundleID(of: "Claude-jane.doe"))
        XCTAssertNil(LeftoverLocator.orphanBundleID(of: "group.com.apple.notes"))
        XCTAssertNil(LeftoverLocator.orphanBundleID(of: "group.com.apple.coreservices.useractivityd"))
        XCTAssertNil(LeftoverLocator.orphanBundleID(of: "243LU875E5.groups.com.apple.podcasts"))
        XCTAssertNil(LeftoverLocator.orphanBundleID(of: "group.is.workflow.shortcuts"))
        XCTAssertTrue(LeftoverLocator.belongsToInstalledApp("UBF8T346G9.group.com.microsoft.shared", installed: ["com.microsoft.Word"]))
    }

    func testBundleIDMustMatchWholeParts() {
        let needles = LeftoverLocator.needles(for: makeApp(bundleID: "com.microsoft.VSCode", name: "Code", bytes: 1))
        for name in ["com.microsoft.VSCode", "com.microsoft.VSCode.plist", "com.microsoft.VSCode.ShipIt",
                     "group.com.microsoft.VSCode", "UBF8T346G9.com.microsoft.VSCode.savedState"] {
            XCTAssertTrue(LeftoverLocator.matches(name, needles: needles), name)
        }
        for name in ["com.microsoft.VSCodeInsiders", "com.microsoft.VSCodeInsiders.plist", "xcom.microsoft.VSCode"] {
            XCTAssertFalse(LeftoverLocator.matches(name, needles: needles), name)
        }
    }

    func testFilesOfASiblingAppAreLeftAlone() async throws {
        let fm = FileManager.default
        let library = fm.temporaryDirectory.appendingPathComponent("sibling-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: library) }
        for path in ["Preferences/com.example.browser.plist", "Preferences/com.example.browser.canary.plist",
                     "Application Support/Example Browser/data", "Application Support/Example Browser Canary/data"] {
            let url = library.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 1, count: 4_096).write(to: url)
        }
        let stable = makeApp(bundleID: "com.example.browser", name: "Example Browser", bytes: 1)
        let canary = makeApp(bundleID: "com.example.browser.canary", name: "Example Browser Canary", bytes: 1)

        func names(for app: InstalledApplication) async -> Set<String> {
            let groups = await LeftoverLocator().relatedFiles(for: app, otherApps: [stable, canary], libraryRoot: library)
            return Set(groups.flatMap { $0.items.map(\.url.lastPathComponent) })
        }
        let stableNames = await names(for: stable)
        let canaryNames = await names(for: canary)
        XCTAssertEqual(stableNames, ["com.example.browser.plist", "Example Browser"])
        XCTAssertEqual(canaryNames, ["com.example.browser.canary.plist", "Example Browser Canary"])
    }

    func testPlannerKeepsOnlySelectedGroups() {
        let app = makeApp(bundleID: nil, name: "Editor", bytes: 100)
        let plan = UninstallPlan(
            app: app,
            groups: [
                AppFileGroup(kind: .caches, items: [AppFile(url: URL(fileURLWithPath: "/c"), bytes: 5, isBundle: false)]),
                AppFileGroup(kind: .appSupport, items: [
                    AppFile(url: URL(fileURLWithPath: "/a"), bytes: 7, isBundle: false),
                    AppFile(url: URL(fileURLWithPath: "/b"), bytes: 3, isBundle: false),
                ]),
            ]
        )

        var targets = [RemovalTarget(url: plan.app.url, bytes: plan.app.bytes)]
        for group in plan.groups where ["Application Support"].contains(group.kind.rawValue) {
            for item in group.items {
                targets.append(RemovalTarget(url: item.url, bytes: item.bytes))
            }
        }
        XCTAssertEqual(targets.count, 3)
        XCTAssertEqual(targets.map(\.bytes).reduce(0, +), 110)

        let allTargets = [RemovalTarget(url: plan.app.url, bytes: plan.app.bytes)]
            + plan.groups.flatMap { group in group.items.map { RemovalTarget(url: $0.url, bytes: $0.bytes) } }
        XCTAssertEqual(allTargets.count, 4)
        XCTAssertEqual(allTargets.map(\.bytes).reduce(0, +), 115)
    }

    func testKnownFootprintsAddVersionedFoldersAndKeepUserDataUnselected() async throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("footprint-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: home) }
        let library = home.appendingPathComponent("Library")
        func write(_ rel: String, _ bytes: Int = 2_048) throws {
            let url = home.appendingPathComponent(rel)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 7, count: bytes).write(to: url)
        }

        // PyCharm Professional must not claim the Community Edition's folders
        try write("Library/Caches/JetBrains/PyCharm2025.1/index.bin", 8_192)
        try write("Library/Caches/JetBrains/PyCharmCE2025.1/index.bin", 8_192)
        try write("Library/Logs/JetBrains/PyCharm2025.1/idea.log")
        try write("Library/Application Support/JetBrains/PyCharm2025.1/options/ide.xml")
        try write("Library/Application Support/JetBrains/WebStorm2025.1/options/ide.xml")

        let pycharm = InstalledApplication(
            url: URL(fileURLWithPath: "/Applications/PyCharm.app"), name: "PyCharm",
            bundleID: "com.jetbrains.pycharm", version: "2025.1", bytes: 1, isSystem: false, lastOpened: nil
        )
        let groups = await LeftoverLocator().relatedFiles(for: pycharm, libraryRoot: library, homeRoot: home)
        let paths = groups.flatMap { $0.items.map(\.url.path) }
        XCTAssertTrue(paths.contains { $0.hasSuffix("Caches/JetBrains/PyCharm2025.1") })
        XCTAssertTrue(paths.contains { $0.hasSuffix("Logs/JetBrains/PyCharm2025.1") })
        XCTAssertFalse(paths.contains { $0.contains("PyCharmCE") || $0.contains("WebStorm") })

        let userData = try XCTUnwrap(groups.first { $0.kind == .userData })
        XCTAssertEqual(userData.items.map(\.url.lastPathComponent), ["PyCharm2025.1"])
        XCTAssertFalse(AppFileKind.userData.isSelectedByDefault)
        XCTAssertTrue(AppFileKind.caches.isSelectedByDefault)
    }

    func testFootprintReclassifiesNameMatchedVMLibraryAsUserData() async throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("footprint-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: home) }
        let container = home.appendingPathComponent("Library/Containers/com.utmapp.UTM/Data/Documents/Linux.utm")
        try fm.createDirectory(at: container, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 16_384).write(to: container.appendingPathComponent("disk.qcow2"))

        let utm = InstalledApplication(
            url: URL(fileURLWithPath: "/Applications/UTM.app"), name: "UTM",
            bundleID: "com.utmapp.UTM", version: "4.6", bytes: 1, isSystem: false, lastOpened: nil
        )
        let groups = await LeftoverLocator().relatedFiles(
            for: utm, libraryRoot: home.appendingPathComponent("Library"), homeRoot: home
        )
        XCTAssertNil(groups.first { $0.kind == .containers }, "VM library must not stay in a default-selected group")
        let userData = try XCTUnwrap(groups.first { $0.kind == .userData })
        XCTAssertEqual(userData.items.first?.url.lastPathComponent, "com.utmapp.UTM")
    }
}
