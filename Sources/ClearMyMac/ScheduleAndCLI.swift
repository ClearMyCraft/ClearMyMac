import AppKit
import CleaningCore
import Foundation
import JunkScanning
import ScanningCore
import SwiftUI
import ToolkitScanning
import UninstallerScanning
import UserNotifications

public enum ScanScheduleFrequency: String, CaseIterable, Codable, Identifiable, Sendable {
    case off = "Off"
    case daily = "Daily"
    case weekly = "Weekly"

    public var id: String { rawValue }

    var startCalendarInterval: [String: Int]? {
        switch self {
        case .off: return nil
        case .daily: return ["Hour": 11, "Minute": 0]
        case .weekly: return ["Weekday": 1, "Hour": 11, "Minute": 0]
        }
    }
}

@MainActor
final class ScheduleManager: ObservableObject {
    static let shared = ScheduleManager()
    static let agentLabel = "com.clearmycraft.clearmymac.schedule"
    private static let frequencyKey = "scheduledScanFrequency"
    private static let lowStorageGBKey = "lowStorageThresholdGB"
    private static let lowStorageAlertEnabledKey = "lowStorageAlertEnabled"

    @Published var frequency: ScanScheduleFrequency {
        didSet {
            UserDefaults.standard.set(frequency.rawValue, forKey: Self.frequencyKey)
            syncLaunchAgent()
        }
    }

    @Published var lowStorageAlertEnabled: Bool {
        didSet {
            UserDefaults.standard.set(lowStorageAlertEnabled, forKey: Self.lowStorageAlertEnabledKey)
            syncLaunchAgent()
        }
    }

    @Published var lowStorageThresholdGB: Int {
        didSet {
            UserDefaults.standard.set(lowStorageThresholdGB, forKey: Self.lowStorageGBKey)
            syncLaunchAgent()
        }
    }

    @Published private(set) var statusMessage: String?

    init() {
        let rawFreq = UserDefaults.standard.string(forKey: Self.frequencyKey) ?? ScanScheduleFrequency.off.rawValue
        self.frequency = ScanScheduleFrequency(rawValue: rawFreq) ?? .off
        self.lowStorageAlertEnabled = UserDefaults.standard.object(forKey: Self.lowStorageAlertEnabledKey) as? Bool ?? true
        let savedGB = UserDefaults.standard.integer(forKey: Self.lowStorageGBKey)
        self.lowStorageThresholdGB = savedGB > 0 ? savedGB : 20
    }

    static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    static func buildLaunchAgentPlist(
        executablePath: String,
        frequency: ScanScheduleFrequency,
        lowStorageEnabled: Bool,
        lowStorageThresholdGB: Int
    ) -> [String: Any]? {
        guard let interval = frequency.startCalendarInterval else { return nil }
        var args = [executablePath, "--cli", "--dry-run", "--notify"]
        if lowStorageEnabled && lowStorageThresholdGB > 0 {
            args.append(contentsOf: ["--low-storage-gb", "\(lowStorageThresholdGB)"])
        }
        return [
            "Label": agentLabel,
            "ProgramArguments": args,
            "StartCalendarInterval": interval,
            "ProcessType": "Background",
            "LowPriorityIO": true,
            "Nice": 10,
        ]
    }

    func syncLaunchAgent() {
        guard !DemoMode.isEnabled else { return }
        let plistURL = Self.launchAgentURL
        let fm = FileManager.default

        guard frequency != .off else {
            if fm.fileExists(atPath: plistURL.path) {
                unloadAgent(at: plistURL)
                try? fm.removeItem(at: plistURL)
            }
            statusMessage = "Scheduled background preview scans are turned off."
            return
        }

        let executablePath: String = {
            let installed = "/Applications/ClearMyMac.app/Contents/MacOS/ClearMyMac"
            if fm.isExecutableFile(atPath: installed) { return installed }
            return Bundle.main.executablePath ?? CommandLine.arguments[0]
        }()

        guard let dict = Self.buildLaunchAgentPlist(
            executablePath: executablePath,
            frequency: frequency,
            lowStorageEnabled: lowStorageAlertEnabled,
            lowStorageThresholdGB: lowStorageThresholdGB
        ), let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) else {
            return
        }

