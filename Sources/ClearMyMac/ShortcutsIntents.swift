import AppIntents
import AppKit
import Foundation
import JunkScanning
import ScanningCore

// MARK: - Shortcuts & App Intents
//
// Every action here is read-only or navigational. None of them moves, trashes
// or deletes anything: removal always needs the in-app review and explicit
// confirmation (CLAUDE.md safety rules 1 and 2). They run fully offline.

/// The ClearMyMac tools a Shortcut can open.
enum ClearMyMacTool: String, AppEnum {
    case smartCare
    case aiTools
    case applications
    case spaceLens
    case myClutter
    case cloudCleanup
    case performance
    case protection

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "ClearMyMac Tool")

    static let caseDisplayRepresentations: [ClearMyMacTool: DisplayRepresentation] = [
        .smartCare: DisplayRepresentation(title: "Smart Care", image: .init(systemName: "sparkles")),
        .aiTools: DisplayRepresentation(title: "AI Tools", image: .init(systemName: "brain.head.profile")),
        .applications: DisplayRepresentation(title: "Applications", image: .init(systemName: "shippingbox")),
        .spaceLens: DisplayRepresentation(title: "Space Lens", image: .init(systemName: "circle.hexagongrid.circle")),
        .myClutter: DisplayRepresentation(title: "My Clutter", image: .init(systemName: "folder.badge.gearshape")),
        .cloudCleanup: DisplayRepresentation(title: "Cloud Cleanup", image: .init(systemName: "cloud")),
        .performance: DisplayRepresentation(title: "Performance", image: .init(systemName: "speedometer")),
        .protection: DisplayRepresentation(title: "Protection", image: .init(systemName: "shield.lefthalf.filled")),
    ]

    var section: Section {
        switch self {
        case .smartCare: return .smartCare
        case .aiTools: return .aiTools
        case .applications: return .applications
        case .spaceLens: return .spaceLens
        case .myClutter: return .myClutter
        case .cloudCleanup: return .cloudCleanup
        case .performance: return .performance
        case .protection: return .protection
        }
    }
}

/// Opens ClearMyMac on a chosen tool. Nothing is scanned or removed.
struct OpenClearMyMacToolIntent: AppIntent {
    static let title: LocalizedStringResource = "Open ClearMyMac Tool"
    static let description = IntentDescription(
        "Opens ClearMyMac on the tool you choose. Nothing is scanned or removed until you review and confirm it in the app."
    )
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Tool", default: .smartCare)
    var tool: ClearMyMacTool

    init() {}

    init(tool: ClearMyMacTool) {
        self.tool = tool
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$tool) in ClearMyMac")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.section = tool.section
        NSApp.activate()
        return .result()
    }
}

/// Runs the Smart Care scan read-only and returns the bytes that could be freed.
struct PreviewReclaimableSpaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Preview Reclaimable Space"
    static let description = IntentDescription(
        "Runs a read-only Smart Care scan and returns how many bytes ClearMyMac would select by default. Nothing is moved or deleted."
    )
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let scanned = try await SmartScanTaskFactory().makeSmartScanTask().run(sink: ProgressSink { _, _ in })
        let kept = await MainActor.run {
            scanned.filter { !IgnoreStore.shared.isExcluded($0.path) }
        }
        let bytes = kept.filter(\.isSelected).map(\.bytes).reduce(0, +)
        let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        let message = await MainActor.run {
            AppLocalizer.shared.tr("ClearMyMac can free \(size). Open Smart Care to review it before anything is removed.")
        }
        return .result(value: Int(bytes), dialog: IntentDialog(stringLiteral: message))
    }
}

/// Returns the free space on the startup disk, as macOS reports it to apps.
struct GetFreeDiskSpaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Free Disk Space"
    static let description = IntentDescription(
        "Returns the space available on your startup disk for important files, in bytes."
    )
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        let free = values.volumeAvailableCapacityForImportantUsage ?? 0
        let size = ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
        let message = await MainActor.run {
            AppLocalizer.shared.tr("\(size) free on your Mac.")
        }
        return .result(value: Int(free), dialog: IntentDialog(stringLiteral: message))
    }
}

/// Registers ClearMyMac actions with Shortcuts, Spotlight and Siri.
struct ClearMyMacShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PreviewReclaimableSpaceIntent(),
            phrases: [
                "Preview junk with \(.applicationName)",
                "How much space can \(.applicationName) free",
            ],
            shortTitle: "Preview Reclaimable Space",
            systemImageName: "sparkles"
        )
        AppShortcut(
            intent: GetFreeDiskSpaceIntent(),
            phrases: [
                "Check free space with \(.applicationName)",
            ],
            shortTitle: "Free Disk Space",
            systemImageName: "internaldrive"
        )
        AppShortcut(
            intent: OpenClearMyMacToolIntent(),
            phrases: [
                "Open \(\.$tool) in \(.applicationName)",
                "Open \(.applicationName)",
            ],
            shortTitle: "Open Tool",
            systemImageName: "macwindow"
        )
    }
}
