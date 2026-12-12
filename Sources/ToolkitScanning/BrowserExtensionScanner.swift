import Foundation
import ScanningCore

public enum BrowserKind: String, CaseIterable, Sendable, Identifiable {
    case chrome = "Google Chrome"
    case edge = "Microsoft Edge"
    case brave = "Brave"
    case arc = "Arc"
    case vivaldi = "Vivaldi"
    case opera = "Opera"
    case firefox = "Firefox"
    case safari = "Safari"

    public var id: String { rawValue }

    public var bundleIdentifiers: [String] {
        switch self {
        case .chrome: return ["com.google.Chrome", "com.google.Chrome.canary"]
        case .edge: return ["com.microsoft.edgemac"]
        case .brave: return ["com.brave.Browser"]
        case .arc: return ["company.thebrowser.Browser"]
        case .vivaldi: return ["com.vivaldi.Vivaldi"]
        case .opera: return ["com.operasoftware.Opera"]
        case .firefox: return ["org.mozilla.firefox"]
        case .safari: return ["com.apple.Safari"]
        }
    }

    var supportSubdirectories: [String] {
        switch self {
        case .chrome: return ["~/Library/Application Support/Google/Chrome"]
        case .edge: return ["~/Library/Application Support/Microsoft Edge"]
        case .brave: return ["~/Library/Application Support/BraveSoftware/Brave-Browser"]
        case .arc: return ["~/Library/Application Support/Arc/User Data"]
        case .vivaldi: return ["~/Library/Application Support/Vivaldi"]
        case .opera: return ["~/Library/Application Support/com.operasoftware.Opera"]
        case .firefox: return [
            "~/Library/Application Support/Firefox/Profiles",
            "~/Library/Application Support/zen/Profiles",
            "~/Library/Application Support/LibreWolf/Profiles",
        ]
        case .safari: return []
        }
    }

    var profileDirectories: [String] {
        switch self {
        case .firefox: return ["*"]
        default: return ["Default", "Profile *"]
        }
    }

    public var symbol: String {
        switch self {
        case .chrome: return "circle.grid.3x3"
        case .edge: return "clockbadge"
        case .brave: return "shield"
        case .arc: return "sparkles.rectangle.stack"
        case .vivaldi: return "safari"
        case .opera: return "o.circle"
        case .firefox: return "flame"
        case .safari: return "safari"
        }
    }
}

public struct BrowserExtension: Identifiable, Hashable, Sendable {
    public let browser: BrowserKind
    public let name: String
    public let version: String
    public let directory: URL
    public let bytes: Int64

    public init(browser: BrowserKind, name: String, version: String, directory: URL, bytes: Int64) {
        self.browser = browser
        self.name = name
        self.version = version
        self.directory = directory
        self.bytes = bytes
    }

    public var id: String { directory.path }
}

public struct BrowserExtensionsScanResults: Sendable {
    public let extensions: [BrowserExtension]
    public let safariNeedsAccess: Bool

    public init(extensions: [BrowserExtension], safariNeedsAccess: Bool) {
        self.extensions = extensions
        self.safariNeedsAccess = safariNeedsAccess
    }

    public func extensions(of browser: BrowserKind) -> [BrowserExtension] {
        extensions.filter { $0.browser == browser }
    }
}

public struct BrowserExtensionScanner: Sendable {
    public init() {}