        do {
            try fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            unloadAgent(at: plistURL)
            try data.write(to: plistURL, options: [.atomic])
            loadAgent(at: plistURL)
            statusMessage = "\(frequency.rawValue) preview-only scan active (never deletes unattended)."
        } catch {
            statusMessage = "Could not write LaunchAgent: \(error.localizedDescription)"
        }
    }

    private func loadAgent(at url: URL) {
        runLaunchctl(["load", "-w", url.path])
    }

    private func unloadAgent(at url: URL) {
        runLaunchctl(["unload", url.path])
    }

    private func runLaunchctl(_ args: [String]) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        proc.arguments = args
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }
}

// MARK: - Zero-Polling Trash Leftover Sentinel (`O_EVTONLY` kernel VNODE watcher)

@MainActor
final class TrashSentinel: ObservableObject {
    static let shared = TrashSentinel()
    static let enabledKey = "trashSentinelEnabled"

    struct DetectedTrashedApp: Identifiable, Equatable {
        let appName: String
        let bundleID: String?
        let trashedAppURL: URL
        let leftovers: [Leftover]

        var id: String { trashedAppURL.path }
        var totalLeftoverBytes: Int64 { leftovers.map(\.bytes).reduce(0, +) }
    }

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled { startWatching() } else { stopWatching() }
        }
    }

    @Published var latestDetection: DetectedTrashedApp?

    private var fileDescriptor: Int32 = -1
    private var source: DispatchSourceFileSystemObject?
    private var knownTrashApps = Set<String>()

    init() {
        self.isEnabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    func startIfEnabled() {
        guard isEnabled, !DemoMode.isEnabled else { return }
        startWatching()
    }

    func dismissAlert() {
        latestDetection = nil
    }

    private func startWatching() {
        guard source == nil, !DemoMode.isEnabled else { return }
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        knownTrashApps = currentAppNames(in: trashURL)

        let fd = open(trashURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        fileDescriptor = fd

        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename],
            queue: .main
        )
        dispatchSource.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.inspectTrashDelta()
            }
        }
        dispatchSource.setCancelHandler { [fd] in
            close(fd)
        }
        source = dispatchSource
        dispatchSource.resume()
    }

    private func stopWatching() {
        source?.cancel()
        source = nil
        fileDescriptor = -1
    }

    private func currentAppNames(in trashURL: URL) -> Set<String> {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: trashURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        return Set(urls.filter { $0.pathExtension.lowercased() == "app" }.map(\.lastPathComponent))
    }

    private func inspectTrashDelta() {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        let current = currentAppNames(in: trashURL)
        let newlyTrashed = current.subtracting(knownTrashApps)
        knownTrashApps = current

        guard let newestName = newlyTrashed.first else { return }
        let appURL = trashURL.appendingPathComponent(newestName)
        let bundle = Bundle(url: appURL)
        let appName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? appURL.deletingPathExtension().lastPathComponent
        let bundleID = bundle?.bundleIdentifier

        Task {
            let found: [Leftover] = await Task.detached(priority: .utility) {
                let synthetic = InstalledApplication(
                    url: appURL,
                    name: appName,
                    bundleID: bundleID,
                    version: "",
                    bytes: 0,
                    isSystem: false,
                    lastOpened: nil
                )
                let installed = ApplicationsMapper.quickInstalledApplications()
                let groups = await LeftoverLocator().relatedFiles(for: synthetic, otherApps: installed)
                return groups.filter(\.kind.isSelectedByDefault).flatMap { group in
                    group.items.filter { !$0.isBundle }.map { file in
                        Leftover(url: file.url, bundleID: bundleID ?? appName, name: appName, bytes: file.bytes)
                    }
                }
            }.value

            guard !found.isEmpty else { return }
            self.latestDetection = DetectedTrashedApp(
                appName: appName,
                bundleID: bundleID,
                trashedAppURL: appURL,
                leftovers: found
            )
        }
    }
}

// MARK: - Headless CLI Mode (`--cli`, `--dry-run` default)

