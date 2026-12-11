import Foundation
import ScanningCore
import ToolkitShims

public enum LaunchItemType: String, CaseIterable, Sendable, Identifiable {
    case launchAgent = "Launch Agent"
    case launchDaemon = "Launch Daemon"
    case loginItem = "Login Item"

    public var id: String { rawValue }
}

public struct StartupItem: Identifiable, Hashable, Sendable {
    public let url: URL
    public let name: String
    public let type: LaunchItemType
    public let bytes: Int64
    public let program: String?
    public let bundleID: String?
    public let isDisabled: Bool
    public let isApple: Bool

    public init(
        url: URL, name: String, type: LaunchItemType, bytes: Int64,
        program: String?, bundleID: String?, isDisabled: Bool, isApple: Bool
    ) {
        self.url = url
        self.name = name
        self.type = type
        self.bytes = bytes
        self.program = program
        self.bundleID = bundleID
        self.isDisabled = isDisabled
        self.isApple = isApple
    }

    public var id: String { url.path }
}

public struct StartupItemsScanResults: Sendable {
    public let items: [StartupItem]

    public init(items: [StartupItem]) {
        self.items = items
    }

    public var totalBytes: Int64 { items.map(\.bytes).reduce(0, +) }

    public func items(of type: LaunchItemType) -> [StartupItem] {
        items.filter { $0.type == type }
    }
}

public struct StartupItemsScanner: Sendable {
    public init() {}

    static let scanTargets: [(LaunchItemType, String)] = [
        (.launchAgent, "~/Library/LaunchAgents"),
        (.launchAgent, "/Library/LaunchAgents"),
        (.launchDaemon, "/Library/LaunchDaemons"),
        (.launchAgent, "/System/Library/LaunchAgents"),
    ]

    public func scan(sink: ProgressSink) async -> StartupItemsScanResults {
        var items: [StartupItem] = []
        let steps = Self.scanTargets.count + 1

        for (index, target) in Self.scanTargets.enumerated() {
            let (type, rawPath) = target
            await sink.report(
                Double(index) / Double(steps),
                "Scanning \(type.rawValue)s…"
            )
            let directory = URL(fileURLWithPath: NSString(string: rawPath).expandingTildeInPath)
            for plist in Self.plists(in: directory) {
                if let item = Self.item(from: plist, type: type) {
                    items.append(item)
                }
            }
        }

        await sink.report(Double(steps - 1) / Double(steps), "Reading login items…")
        items.append(contentsOf: LoginItemsProbe.sessionLoginItems())

        items.sort { $0.type.rawValue == $1.type.rawValue ? $0.name < $1.name : $0.type.rawValue < $1.type.rawValue }
        await sink.report(1, "Scan complete")
        return StartupItemsScanResults(items: items)
    }

    static func plists(in directory: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: []
        ))?
            .filter { $0.pathExtension == "plist" && !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        ?? []
    }

    static func item(from plist: URL, type: LaunchItemType) -> StartupItem? {
        guard let plistDictionary = NSDictionary(contentsOf: plist) as? [String: Any] else { return nil }
        let label = (plistDictionary["Label"] as? String) ?? plist.deletingPathExtension().lastPathComponent
        let arguments = plistDictionary["ProgramArguments"] as? [Any]
        let programPath = (plistDictionary["Program"] as? String)
            ?? arguments?.compactMap { $0 as? String }.first
        let disabled = plistDictionary["Disabled"] as? BooleanLiteralType ?? false
        var bytes: Int64 = 0
        if let programPath {
            bytes = ToolkitSizing.fileTreeBytes(atPath: programPath)
        }
        let isApple = programPath.map { $0.hasPrefix("/System/") || $0.hasPrefix("/Library/Apple/") } ?? label.hasPrefix("com.apple.")
        return StartupItem(
            url: plist,
            name: label,
            type: type,
            bytes: bytes,
            program: programPath,
            bundleID: programPath.flatMap { Bundle(path: $0)?.bundleIdentifier },
            isDisabled: disabled,
            isApple: isApple
        )
    }
}

enum LoginItemsProbe {
    static func sessionLoginItems() -> [StartupItem] {
        let loginItemsKind = ToolkitSessionLoginItemsKind().takeUnretainedValue()
        guard let unmanagedList = LSSharedFileListCreate(
            kCFAllocatorDefault,
            loginItemsKind,
            nil
        ) else { return [] }
        let list = unmanagedList.takeRetainedValue()
        guard let snapshot = LSSharedFileListCopySnapshot(list, nil)?.takeRetainedValue() as? [LSSharedFileListItem] else {
            return []
        }

        var items: [StartupItem] = []
        for entry in snapshot {
            let flags: UInt32 = UInt32(kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes)
            guard let unmanagedURL = LSSharedFileListItemCopyResolvedURL(entry, flags, nil) else { continue }
            let url = unmanagedURL.takeRetainedValue() as URL
            let name = url.deletingPathExtension().lastPathComponent
            let bytes = ToolkitSizing.fileTreeBytes(atPath: url.path)
            items.append(StartupItem(
                url: url,
                name: name,
                type: .loginItem,
                bytes: bytes,
                program: url.path,
                bundleID: Bundle(url: url)?.bundleIdentifier,
                isDisabled: false,
                isApple: url.path.hasPrefix("/System/") || url.path.hasPrefix("/Library/Apple/")
            ))
        }
        return items
    }
}

public enum StartupItemRemoval {
    public static func remove(_ item: StartupItem) -> Bool {
        switch item.type {
        case .launchAgent, .launchDaemon:
            return (try? FileManager.default.removeItem(at: item.url)) != nil
        case .loginItem:
            return ToolkitRemoveLoginItem(item.url as CFURL) == 1
        }
    }

    public static func canDisable(_ item: StartupItem) -> Bool {
        item.type == .launchAgent || item.type == .launchDaemon
    }

    public static func setDisabled(_ item: StartupItem, _ disabled: Bool) -> Bool {
        guard canDisable(item),
              var plist = NSDictionary(contentsOf: item.url) as? [String: Any]
        else { return false }
        if disabled {
            plist["Disabled"] = true
        } else {
            plist.removeValue(forKey: "Disabled")
        }
        return NSDictionary(dictionary: plist).write(to: item.url, atomically: true)
    }
}

enum ToolkitSizing {
    static func fileTreeBytes(atPath path: String) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.fileSizeKey])
            return Int64(values?.fileSize ?? 0)
        }
        var bytes: Int64 = 0
        DirectoryWalker.walk(URL(fileURLWithPath: path)) { attributes in
            bytes += attributes.size
        }
        return bytes
    }
}