    public func scan(sink: ProgressSink) async -> BrowserExtensionsScanResults {
        var extensions: [BrowserExtension] = []
        let browsers = BrowserKind.allCases.filter { $0 != .safari }
        let steps = browsers.count + 1

        for (index, browser) in browsers.enumerated() {
            await sink.report(
                Double(index) / Double(steps),
                "Scanning \(browser.rawValue) extensions…"
            )
            for base in browser.supportSubdirectories {
                let expandedBase = NSString(string: base).expandingTildeInPath
                let baseURL = URL(fileURLWithPath: expandedBase)
                guard directoryExists(baseURL) else { continue }

                if browser == .firefox {
                    extensions.append(contentsOf: firefoxExtensions(profilesRoot: baseURL))
                } else {
                    extensions.append(contentsOf: chromiumExtensions(root: baseURL, browser: browser))
                }
            }
        }

        await sink.report(Double(steps - 1) / Double(steps), "Checking Safari extensions…")
        let safariRoot = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.apple.Safari/Data/Library/Safari/AppExtensions")
        var safariNeedsAccess = false
        if directoryExists(safariRoot) {
            do {
                let entries = try FileManager.default.contentsOfDirectory(at: safariRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [])
                for entry in entries {
                    let bytes = ToolkitSizing.fileTreeBytes(atPath: entry.path)
                    extensions.append(BrowserExtension(
                        browser: .safari,
                        name: entry.deletingPathExtension().lastPathComponent,
                        version: "",
                        directory: entry,
                        bytes: bytes
                    ))
                }
            } catch {
                safariNeedsAccess = true
            }
        }

        await sink.report(1, "Scan complete")
        return BrowserExtensionsScanResults(
            extensions: extensions.sorted { $0.browser.rawValue < $1.browser.rawValue },
            safariNeedsAccess: safariNeedsAccess
        )
    }

    private func directoryExists(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    func chromiumExtensions(root: URL, browser: BrowserKind) -> [BrowserExtension] {
        let fm = FileManager.default
        let profileNames = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: []))?
            .filter { $0.lastPathComponent == "Default" || $0.lastPathComponent.hasPrefix("Profile ") }
            ?? []

        var found: [BrowserExtension] = []
        for profile in profileNames {
            let extensionsRoot = profile.appendingPathComponent("Extensions")
            guard let extensionIDs = try? fm.contentsOfDirectory(at: extensionsRoot, includingPropertiesForKeys: [.isDirectoryKey], options: []) else { continue }
            for identifierDirectory in extensionIDs {
                guard let versions = try? fm.contentsOfDirectory(at: identifierDirectory, includingPropertiesForKeys: [.isDirectoryKey], options: []) else { continue }
                guard let newest = versions.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).first else { continue }
                let manifestURL = newest.appendingPathComponent("manifest.json")
                guard let manifestData = try? Data(contentsOf: manifestURL),
                      let manifest = (try? JSONSerialization.jsonObject(with: manifestData)) as? [String: Any] else { continue }
                let rawName = (manifest["name"] as? String) ?? identifierDirectory.lastPathComponent
                let name = Self.resolveExtensionName(rawName, in: newest, fallback: identifierDirectory.lastPathComponent)
                let version = (manifest["version"] as? String) ?? newest.lastPathComponent
                let bytes = ToolkitSizing.fileTreeBytes(atPath: identifierDirectory.path)
                found.append(BrowserExtension(
                    browser: browser,
                    name: name,
                    version: version,
                    directory: identifierDirectory,
                    bytes: bytes
                ))
            }
        }
        return found
    }

    func firefoxExtensions(profilesRoot: URL) -> [BrowserExtension] {
        let fm = FileManager.default
        let profiles = (try? fm.contentsOfDirectory(at: profilesRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? []
        var found: [BrowserExtension] = []
        for profile in profiles {
            let extensionsRoot = profile.appendingPathComponent("extensions")
            guard let entries = try? fm.contentsOfDirectory(at: extensionsRoot, includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey], options: []) else { continue }
            for entry in entries where entry.pathExtension == "xpi" {
                let bytes = ToolkitSizing.fileTreeBytes(atPath: entry.path)
                let name = entry.deletingPathExtension().lastPathComponent
                found.append(BrowserExtension(
                    browser: .firefox,
                    name: name,
                    version: "",
                    directory: entry,
                    bytes: bytes
                ))
            }
        }
        return found
    }

    private static func resolveExtensionName(_ raw: String, in versionDir: URL, fallback: String) -> String {
        guard raw.hasPrefix("__MSG_"), raw.hasSuffix("__"), raw.count > 8 else { return raw }
        let key = String(raw.dropFirst(6).dropLast(2))
        for locale in ["en", "en_US", "en_GB"] {
            let msgURL = versionDir.appendingPathComponent("_locales/\(locale)/messages.json")
            guard let data = try? Data(contentsOf: msgURL),
                  let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            if let entry = (dict[key] as? [String: Any]) ?? (dict[key.lowercased()] as? [String: Any]),
               let message = entry["message"] as? String, !message.isEmpty {
                return message
            }
        }
        return fallback
    }
}
