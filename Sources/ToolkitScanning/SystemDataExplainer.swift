import Foundation
import ScanningCore

public enum SystemDataSafetyAction: String, Codable, Sendable {
    case safeViaSmartCare = "Safe in Smart Care"
    case safeViaThinSnapshots = "Safe to Thin"
    case reviewManually = "Review Manually"
    case managedByMacOS = "Managed by macOS"
}

public struct SystemDataBucketExplanation: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let symbol: String
    public let bytes: Int64
    public let plainExplanation: String
    public let recommendation: String
    public let safetyAction: SystemDataSafetyAction
    public let revealURL: URL?

    public init(
        id: String,
        title: String,
        symbol: String,
        bytes: Int64,
        plainExplanation: String,
        recommendation: String,
        safetyAction: SystemDataSafetyAction,
        revealURL: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.bytes = bytes
        self.plainExplanation = plainExplanation
        self.recommendation = recommendation
        self.safetyAction = safetyAction
        self.revealURL = revealURL
    }
}

public struct KnownStorageBugAlert: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let bytes: Int64
    public let plainExplanation: String
    public let recommendedFix: String
    public let path: URL

    public init(
        id: String,
        title: String,
        bytes: Int64,
        plainExplanation: String,
        recommendedFix: String,
        path: URL
    ) {
        self.id = id
        self.title = title
        self.bytes = bytes
        self.plainExplanation = plainExplanation
        self.recommendedFix = recommendedFix
        self.path = path
    }
}

public struct SystemDataExplainerReport: Sendable {
    public let buckets: [SystemDataBucketExplanation]
    public let knownBugs: [KnownStorageBugAlert]
    public let snapshotCount: Int

    public init(
        buckets: [SystemDataBucketExplanation],
        knownBugs: [KnownStorageBugAlert],
        snapshotCount: Int
    ) {
        self.buckets = buckets
        self.knownBugs = knownBugs
        self.snapshotCount = snapshotCount
    }

    public var totalMeasuredBytes: Int64 {
        buckets.map(\.bytes).reduce(0, +)
    }
}

/// Splits macOS's opaque grey "System Data" bar into plain-language named parts
/// and checks for known macOS runaway-cache bugs (such as 4K Aerial Wallpaper caches,
/// crash-loop DiagnosticReports, and staged Software Update packages).
public struct SystemDataExplainer: Sendable {
    public init() {}