enum CLIRunner {
    struct CLIReportItem: Codable {
        let category: String
        let name: String
        let path: String
        let bytes: Int64
        let selectedByDefault: Bool
        let whySafe: String
    }

    struct CLIJSONReport: Codable {
        let mode: String
        let diskFreeBytes: Int64
        let lowStorageThresholdGB: Int?
        let lowStorageAlertTriggered: Bool
        let totalFoundBytes: Int64
        let defaultCleanableBytes: Int64
        let cleanedBytes: Int64
        let items: [CLIReportItem]
    }

    static func run(arguments: [String]) async -> Int32 {
        if arguments.contains("--help") || arguments.contains("-h") {
            printHelp()
            return 0
        }

        let options: CLIOptions
        do {
            options = try CLIOptions(arguments: arguments)
        } catch {
            fputs("ClearMyMac: \(error)\nRun with --cli --help to see every option.\n", stderr)
            return 64 // EX_USAGE
        }
        let outputJSON = options.json
        let executeClean = options.clean
        let includeProjects = options.projectPurge
        let shouldNotify = options.notify
        let thresholdGB = options.lowStorageGB

        let silentSink = ProgressSink { _, _ in }
        var reportItems: [CLIReportItem] = []
        var cleanTargets: [RemovalTarget] = []

        do {
            let task = SmartScanTaskFactory().makeSmartScanTask()
            let scanned = try await task.run(sink: silentSink)
            let excluded = await MainActor.run {
                scanned.filter { !IgnoreStore.shared.isExcluded($0.path) }
            }
            for item in excluded {
                reportItems.append(CLIReportItem(
                    category: item.category.rawValue,
                    name: item.name,
                    path: item.path.path,
                    bytes: item.bytes,
                    selectedByDefault: item.isSelected,
                    whySafe: item.safetyReason
                ))
                if item.isSelected {
                    cleanTargets.append(RemovalTarget(url: item.path, bytes: item.bytes, safetyReason: item.safetyReason))
                }
            }
        } catch {
            fputs("ClearMyMac CLI scan error: \(error.localizedDescription)\n", stderr)
            return 1
        }

        if includeProjects {
            let projects = await ProjectPurgeScanner().scan(roots: options.roots, sink: silentSink)
            for proj in projects {
                reportItems.append(CLIReportItem(
                    category: "Developer Project Purge (\(proj.kind.rawValue))",
                    name: "\(proj.projectName)/\(proj.artifactDirectory.lastPathComponent)",
                    path: proj.artifactDirectory.path,
                    bytes: proj.bytes,
                    selectedByDefault: proj.isDefaultSelected,
                    whySafe: proj.safetyReason
                ))
                if proj.isDefaultSelected {
                    cleanTargets.append(RemovalTarget(
                        url: proj.artifactDirectory,
                        bytes: proj.bytes,
                        safetyReason: proj.safetyReason
                    ))
                }
            }
        }

        // Record storage trend snapshot
        var catTotals: [String: Int64] = [:]
        for item in reportItems {
            catTotals[item.category, default: 0] += item.bytes
        }
        let snapshot = StorageTrendStore.shared.recordSnapshot(categoryBytes: catTotals)

        let totalFound = reportItems.map(\.bytes).reduce(0, +)
        let defaultCleanable = reportItems.filter(\.selectedByDefault).map(\.bytes).reduce(0, +)
        let lowStorageTriggered: Bool = {
            guard let gb = thresholdGB, gb > 0 else { return false }
            return snapshot.diskFreeBytes < Int64(gb) * 1_073_741_824
        }()

        var cleanedBytes: Int64 = 0
        if executeClean && !cleanTargets.isEmpty {
            // CLI --clean always moves to macOS Trash (never blind rm -rf)
            let outcome = await CleaningProcessor.clean(
                cleanTargets,
                remover: MoveToTrashFileRemover(),
                sink: silentSink,
                sectionName: "CLI Smart Care"
            )
            cleanedBytes = outcome.freed
        }

        if shouldNotify {
            postLocalSummaryNotification(
                cleanableBytes: defaultCleanable,
                freeBytes: snapshot.diskFreeBytes,
                lowStorageTriggered: lowStorageTriggered,
                thresholdGB: thresholdGB
            )
        }

        if outputJSON {
            let payload = CLIJSONReport(
                mode: executeClean ? "clean-to-trash" : "dry-run",
                diskFreeBytes: snapshot.diskFreeBytes,
                lowStorageThresholdGB: thresholdGB,
                lowStorageAlertTriggered: lowStorageTriggered,
                totalFoundBytes: totalFound,
                defaultCleanableBytes: defaultCleanable,
                cleanedBytes: cleanedBytes,
                items: reportItems
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(payload), let text = String(data: data, encoding: .utf8) {
                print(text)
            }
        } else {
            let fmt = ByteCountFormatter()
            fmt.countStyle = .file
            print("ClearMyMac Headless CLI · Mode: \(executeClean ? "CLEAN (Move to Trash)" : "DRY-RUN PREVIEW")")
            print("Free Disk Space: \(fmt.string(fromByteCount: snapshot.diskFreeBytes))"
                + (lowStorageTriggered ? "  [LOW STORAGE ALERT < \(thresholdGB ?? 0) GB]" : ""))
            print("Found: \(fmt.string(fromByteCount: totalFound)) across \(reportItems.count) items (\(fmt.string(fromByteCount: defaultCleanable)) safe default-selected)")
            print(String(repeating: "-", count: 76))
            for item in reportItems.prefix(40) {
                let mark = item.selectedByDefault ? "[x]" : "[ ]"
                print("\(mark) \(fmt.string(fromByteCount: item.bytes).padding(toLength: 10, withPad: " ", startingAt: 0))  \(item.path)")
                print("    Why safe: \(item.whySafe)")
            }
            if reportItems.count > 40 {
                print("... and \(reportItems.count - 40) more items (pass --json for full list)")
            }
            if executeClean {
                print(String(repeating: "-", count: 76))
                print("Moved \(fmt.string(fromByteCount: cleanedBytes)) safely to macOS Trash.")
            } else {
                print(String(repeating: "-", count: 76))
                print("Dry-run complete — zero files modified. Pass --clean to move safe items to macOS Trash.")
            }
        }
        return 0
    }

    private static func printHelp() {
        print("""
        ClearMyMac Command-Line Interface (100% Local · Trash-First)

        Usage:
          ClearMyMac --cli [options]

        Options:
          --dry-run              Preview reclaimable items without modifying disk (default)
          --json                 Output structured JSON report
          --project-purge        Also scan developer folders (node_modules, target, .venv, .next, Pods)
          --roots <folder>...    Folders to search with --project-purge (default: ~/Developer, ~/Projects, ...)
          --clean                Move safe default-selected items to macOS Trash (never rm -rf)
          --low-storage-gb <N>   Flag low-storage alert if free space is below N GB
          --notify               Post a local macOS summary notification (preview-only safe)
        """)
    }

    private static func postLocalSummaryNotification(
        cleanableBytes: Int64,
        freeBytes: Int64,
        lowStorageTriggered: Bool,
        thresholdGB: Int?
    ) {
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        let cleanStr = fmt.string(fromByteCount: cleanableBytes)
        let freeStr = fmt.string(fromByteCount: freeBytes)

        let title = lowStorageTriggered
            ? "Low Disk Space Alert (\(freeStr) free)"
            : "ClearMyMac Preview Scan Ready"
        let body = lowStorageTriggered
            ? "Free space dropped below \(thresholdGB ?? 20) GB. \(cleanStr) can be safely reclaimed in Smart Care."
            : "\(cleanStr) of safe caches & logs found (\(freeStr) free). Open ClearMyMac to review."

        // Best-effort macOS notification via osascript display notification (works cleanly even in ad-hoc signed CLI invocations)
        let escapedTitle = title.replacingOccurrences(of: "\"", with: "'")
        let escapedBody = body.replacingOccurrences(of: "\"", with: "'")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", "display notification \"\(escapedBody)\" with title \"\(escapedTitle)\""]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }
}
