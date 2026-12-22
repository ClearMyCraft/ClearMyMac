import Foundation
import ScanningCore

/// Regenerable render, preview, and media caches created by creative suites and desktop messaging apps.
/// Project files, chat databases, and user documents are never targeted here.
public struct CreativeAndMessagingKnowledgeBase: Sendable {
    public struct Target: Sendable {
        public let name: String
        public let url: URL
        public let defaultSelected: Bool

        public init(name: String, url: URL, defaultSelected: Bool = true) {
            self.name = name
            self.url = url
            self.defaultSelected = defaultSelected
        }
    }

    public let targets: [Target]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let appSupport = home.appendingPathComponent("Library/Application Support")
        let caches = home.appendingPathComponent("Library/Caches")
        let containers = home.appendingPathComponent("Library/Containers")

        targets = [
            // Creative Pro regenerable media & disk caches
            Target(name: "Adobe Media Cache Files", url: appSupport.appendingPathComponent("Adobe/Common/Media Cache Files")),
            Target(name: "Adobe Media Cache Index", url: appSupport.appendingPathComponent("Adobe/Common/Media Cache")),
            Target(name: "Adobe After Effects Disk Cache", url: caches.appendingPathComponent("Adobe/After Effects")),
            Target(name: "Adobe Premiere Peak Files", url: appSupport.appendingPathComponent("Adobe/Common/Peak Files")),
            Target(name: "DaVinci Resolve Render Cache", url: home.appendingPathComponent("Movies/CacheClip")),
            Target(name: "Figma Desktop GPU & Code Cache", url: appSupport.appendingPathComponent("Figma/GPUCache")),
            // Desktop messaging app caches (never chat history DBs)
            Target(name: "Discord Media & Web Cache", url: appSupport.appendingPathComponent("discord/Cache")),
            Target(name: "Discord Code & GPU Cache", url: appSupport.appendingPathComponent("discord/Code Cache")),
            Target(name: "Slack Media Cache", url: appSupport.appendingPathComponent("Slack/Cache")),
            Target(name: "Slack Service Worker Cache", url: appSupport.appendingPathComponent("Slack/Service Worker/CacheStorage")),
            Target(name: "WhatsApp Desktop Cache", url: containers.appendingPathComponent("net.whatsapp.WhatsApp/Data/Library/Caches")),
            Target(name: "Microsoft Teams Web Cache", url: containers.appendingPathComponent("com.microsoft.teams2/Data/Library/Caches")),
        ]
    }
}

public struct CreativeAndMessagingScanTask: ScanTask, Sendable {
    public let label: String
    public let weight: Double
    private let targets: [CreativeAndMessagingKnowledgeBase.Target]

    public init(
        label: String = "Creative & Messaging Caches",
        targets: [CreativeAndMessagingKnowledgeBase.Target] = CreativeAndMessagingKnowledgeBase().targets,
        weight: Double = 1.2
    ) {
        self.label = label
        self.targets = targets
        self.weight = weight
    }

    public func run(sink: ProgressSink) async throws -> [ScannedItem] {
        guard !targets.isEmpty else { return [] }
        let links = HardLinkRegistry()
        let total = targets.count

        let items = try await withThrowingTaskGroup(of: (String, ScannedItem?).self) { group in
            for target in targets {
                group.addTask {
                    try Task.checkCancellation()
                    var isDir: ObjCBool = false
                    guard FileManager.default.fileExists(atPath: target.url.path, isDirectory: &isDir),
                          isDir.boolValue,
                          let attrs = DirectoryWalker.attributes(of: target.url, links: links),
                          attrs.size > 0 else {
                        return (target.name, nil)
                    }
                    return (target.name, ScannedItem(
                        path: target.url,
                        name: target.name,
                        detail: target.url.path,
                        category: .creativeAndMessaging,
                        bytes: attrs.size,
                        isSelected: target.defaultSelected
                    ))
                }
            }

            var collected: [ScannedItem] = []
            var finished = 0
            while let (name, maybeItem) = try await group.next() {
                finished += 1
                if let item = maybeItem { collected.append(item) }
                await sink.report(Double(finished) / Double(total), "Checking \(name)…")
            }
            return collected
        }

        return items.sorted { $0.bytes > $1.bytes }
    }
}

/// Unmasks major storage consumers hidden inside macOS "System Data":
/// local iPhone/iPad MobileSync backups (parsed with human-readable device model & backup date),
/// Mail downloaded attachment copies, firmware `.ipsw` archives, and Messages attachment archives.
public struct SystemDataScanTask: ScanTask, Sendable {
    public let label: String
    public let weight: Double
    private let home: URL

