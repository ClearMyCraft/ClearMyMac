import Foundation
import ScanningCore

public enum AppUpdateChannel: String, Sendable, Codable, Hashable {
    case appcastFeed = "Appcast XML Feed"
    case homebrewCask = "Homebrew Cask"
    case appStore = "App Store Managed"
    case manual = "Manual / Vendor"
}

public struct AppUpdateCandidate: Identifiable, Sendable, Hashable {
    public let id: String
    public let appName: String
    public let bundleID: String
    public let appURL: URL
    public let currentVersion: String
    public let currentBuild: String?
    public let availableVersion: String?
    public let channel: AppUpdateChannel
    public let feedURL: URL?
    public let downloadOrReleaseURL: URL?
    public let caskToken: String?
    public let releaseNotesSummary: String?

    public init(
        appName: String,
        bundleID: String,
        appURL: URL,
        currentVersion: String,
        currentBuild: String? = nil,
        availableVersion: String? = nil,
        channel: AppUpdateChannel,
        feedURL: URL? = nil,
        downloadOrReleaseURL: URL? = nil,
        caskToken: String? = nil,
        releaseNotesSummary: String? = nil
    ) {
        self.id = appURL.path
        self.appName = appName
        self.bundleID = bundleID
        self.appURL = appURL
        self.currentVersion = currentVersion
        self.currentBuild = currentBuild
        self.availableVersion = availableVersion
        self.channel = channel
        self.feedURL = feedURL
        self.downloadOrReleaseURL = downloadOrReleaseURL
        self.caskToken = caskToken
        self.releaseNotesSummary = releaseNotesSummary
    }

    public var isUpdateAvailable: Bool {
        guard let availableVersion, !availableVersion.isEmpty else { return false }
        return AppUpdaterScanner.isNewerVersion(candidate: availableVersion, current: currentVersion)
    }

    public var safetyReason: String {
        switch channel {
        case .appcastFeed:
            return "Check-only by default via the app's official HTTPS release feed; nothing installs automatically."
        case .homebrewCask:
            return "Managed by your local Homebrew Caskroom; preview updates first or upgrade on demand."
        case .appStore:
            return "Managed and code-signed through the macOS App Store."
        case .manual:
            return "No public update feed declared in Info.plist; update directly from the developer when needed."
        }
    }
}

public struct AppcastFeedEntry: Sendable, Equatable {
    public let shortVersion: String?
    public let buildVersion: String?
    public let releaseNotes: String?
    public let downloadURL: URL?

    public var displayVersion: String? {
        if let short = shortVersion, !short.isEmpty { return short }
        if let build = buildVersion, !build.isEmpty { return build }
        return nil
    }
}

public struct BrewOutdatedCask: Sendable, Equatable {
    public let token: String
    public let installedVersions: [String]
    public let currentVersion: String
}

/// Opt-in application update inspector for non-App-Store macOS applications.
/// Local inventory runs 100% offline. Network queries ONLY execute when `optInNetworkConsent` is explicitly `true`.
public struct AppUpdaterScanner: Sendable {
    public static let optInDefaultsKey = "clearmymac.updater.optInNetwork"

    public init() {}

    // MARK: - 100% Offline Local Inventory