    public func analyze(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        includeSnapshots: Bool = true
    ) -> SystemDataExplainerReport {
        let links = HardLinkRegistry()
        func size(_ url: URL) -> Int64 {
            DirectoryWalker.attributes(of: url, links: links)?.size ?? 0
        }

        let snapshots = includeSnapshots ? SystemSnapshotsScanner.listLocalSnapshots() : []
        let vms = SystemSnapshotsScanner.scanVirtualDisks(home: home)
        let vmBytes = vms.map(\.bytes).reduce(0, +)

        let cachesURL = home.appendingPathComponent("Library/Caches")
        let logsURL = home.appendingPathComponent("Library/Logs")
        let xcodeURL = home.appendingPathComponent("Library/Developer")
        let backupsURL = home.appendingPathComponent("Library/Application Support/MobileSync/Backup")
        let appSupportURL = home.appendingPathComponent("Library/Application Support")
        let containersURL = home.appendingPathComponent("Library/Containers")
        let messagesURL = home.appendingPathComponent("Library/Messages/Attachments")
        let mailDownloadsURL = home.appendingPathComponent("Library/Containers/com.apple.mail/Data/Library/Mail Downloads")
        let aerialURL = URL(fileURLWithPath: "/Library/Application Support/com.apple.idleassetsd/Customer")
        let updatesURL = URL(fileURLWithPath: "/Library/Updates")

        var buckets: [SystemDataBucketExplanation] = [
            SystemDataBucketExplanation(
                id: "caches-logs",
                title: "Application Caches & Diagnostic Logs",
                symbol: "trash.circle.fill",
                bytes: size(cachesURL) + size(logsURL),
                plainExplanation: "Temporary thumbnails, web caches, and diagnostic logs stored in ~/Library/Caches and ~/Library/Logs. macOS counts all of ~/Library inside System Data.",
                recommendation: "Safe to clean via Smart Care — apps rebuild active caches automatically.",
                safetyAction: .safeViaSmartCare,
                revealURL: cachesURL
            ),
            SystemDataBucketExplanation(
                id: "developer",
                title: "Xcode, Simulators & Device Symbols",
                symbol: "hammer.fill",
                bytes: size(xcodeURL),
                plainExplanation: "DerivedData, iOS/watchOS simulator runtimes, and device debug symbols in ~/Library/Developer — often the #1 hidden culprit behind 50–200 GB System Data on developer Macs.",
                recommendation: "Safe to clean DerivedData & old DeviceSupport in Smart Care.",
                safetyAction: .safeViaSmartCare,
                revealURL: xcodeURL
            ),
            SystemDataBucketExplanation(
                id: "vms",
                title: "Container & Virtual Machine Disks",
                symbol: "cube.transparent.fill",
                bytes: vmBytes,
                plainExplanation: "Sparse Linux & VM disk images (such as Docker.raw, OrbStack, UTM, or Parallels) grow inside ~/Library/Containers and appear as System Data.",
                recommendation: "Kept protected from automated deletion; prune unused images inside Docker/OrbStack.",
                safetyAction: .reviewManually,
                revealURL: vms.first?.url
            ),
            SystemDataBucketExplanation(
                id: "ios-backups",
                title: "Local iPhone & iPad Backups",
                symbol: "iphone.and.arrow.forward",
                bytes: size(backupsURL),
                plainExplanation: "Full device backups created by Finder live in ~/Library/Application Support/MobileSync/Backup under System Data.",
                recommendation: "Review in Smart Care → System Data & Backups if you already use iCloud Backup.",
                safetyAction: .reviewManually,
                revealURL: backupsURL
            ),
            SystemDataBucketExplanation(
                id: "messages-mail",
                title: "Messages & Mail Downloaded Attachments",
                symbol: "paperclip.circle.fill",
                bytes: size(messagesURL) + size(mailDownloadsURL),
                plainExplanation: "Videos, archives, and photos received in Messages or opened in Mail are cached inside ~/Library.",
                recommendation: "Look through both before you remove anything: an attachment you opened and edited may be saved only here.",
                safetyAction: .reviewManually,
                revealURL: messagesURL
            ),
            SystemDataBucketExplanation(
                id: "app-support",
                title: "App Databases & Sandboxed Containers",
                symbol: "folder.fill.badge.gearshape",
                bytes: max(0, size(appSupportURL) - size(backupsURL)) + max(0, size(containersURL) - vmBytes - size(mailDownloadsURL)),
                plainExplanation: "App settings, offline databases, AI model weights, and leftover folders from uninstalled apps in ~/Library/Application Support & Containers.",
                recommendation: "Use Applications → Leftovers and AI Tools to remove orphaned data safely.",
                safetyAction: .reviewManually,
                revealURL: appSupportURL
            ),
            SystemDataBucketExplanation(
                id: "snapshots",
                title: "Local Time Machine APFS Snapshots (\(snapshots.count))",
                symbol: "clock.arrow.2.circlepath",
                bytes: 0,
                plainExplanation: "macOS keeps hourly APFS point-in-time snapshots on your internal SSD even when your backup drive isn't plugged in, preventing deleted files from freeing disk blocks immediately.",
                recommendation: snapshots.isEmpty
                    ? "No local APFS snapshots are currently holding space."
                    : "Thin older snapshots safely in Performance → Snapshots & VMs.",
                safetyAction: .safeViaThinSnapshots,
                revealURL: nil
            ),
        ]

        let aerialBytes = size(aerialURL)
        if aerialBytes > 0 {
            buckets.append(SystemDataBucketExplanation(
                id: "aerials",
                title: "4K Aerial Wallpapers & Screen Savers",
                symbol: "sparkles.tv.fill",
                bytes: aerialBytes,
                plainExplanation: "macOS downloads 4K live wallpaper videos into /Library/Application Support/com.apple.idleassetsd/Customer and counts them as System Data.",
                recommendation: "Managed by macOS idleassetsd; switch to a static wallpaper if disk space is tight.",
                safetyAction: .managedByMacOS,
                revealURL: aerialURL
            ))
        }

        buckets.sort { $0.bytes > $1.bytes }

        let knownBugs = Self.detectKnownStorageBugs(
            home: home,
            aerialURL: aerialURL,
            aerialBytes: aerialBytes,
            updatesURL: updatesURL,
            updatesBytes: size(updatesURL),
            links: links
        )

        return SystemDataExplainerReport(
            buckets: buckets,
            knownBugs: knownBugs,
            snapshotCount: snapshots.count
        )
    }