    public init(
        label: String = "System Data & Device Backups",
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        weight: Double = 1.5
    ) {
        self.label = label
        self.home = home
        self.weight = weight
    }

    public func run(sink: ProgressSink) async throws -> [ScannedItem] {
        let fm = FileManager.default
        let links = HardLinkRegistry()
        var found: [ScannedItem] = []

        // 1. iPhone & iPad MobileSync Backups (opt-in: isSelected = false)
        await sink.report(0.15, "Inspecting local iPhone & iPad backups…")
        let backupRoot = home.appendingPathComponent("Library/Application Support/MobileSync/Backup")
        if let dirs = try? fm.contentsOfDirectory(at: backupRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for dir in dirs {
                try Task.checkCancellation()
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue,
                      let attrs = DirectoryWalker.attributes(of: dir, links: links),
                      attrs.size > 0 else { continue }
                let meta = Self.describeMobileSyncBackup(at: dir)
                found.append(ScannedItem(
                    path: dir,
                    name: meta.title,
                    detail: meta.detail,
                    category: .systemData,
                    bytes: attrs.size,
                    isSelected: false
                ))
            }
        }

        // 2. Mail Downloaded Attachments (isSelected = false: an attachment that was opened and edited is saved only here)
        await sink.report(0.50, "Checking Mail downloaded attachments…")
        let mailDownloads = home.appendingPathComponent("Library/Containers/com.apple.mail/Data/Library/Mail Downloads")
        if let attrs = DirectoryWalker.attributes(of: mailDownloads, links: links), attrs.size > 0 {
            found.append(ScannedItem(
                path: mailDownloads,
                name: "Mail Downloaded Attachments",
                detail: "Opened email attachments · edited ones may exist only here",
                category: .systemData,
                bytes: attrs.size,
                isSelected: false
            ))
        }

        // 3. Old iOS/iPadOS Firmware Restore (.ipsw) Archives (isSelected = true)
        await sink.report(0.75, "Checking cached iOS firmware archives…")
        let ipswRoots = [
            home.appendingPathComponent("Library/iTunes/iPhone Software Updates"),
            home.appendingPathComponent("Library/iTunes/iPad Software Updates"),
        ]
        for root in ipswRoots {
            guard let files = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { continue }
            for file in files where file.pathExtension.lowercased() == "ipsw" {
                if let attrs = DirectoryWalker.attributes(of: file, links: links), attrs.size > 0 {
                    found.append(ScannedItem(
                        path: file,
                        name: "Firmware Archive · \(file.lastPathComponent)",
                        detail: file.path,
                        category: .systemData,
                        bytes: attrs.size,
                        isSelected: true
                    ))
                }
            }
        }

        // 4. Messages Attachment Archive (opt-in: isSelected = false so personal chat media is never auto-removed)
        await sink.report(0.90, "Sizing Messages local attachments…")
        let messagesAttachments = home.appendingPathComponent("Library/Messages/Attachments")
        if let attrs = DirectoryWalker.attributes(of: messagesAttachments, links: links), attrs.size > 0 {
            found.append(ScannedItem(
                path: messagesAttachments,
                name: "Messages Local Attachments",
                detail: "Opt-in: photos, videos & files saved in Messages history",
                category: .systemData,
                bytes: attrs.size,
                isSelected: false
            ))
        }

        await sink.report(1.0, "System Data inspection complete")
        return found.sorted { $0.bytes > $1.bytes }
    }