    public func scanLocalInventory(
        applicationDirectories: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        ],
        caskroomDirectories: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/Caskroom", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/Caskroom", isDirectory: true)
        ]
    ) -> [AppUpdateCandidate] {
        let fm = FileManager.default
        let caskMap = discoverInstalledCaskTokens(in: caskroomDirectories)
        var candidates: [AppUpdateCandidate] = []
        var seenPaths = Set<String>()

        for dir in applicationDirectories {
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in items where url.pathExtension.lowercased() == "app" {
                let canonical = url.standardizedFileURL.path
                guard seenPaths.insert(canonical).inserted else { continue }
                let infoURL = url.appendingPathComponent("Contents/Info.plist")
                guard let dict = NSDictionary(contentsOf: infoURL) as? [String: Any] else { continue }

                let bundleID = (dict["CFBundleIdentifier"] as? String) ?? url.deletingPathExtension().lastPathComponent
                if bundleID.hasPrefix("com.apple.") { continue }

                let name = (dict["CFBundleDisplayName"] as? String)
                    ?? (dict["CFBundleName"] as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                let shortVersion = (dict["CFBundleShortVersionString"] as? String)
                    ?? (dict["CFBundleVersion"] as? String)
                    ?? "0"
                let buildVersion = dict["CFBundleVersion"] as? String

                let receiptURL = url.appendingPathComponent("Contents/_MASReceipt/receipt")
                let isAppStore = fm.fileExists(atPath: receiptURL.path)

                let feedURL: URL? = {
                    guard let raw = dict["SUFeedURL"] as? String,
                          let parsed = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
                          parsed.scheme?.lowercased() == "https" else {
                        return nil
                    }
                    return parsed
                }()

                let normalizedName = Self.normalizeToken(name)
                let matchedCask = caskMap[normalizedName] ?? caskMap[Self.normalizeToken(url.deletingPathExtension().lastPathComponent)]

                let channel: AppUpdateChannel
                if isAppStore {
                    channel = .appStore
                } else if matchedCask != nil {
                    channel = .homebrewCask
                } else if feedURL != nil {
                    channel = .appcastFeed
                } else {
                    channel = .manual
                }

                candidates.append(
                    AppUpdateCandidate(
                        appName: name,
                        bundleID: bundleID,
                        appURL: url,
                        currentVersion: shortVersion,
                        currentBuild: buildVersion,
                        availableVersion: nil,
                        channel: channel,
                        feedURL: feedURL,
                        downloadOrReleaseURL: nil,
                        caskToken: matchedCask,
                        releaseNotesSummary: nil
                    )
                )
            }
        }

        return candidates.sorted { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
    }

    // MARK: - Opt-In Network Check (Check Without Installing)

    public struct OptInConsentRequiredError: LocalizedError {
        public var errorDescription: String? {
            "Network update checking is off by default. Enable Opt-In App Update Checks first."
        }
    }

    public func checkUpdates(
        for inventory: [AppUpdateCandidate],
        optInNetworkConsent: Bool,
        sink: ProgressSink? = nil
    ) async throws -> [AppUpdateCandidate] {
        guard optInNetworkConsent else {
            throw OptInConsentRequiredError()
        }

        await sink?.report(0.08, "Checking local Homebrew Cask updates…")
        let outdatedCasks = await fetchOutdatedBrewCasks()
        let outdatedByToken = Dictionary(uniqueKeysWithValues: outdatedCasks.map { ($0.token.lowercased(), $0) })

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 7
        config.timeoutIntervalForResource = 10
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config)

        var updated: [AppUpdateCandidate] = []
        updated.reserveCapacity(inventory.count)

        let total = max(inventory.count, 1)
        for (idx, item) in inventory.enumerated() {
            if Task.isCancelled { break }
            await sink?.report(0.15 + (Double(idx) / Double(total)) * 0.80, "Checking \(item.appName)…")

            if let token = item.caskToken?.lowercased(), let brewHit = outdatedByToken[token] {
                updated.append(
                    AppUpdateCandidate(
                        appName: item.appName,
                        bundleID: item.bundleID,
                        appURL: item.appURL,
                        currentVersion: item.currentVersion,
                        currentBuild: item.currentBuild,
                        availableVersion: brewHit.currentVersion,
                        channel: .homebrewCask,
                        feedURL: item.feedURL,
                        downloadOrReleaseURL: nil,
                        caskToken: item.caskToken,
                        releaseNotesSummary: "Update available via Homebrew Cask (\(item.currentVersion) → \(brewHit.currentVersion))."
                    )
                )
                continue
            }

            if let feedURL = item.feedURL, item.channel == .appcastFeed {
                if let entry = await fetchAppcastEntry(from: feedURL, session: session),
                   let latest = entry.displayVersion {
                    updated.append(
                        AppUpdateCandidate(
                            appName: item.appName,
                            bundleID: item.bundleID,
                            appURL: item.appURL,
                            currentVersion: item.currentVersion,
                            currentBuild: item.currentBuild,
                            availableVersion: latest,
                            channel: .appcastFeed,
                            feedURL: feedURL,
                            downloadOrReleaseURL: entry.downloadURL ?? feedURL,
                            caskToken: item.caskToken,
                            releaseNotesSummary: entry.releaseNotes
                        )
                    )
                    continue
                }
            }

            updated.append(item)
        }

        await sink?.report(1.0, "Update check complete")
        return updated.sorted { lhs, rhs in
            if lhs.isUpdateAvailable != rhs.isUpdateAvailable {
                return lhs.isUpdateAvailable && !rhs.isUpdateAvailable
            }
            return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
        }
    }

    // MARK: - Parsers & Version Comparison (Pure & Unit-Tested)

    public static func isNewerVersion(candidate: String, current: String) -> Bool {
        let cleanCandidate = sanitizeVersion(candidate)
        let cleanCurrent = sanitizeVersion(current)
        if cleanCandidate == cleanCurrent { return false }

        let candParts = cleanCandidate.split(whereSeparator: { $0 == "." || $0 == "-" })
        let currParts = cleanCurrent.split(whereSeparator: { $0 == "." || $0 == "-" })
        let count = max(candParts.count, currParts.count)

        for i in 0..<count {
            let aSub = i < candParts.count ? String(candParts[i]) : "0"
            let bSub = i < currParts.count ? String(currParts[i]) : "0"
            if let aInt = Int(aSub), let bInt = Int(bSub) {
                if aInt != bInt { return aInt > bInt }
            } else if aSub != bSub {
                return aSub.localizedStandardCompare(bSub) == .orderedDescending
            }
        }
        return false
    }

    private static func sanitizeVersion(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        if let comma = trimmed.firstIndex(of: ",") {
            trimmed = String(trimmed[..<comma])
        }
        return trimmed
    }

    public static func parseAppcastXML(_ data: Data) -> AppcastFeedEntry? {
        let delegate = AppcastXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        guard parser.parse() || !delegate.entries.isEmpty else { return nil }
        return delegate.entries.max { lhs, rhs in
            let lv = lhs.displayVersion ?? "0"
            let rv = rhs.displayVersion ?? "0"
            return isNewerVersion(candidate: rv, current: lv)
        }
    }

    public static func parseBrewOutdatedJSON(_ data: Data) -> [BrewOutdatedCask] {
        struct Root: Decodable {
            struct CaskItem: Decodable {
                let name: String
                let installed_versions: [String]?
                let current_version: String?

                enum CodingKeys: String, CodingKey {
                    case name
                    case installed_versions
                    case current_version
                }

                init(from decoder: Decoder) throws {
                    let container = try decoder.container(keyedBy: CodingKeys.self)
                    self.name = try container.decode(String.self, forKey: .name)
                    if let arr = try? container.decode([String].self, forKey: .installed_versions) {
                        self.installed_versions = arr
                    } else if let single = try? container.decode(String.self, forKey: .installed_versions) {
                        self.installed_versions = [single]
                    } else {
                        self.installed_versions = nil
                    }
                    self.current_version = try? container.decode(String.self, forKey: .current_version)
                }
            }
            let casks: [CaskItem]?
        }

        guard let decoded = try? JSONDecoder().decode(Root.self, from: data),
              let casks = decoded.casks else { return [] }
        return casks.compactMap { item in
            guard let latest = item.current_version, !latest.isEmpty else { return nil }
            return BrewOutdatedCask(
                token: item.name,
                installedVersions: item.installed_versions ?? [],
                currentVersion: latest
            )
        }
    }

    // MARK: - Helpers

    private func fetchAppcastEntry(from url: URL, session: URLSession) async -> AppcastFeedEntry? {
        var req = URLRequest(url: url)
        req.setValue("ClearMyMac/0.2 (macOS; Opt-In Update Check)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              data.count <= 2_000_000 else {
            return nil
        }
        return Self.parseAppcastXML(data)
    }

    private func fetchOutdatedBrewCasks() async -> [BrewOutdatedCask] {
        guard let brewPath = Self.findBrewExecutable() else { return [] }
        return await Task.detached(priority: .utility) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: brewPath)
            proc.arguments = ["outdated", "--cask", "--json=v2"]
            var env = ProcessInfo.processInfo.environment
            env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
            env["HOMEBREW_NO_ANALYTICS"] = "1"
            proc.environment = env
            let out = Pipe()
            proc.standardOutput = out
            proc.standardError = Pipe()
            do {
                try proc.run()
                let data = out.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                return Self.parseBrewOutdatedJSON(data)
            } catch {
                return []
            }
        }.value
    }

    public static func findBrewExecutable() -> String? {
        for candidate in ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"] {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    public static func upgradeBrewCask(token: String) async -> (ok: Bool, message: String) {
        let safeToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !safeToken.isEmpty,
              safeToken.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "@" }) else {
            return (false, "Invalid Homebrew Cask identifier.")
        }
        guard let brewPath = findBrewExecutable() else {
            return (false, "Homebrew is not installed on this Mac.")
        }
        return await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: brewPath)
            proc.arguments = ["upgrade", "--cask", safeToken]
            var env = ProcessInfo.processInfo.environment
            env["HOMEBREW_NO_ANALYTICS"] = "1"
            proc.environment = env
            let out = Pipe()
            let err = Pipe()
            proc.standardOutput = out
            proc.standardError = err
            do {
                try proc.run()
                proc.waitUntilExit()
                if proc.terminationStatus == 0 {
                    return (true, "Upgraded \(safeToken) via Homebrew Cask.")
                }
                let errText = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "brew upgrade exited with code \(proc.terminationStatus)."
                return (false, errText.trimmingCharacters(in: .whitespacesAndNewlines))
            } catch {
                return (false, error.localizedDescription)
            }
        }.value
    }

    private func discoverInstalledCaskTokens(in roots: [URL]) -> [String: String] {
        var map: [String: String] = [:]
        let fm = FileManager.default
        for root in roots {
            guard let tokens = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            for token in tokens where !token.hasPrefix(".") {
                map[Self.normalizeToken(token)] = token
            }
        }
        return map
    }

    private static func normalizeToken(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

private final class AppcastXMLDelegate: NSObject, XMLParserDelegate {
    var entries: [AppcastFeedEntry] = []

    private var insideItem = false
    private var currentElement = ""
    private var textBuffer = ""

    private var itemShortVersion: String?
    private var itemBuildVersion: String?
    private var itemTitle: String?
    private var itemDescription: String?
    private var itemDownloadURL: URL?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let lower = elementName.lowercased()
        currentElement = lower
        textBuffer = ""

        if lower == "item" {
            insideItem = true
            itemShortVersion = nil
            itemBuildVersion = nil
            itemTitle = nil
            itemDescription = nil
            itemDownloadURL = nil
            return
        }

        guard insideItem else { return }
        if lower == "enclosure" {
            for (k, v) in attributeDict {
                let key = k.lowercased()
                if key.hasSuffix("shortversionstring") {
                    itemShortVersion = v
                } else if key == "sparkle:version" || key.hasSuffix(":version") {
                    itemBuildVersion = v
                } else if key == "url", let parsed = URL(string: v) {
                    itemDownloadURL = parsed
                }
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard insideItem else { return }
        textBuffer.append(string)
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard insideItem, let text = String(data: CDATABlock, encoding: .utf8) else { return }
        textBuffer.append(text)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lower = elementName.lowercased()
        guard insideItem else { return }

        let trimmed = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if lower.hasSuffix("shortversionstring"), !trimmed.isEmpty {
            itemShortVersion = trimmed
        } else if lower == "sparkle:version" || lower.hasSuffix(":version"), !trimmed.isEmpty {
            itemBuildVersion = trimmed
        } else if lower == "description", !trimmed.isEmpty {
            itemDescription = Self.stripHTML(trimmed)
        } else if lower == "title", !trimmed.isEmpty {
            itemTitle = Self.stripHTML(trimmed)
        } else if lower == "item" {
            insideItem = false
            if itemShortVersion != nil || itemBuildVersion != nil {
                entries.append(
                    AppcastFeedEntry(
                        shortVersion: itemShortVersion,
                        buildVersion: itemBuildVersion,
                        releaseNotes: itemDescription ?? itemTitle,
                        downloadURL: itemDownloadURL
                    )
                )
            }
        }
        textBuffer = ""
    }

    private static func stripHTML(_ html: String) -> String {
        let withoutTags = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let squashed = withoutTags
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if squashed.count > 180 {
            return String(squashed.prefix(177)) + "…"
        }
        return squashed
    }
}