    public static func detectKnownStorageBugs(
        home: URL,
        aerialURL: URL,
        aerialBytes: Int64,
        updatesURL: URL,
        updatesBytes: Int64,
        links: HardLinkRegistry = HardLinkRegistry()
    ) -> [KnownStorageBugAlert] {
        var alerts: [KnownStorageBugAlert] = []

        // 1. macOS 14/15 Aerial Wallpaper 4K Video Cache Accumulation (> 5 GB)
        if aerialBytes >= 5 * 1_024 * 1_024 * 1_024 {
            alerts.append(KnownStorageBugAlert(
                id: "macos-aerial-cache",
                title: "4K Aerial Wallpaper Video Cache Bloat",
                bytes: aerialBytes,
                plainExplanation: "macOS idleassetsd has cached multiple gigabytes of 4K aerial screen-saver videos under System Data.",
                recommendedFix: "Switch to a non-video wallpaper in System Settings → Wallpaper if you need this SSD space back permanently.",
                path: aerialURL
            ))
        }

        // 2. Staged macOS Software Update Packages (> 1.5 GB)
        if updatesBytes >= 1_500 * 1_024 * 1_024 {
            alerts.append(KnownStorageBugAlert(
                id: "macos-staged-update",
                title: "Pending macOS Update Package Staged on Disk",
                bytes: updatesBytes,
                plainExplanation: "A downloaded macOS Software Update installer is sitting in /Library/Updates.",
                recommendedFix: "Open System Settings → General → Software Update and install the pending update — macOS purges the installer automatically afterward.",
                path: updatesURL
            ))
        }

        // 3. Crash-loop DiagnosticReports or CoreSymbolication Bloat (> 2 GB)
        let diagURL = home.appendingPathComponent("Library/Logs/DiagnosticReports")
        let diagBytes = DirectoryWalker.attributes(of: diagURL, links: links)?.size ?? 0
        if diagBytes >= 2 * 1_024 * 1_024 * 1_024 {
            alerts.append(KnownStorageBugAlert(
                id: "crash-loop-logs",
                title: "Runaway Crash Report Log Accumulation",
                bytes: diagBytes,
                plainExplanation: "A background process appears to be crash-looping and writing gigabytes of crash dumps into DiagnosticReports.",
                recommendedFix: "Clean Logs in Smart Care and check Performance → Startup Items for orphaned LaunchAgents.",
                path: diagURL
            ))
        }

        // 4. iCloud CloudDocs bird Session DB Bloat (> 4 GB)
        let birdDB = home.appendingPathComponent("Library/Application Support/CloudDocs/session/db")
        let birdBytes = DirectoryWalker.attributes(of: birdDB, links: links)?.size ?? 0
        if birdBytes >= 4 * 1_024 * 1_024 * 1_024 {
            alerts.append(KnownStorageBugAlert(
                id: "clouddocs-session-bloat",
                title: "iCloud Drive Sync Metadata Bloat",
                bytes: birdBytes,
                plainExplanation: "iCloud's background sync daemon (bird) has accumulated an oversized local session database.",
                recommendedFix: "Do NOT delete session/db manually while syncing — let iCloud finish syncing or toggle Optimize Mac Storage in System Settings → Apple Account → iCloud.",
                path: birdDB
            ))
        }

        return alerts
    }
}
