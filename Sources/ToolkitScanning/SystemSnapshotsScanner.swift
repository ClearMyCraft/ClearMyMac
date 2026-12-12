import Foundation
import ScanningCore

public struct LocalTimeMachineSnapshot: Identifiable, Hashable, Sendable {
    public let fullName: String
    public let dateToken: String
    public let displayDate: String

    public init(fullName: String, dateToken: String, displayDate: String) {
        self.fullName = fullName
        self.dateToken = dateToken
        self.displayDate = displayDate
    }

    public var id: String { fullName }
}

public struct VirtualDiskFootprint: Identifiable, Hashable, Sendable {
    public let title: String
    public let subtitle: String
    public let url: URL
    public let bytes: Int64

    public init(title: String, subtitle: String, url: URL, bytes: Int64) {
        self.title = title
        self.subtitle = subtitle
        self.url = url
        self.bytes = bytes
    }

    public var id: String { url.path }
}

public struct SystemSnapshotsScanResults: Sendable {
    public let snapshots: [LocalTimeMachineSnapshot]
    public let virtualDisks: [VirtualDiskFootprint]

    public init(snapshots: [LocalTimeMachineSnapshot], virtualDisks: [VirtualDiskFootprint]) {
        self.snapshots = snapshots
        self.virtualDisks = virtualDisks
    }

    public var totalVirtualDiskBytes: Int64 {
        virtualDisks.map(\.bytes).reduce(0, +)
    }
}

public struct SystemSnapshotsScanner: Sendable {
    public init() {}

    public func scan(
        sink: ProgressSink,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) async -> SystemSnapshotsScanResults {
        await sink.report(0.2, "Listing local APFS Time Machine snapshots…")
        let snapshots = Self.listLocalSnapshots()

        await sink.report(0.6, "Inspecting container & virtual machine disk images…")
        let vms = Self.scanVirtualDisks(home: home)

        await sink.report(1.0, "Snapshots & virtual disks ready")
        return SystemSnapshotsScanResults(snapshots: snapshots, virtualDisks: vms)
    }

    public static func parseTmutilOutput(_ output: String) -> [LocalTimeMachineSnapshot] {
        var list: [LocalTimeMachineSnapshot] = []
        let prefix = "com.apple.TimeMachine."
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let range = line.range(of: prefix) else { continue }
            let name = String(line[range.lowerBound...])
            let suffix = String(line[range.upperBound...])
                .replacingOccurrences(of: ".local", with: "")
            // Expected token like 2026-12-12-093415
            guard suffix.count >= 10 else { continue }
            let formatted = formatDateToken(suffix)
            list.append(LocalTimeMachineSnapshot(fullName: name, dateToken: suffix, displayDate: formatted))
        }
        return list.sorted { $0.dateToken > $1.dateToken }
    }

    private static func formatDateToken(_ token: String) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd-HHmmss"
        if let date = parser.date(from: token) {
            let out = DateFormatter()
            out.dateStyle = .medium
            out.timeStyle = .short
            return out.string(from: date)
        }
        return token
    }

    public static func listLocalSnapshots() -> [LocalTimeMachineSnapshot] {
        let tmutil = URL(fileURLWithPath: "/usr/bin/tmutil")
        guard FileManager.default.isExecutableFile(atPath: tmutil.path) else { return [] }
        let proc = Process()
        proc.executableURL = tmutil
        proc.arguments = ["listlocalsnapshots", "/"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8) ?? ""
            return parseTmutilOutput(text)
        } catch {
            return []
        }
    }

    public static func deleteLocalSnapshot(dateToken: String) -> Bool {
        // Validate strict timestamp characters only
        let allowed = CharacterSet(charactersIn: "0123456789-")
        guard !dateToken.isEmpty,
              dateToken.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return false
        }
        let tmutil = URL(fileURLWithPath: "/usr/bin/tmutil")
        guard FileManager.default.isExecutableFile(atPath: tmutil.path) else { return false }
        let proc = Process()
        proc.executableURL = tmutil
        proc.arguments = ["deletelocalsnapshots", dateToken]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    public static func scanVirtualDisks(home: URL) -> [VirtualDiskFootprint] {
        let candidates: [(String, String, URL)] = [
            (
                "Docker Desktop Virtual Disk",
                "Linux VM sparse image · reclaim inside Docker via `docker system prune`",
                home.appendingPathComponent("Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw")
            ),
            (
                "OrbStack Container & Linux Storage",
                "Container & Linux machine images stored under ~/.orbstack",
                home.appendingPathComponent(".orbstack/data")
            ),
            (
                "UTM Virtual Machines",
                "QEMU/Apple Virtualization VM bundles in UTM Documents",
                home.appendingPathComponent("Library/Containers/com.utmapp.UTM/Data/Documents")
            ),
            (
                "Parallels Desktop VMs",
                "Virtual machine `.pvm` bundles in ~/Parallels",
                home.appendingPathComponent("Parallels")
            ),
            (
                "Colima / Lima Virtual Disks",
                "Container VM disk images under ~/.lima or ~/.colima",
                home.appendingPathComponent(".colima")
            ),
        ]

        let links = HardLinkRegistry()
        var found: [VirtualDiskFootprint] = []
        for (title, subtitle, targetURL) in candidates {
            guard FileManager.default.fileExists(atPath: targetURL.path),
                  let attrs = DirectoryWalker.attributes(of: targetURL, links: links),
                  attrs.size > 0 else {
                continue
            }
            found.append(VirtualDiskFootprint(
                title: title,
                subtitle: subtitle,
                url: targetURL,
                bytes: attrs.size
            ))
        }
        return found.sorted { $0.bytes > $1.bytes }
    }
}