    public static func describeMobileSyncBackup(at directory: URL) -> (title: String, detail: String) {
        let infoURL = directory.appendingPathComponent("Info.plist")
        let statusURL = directory.appendingPathComponent("Status.plist")
        let info = NSDictionary(contentsOf: infoURL) as? [String: Any]
        let status = NSDictionary(contentsOf: statusURL) as? [String: Any]

        let deviceName = (info?["Device Name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let productName = (info?["Product Name"] as? String) ?? (info?["Product Type"] as? String)
        let version = info?["Product Version"] as? String
        let backupDate = (info?["Last Backup Date"] as? Date) ?? (status?["Date"] as? Date)

        let labelName = (deviceName?.isEmpty == false ? deviceName! : (productName ?? "iOS Device"))
        let osPart = version.map { "iOS \($0)" } ?? (productName ?? "Local Backup")
        let title = "Device Backup · \(labelName) (\(osPart))"

        let datePart: String
        if let backupDate {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            datePart = "Last backup \(formatter.string(from: backupDate))"
        } else {
            datePart = "Opt-in local MobileSync backup"
        }
        return (title, "\(datePart) · \(directory.lastPathComponent)")
    }
}

/// Validates `~/Library/Preferences/*.plist` files with `PropertyListSerialization` to detect
/// corrupt or truncated zero-byte preference files and broken symbolic links.
public struct BrokenPreferencesScanTask: ScanTask, Sendable {
    public let label: String
    public let weight: Double
    private let home: URL

    public init(
        label: String = "Broken Preferences & Dead Symlinks",
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        weight: Double = 0.8
    ) {
        self.label = label
        self.home = home
        self.weight = weight
    }

    public func run(sink: ProgressSink) async throws -> [ScannedItem] {
        let fm = FileManager.default
        let prefsDir = home.appendingPathComponent("Library/Preferences")
        var items: [ScannedItem] = []

        if let urls = try? fm.contentsOfDirectory(
            at: prefsDir,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) {
            let candidates = urls.filter { $0.pathExtension.lowercased() == "plist" }
            let total = max(candidates.count, 1)
            for (index, fileURL) in candidates.enumerated() {
                if index % 40 == 0 {
                    try Task.checkCancellation()
                    await sink.report(Double(index) / Double(total) * 0.85, "Validating \(fileURL.lastPathComponent)…")
                }
                if let issue = Self.inspectPreferenceFile(at: fileURL, fm: fm) {
                    items.append(issue)
                }
            }
        }

        // Also inspect user-writable CLI symlink directories for dead symlinks
        await sink.report(0.90, "Checking broken CLI symlinks…")
        let binDirs = [
            home.appendingPathComponent(".local/bin"),
            URL(fileURLWithPath: "/opt/homebrew/bin"),
            URL(fileURLWithPath: "/usr/local/bin"),
        ]
        for binDir in binDirs where fm.isWritableFile(atPath: binDir.path) {
            guard let entries = try? fm.contentsOfDirectory(at: binDir, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles]) else { continue }
            for entry in entries {
                guard let values = try? entry.resourceValues(forKeys: [.isSymbolicLinkKey]),
                      values.isSymbolicLink == true else { continue }
                if let dest = try? fm.destinationOfSymbolicLink(atPath: entry.path) {
                    let resolved = dest.hasPrefix("/")
                        ? dest
                        : binDir.appendingPathComponent(dest).standardizedFileURL.path
                    if !fm.fileExists(atPath: resolved) {
                        items.append(ScannedItem(
                            path: entry,
                            name: "Broken Symlink · \(entry.lastPathComponent)",
                            detail: "Target missing: \(dest)",
                            category: .brokenPrefs,
                            bytes: 4_096,
                            isSelected: false
                        ))
                    }
                }
            }
        }

        await sink.report(1.0, "Preferences validation complete")
        return items.sorted { $0.bytes > $1.bytes }
    }

    public static func inspectPreferenceFile(at fileURL: URL, fm: FileManager = .default) -> ScannedItem? {
        if let values = try? fileURL.resourceValues(forKeys: [.isSymbolicLinkKey]),
           values.isSymbolicLink == true {
            if let dest = try? fm.destinationOfSymbolicLink(atPath: fileURL.path) {
                let resolved = dest.hasPrefix("/")
                    ? dest
                    : fileURL.deletingLastPathComponent().appendingPathComponent(dest).standardizedFileURL.path
                if !fm.fileExists(atPath: resolved) {
                    return ScannedItem(
                        path: fileURL,
                        name: fileURL.lastPathComponent,
                        detail: "Broken preference symlink → \(dest)",
                        category: .brokenPrefs,
                        bytes: 4_096,
                        isSelected: true
                    )
                }
            }
            return nil
        }

        guard let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
              let fileType = attrs[.type] as? FileAttributeType,
              fileType == .typeRegular else {
            return nil
        }
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        // Cap read to 16 MB so gigantic preference archives aren't slurped unnecessarily
        guard size <= 16 * 1_024 * 1_024 else { return nil }
        if size == 0 {
            return ScannedItem(
                path: fileURL,
                name: fileURL.lastPathComponent,
                detail: "Empty (0-byte) preference file · \(fileURL.path)",
                category: .brokenPrefs,
                bytes: 4_096,
                isSelected: true
            )
        }
        guard let data = try? Data(contentsOf: fileURL, options: [.mappedIfSafe]) else { return nil }
        do {
            _ = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
            return nil
        } catch {
            return ScannedItem(
                path: fileURL,
                name: fileURL.lastPathComponent,
                detail: "Malformed property list · \(fileURL.path)",
                category: .brokenPrefs,
                bytes: max(size, 4_096),
                isSelected: true
            )
        }
    }
}
