import Foundation
import SQLite3
import ScanningCore

public enum PushRiskLevel: String, Codable, Sendable, Comparable {
    case standard = "Allowed"
    case suspicious = "Suspicious"
    case highRisk = "High Risk"

    private var rank: Int {
        switch self {
        case .standard: return 0
        case .suspicious: return 1
        case .highRisk: return 2
        }
    }

    public static func < (lhs: PushRiskLevel, rhs: PushRiskLevel) -> Bool {
        lhs.rank < rhs.rank
    }
}

public enum PushPermissionStoreKind: String, Codable, Sendable {
    case chromiumPreferences
    case firefoxSQLite
    case safariPlist
}

public struct BrowserPushPermission: Identifiable, Hashable, Sendable {
    public let browser: BrowserKind
    public let profileName: String
    public let origin: String
    public let rawKey: String
    public let storeURL: URL
    public let storeKind: PushPermissionStoreKind
    public let risk: PushRiskLevel
    public let riskReason: String

    public init(
        browser: BrowserKind,
        profileName: String,
        origin: String,
        rawKey: String,
        storeURL: URL,
        storeKind: PushPermissionStoreKind,
        risk: PushRiskLevel,
        riskReason: String
    ) {
        self.browser = browser
        self.profileName = profileName
        self.origin = origin
        self.rawKey = rawKey
        self.storeURL = storeURL
        self.storeKind = storeKind
        self.risk = risk
        self.riskReason = riskReason
    }

    public var id: String { "\(storeURL.path)::\(rawKey)" }

    public var displayHost: String {
        if let url = URL(string: origin), let host = url.host, !host.isEmpty {
            return host
        }
        return origin
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/,*"))
    }
}

public struct BrowserHijackPolicy: Identifiable, Hashable, Sendable {
    public let browserName: String
    public let key: String
    public let valueSummary: String
    public let plistURL: URL

    public init(browserName: String, key: String, valueSummary: String, plistURL: URL) {
        self.browserName = browserName
        self.key = key
        self.valueSummary = valueSummary
        self.plistURL = plistURL
    }

    public var id: String { "\(plistURL.path)::\(key)" }
}

public struct BrowserPushScanResults: Sendable {
    public let permissions: [BrowserPushPermission]
    public let hijackPolicies: [BrowserHijackPolicy]
    public let safariNeedsAccess: Bool

    public init(
        permissions: [BrowserPushPermission],
        hijackPolicies: [BrowserHijackPolicy] = [],
        safariNeedsAccess: Bool = false
    ) {
        self.permissions = permissions
        self.hijackPolicies = hijackPolicies
        self.safariNeedsAccess = safariNeedsAccess
    }

    public var highRiskCount: Int {
        permissions.filter { $0.risk >= .suspicious }.count
    }
}

public struct BrowserPushScanner: Sendable {
    public init() {}

    private static let scarewareTokens: [String] = [
        "virus", "infected", "trojan", "malware", "spyware", "adware",
        "security-alert", "securityalert", "system-alert", "pc-clean", "mac-clean",
        "device-protect", "antivirus", "renew-protection", "captcha", "verify-human",
        "human-check", "robot-check", "allow-notify", "push-news", "prize", "winner",
        "giveaway", "sweepstakes", "jackpot", "casino", "bonus-spin", "crypto-claim"
    ]

    private static let highAbuseTLDs: Set<String> = [
        "xyz", "top", "click", "buzz", "loan", "work", "gq", "tk", "cf", "ml", "ga",
        "icu", "cam", "rest", "fit", "monster", "quest", "sbs", "cfd", "cyou", "shop"
    ]

    public static func evaluateRisk(for origin: String) -> (level: PushRiskLevel, reason: String) {
        let lowered = origin.lowercased()
        let host: String = {
            if let parsed = URL(string: lowered), let h = parsed.host, !h.isEmpty { return h }
            let stripped = lowered
                .replacingOccurrences(of: "https://", with: "")
                .replacingOccurrences(of: "http://", with: "")
            return stripped.split(separator: "/").first.map(String.init) ?? stripped
        }()

        var reasons: [String] = []
        var score = 0

        if lowered.hasPrefix("http://") && !host.hasPrefix("localhost") && !host.hasPrefix("127.") {
            score += 2
            reasons.append("Unencrypted HTTP push origin")
        }

        if let matchedToken = scarewareTokens.first(where: { host.contains($0) }) {
            score += 3
            reasons.append("Scareware / captcha-trap domain keyword (\(matchedToken))")
        }

        let parts = host.split(separator: ".").map(String.init)
        if let tld = parts.last, highAbuseTLDs.contains(tld) {
            score += 2
            reasons.append("High-abuse push-spam TLD (.\(tld))")
        }

        // Subdomain randomization check (e.g., s83k29a1.news-push-14.com)
        if let firstLabel = parts.first, parts.count >= 3 {
            let digits = firstLabel.filter(\.isNumber).count
            if firstLabel.count >= 10 && digits >= 4 {
                score += 2
                reasons.append("Randomized subdomain pattern")
            }
        }

        // Raw IPv4 host
        if parts.count == 4 && parts.allSatisfy({ Int($0) != nil }) && !host.hasPrefix("127.") {
            score += 3
            reasons.append("Raw IP address push subscription")
        }

        if score >= 3 {
            return (.highRisk, reasons.joined(separator: " · "))
        } else if score >= 1 {
            return (.suspicious, reasons.joined(separator: " · "))
        } else {
            return (.standard, "Allowed website push notifications")
        }
    }

    public func scan(
        sink: ProgressSink,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) async -> BrowserPushScanResults {
        var found: [BrowserPushPermission] = []
        var safariNeedsAccess = false
        let browsers = BrowserKind.allCases
        let totalSteps = Double(browsers.count + 1)

        for (index, browser) in browsers.enumerated() {
            await sink.report(Double(index) / totalSteps, "Auditing \(browser.rawValue) push permissions…")
            switch browser {
            case .safari:
                let (items, needsAccess) = Self.scanSafari(home: home)
                found.append(contentsOf: items)
                if needsAccess { safariNeedsAccess = true }
            case .firefox:
                for sub in browser.supportSubdirectories {
                    let root = Self.expand(sub, home: home)
                    found.append(contentsOf: Self.scanFirefoxProfiles(at: root))
                }
            default:
                for sub in browser.supportSubdirectories {
                    let root = Self.expand(sub, home: home)
                    found.append(contentsOf: Self.scanChromiumRoot(at: root, browser: browser))
                }
            }
        }

        await sink.report(Double(browsers.count) / totalSteps, "Checking browser policy overrides…")
        let policies = Self.scanHijackPolicies(home: home)

        await sink.report(1.0, "Web push audit complete")
        let sorted = found.sorted {
            if $0.risk != $1.risk { return $0.risk > $1.risk }
            if $0.browser.rawValue != $1.browser.rawValue { return $0.browser.rawValue < $1.browser.rawValue }
            return $0.displayHost < $1.displayHost
        }
        return BrowserPushScanResults(
            permissions: sorted,
            hijackPolicies: policies,
            safariNeedsAccess: safariNeedsAccess
        )
    }

    private static func expand(_ raw: String, home: URL) -> URL {
        if raw.hasPrefix("~/") {
            return home.appendingPathComponent(String(raw.dropFirst(2)))
        }
        return URL(fileURLWithPath: raw)
    }

    public static func scanChromiumRoot(at root: URL, browser: BrowserKind) -> [BrowserPushPermission] {
        let fm = FileManager.default
        var profiles: [URL] = []

        // Opera stores Preferences directly in its support root; standard Chromium uses Default / Profile *
        let directPrefs = root.appendingPathComponent("Preferences")
        if fm.fileExists(atPath: directPrefs.path) {
            profiles.append(root)
        }
        if let children = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for child in children where child.lastPathComponent == "Default" || child.lastPathComponent.hasPrefix("Profile ") {
                if fm.fileExists(atPath: child.appendingPathComponent("Preferences").path) {
                    profiles.append(child)
                }
            }
        }

        var results: [BrowserPushPermission] = []
        for profileDir in profiles {
            let prefsURL = profileDir.appendingPathComponent("Preferences")
            results.append(contentsOf: parseChromiumPreferences(
                at: prefsURL,
                browser: browser,
                profileName: profileDir == root ? "Default" : profileDir.lastPathComponent
            ))
        }
        return results
    }

    public static func parseChromiumPreferences(
        at prefsURL: URL,
        browser: BrowserKind,
        profileName: String = "Default"
    ) -> [BrowserPushPermission] {
        guard let data = try? Data(contentsOf: prefsURL),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let profile = root["profile"] as? [String: Any],
              let contentSettings = profile["content_settings"] as? [String: Any],
              let exceptions = contentSettings["exceptions"] as? [String: Any],
              let notifications = exceptions["notifications"] as? [String: Any] else {
            return []
        }

        var items: [BrowserPushPermission] = []
        for (rawKey, rawValue) in notifications {
            guard rawKey != "*", !rawKey.hasPrefix("*,") else { continue }
            guard let entry = rawValue as? [String: Any] else { continue }
            let setting: Int? = (entry["setting"] as? Int) ?? (entry["setting"] as? NSNumber)?.intValue
            // In Chromium content settings: 1 = ALLOW, 2 = BLOCK, 3 = ASK
            guard setting == 1 else { continue }
            let primaryOrigin = rawKey.split(separator: ",").first.map(String.init) ?? rawKey
            let (risk, reason) = evaluateRisk(for: primaryOrigin)
            items.append(BrowserPushPermission(
                browser: browser,
                profileName: profileName,
                origin: primaryOrigin,
                rawKey: rawKey,
                storeURL: prefsURL,
                storeKind: .chromiumPreferences,
                risk: risk,
                riskReason: reason
            ))
        }
        return items
    }

    public static func scanFirefoxProfiles(at profilesRoot: URL) -> [BrowserPushPermission] {
        let fm = FileManager.default
        guard let profiles = try? fm.contentsOfDirectory(at: profilesRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return []
        }
        var items: [BrowserPushPermission] = []
        for profile in profiles {
            let dbURL = profile.appendingPathComponent("permissions.sqlite")
            guard fm.fileExists(atPath: dbURL.path) else { continue }
            items.append(contentsOf: parseFirefoxPermissionsDB(at: dbURL, profileName: profile.lastPathComponent))
        }
        return items
    }

    public static func parseFirefoxPermissionsDB(
        at dbURL: URL,
        profileName: String = "default"
    ) -> [BrowserPushPermission] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            return []
        }
        defer { sqlite3_close(db) }

        let sql = "SELECT origin, type FROM moz_perms WHERE type IN ('desktop-notification', 'push') AND permission = 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }

        var seen = Set<String>()
        var items: [BrowserPushPermission] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let cOrigin = sqlite3_column_text(stmt, 0) else { continue }
            let rawOrigin = String(cString: cOrigin)
            // Firefox sometimes appends ^userContextId=1 for container tabs
            let cleanOrigin = rawOrigin.split(separator: "^").first.map(String.init) ?? rawOrigin
            guard seen.insert(rawOrigin).inserted else { continue }
            let (risk, reason) = evaluateRisk(for: cleanOrigin)
            items.append(BrowserPushPermission(
                browser: .firefox,
                profileName: profileName,
                origin: cleanOrigin,
                rawKey: rawOrigin,
                storeURL: dbURL,
                storeKind: .firefoxSQLite,
                risk: risk,
                riskReason: reason
            ))
        }
        return items
    }

    public static func scanSafari(home: URL) -> ([BrowserPushPermission], Bool) {
        let fm = FileManager.default
        let safariDir = home.appendingPathComponent("Library/Safari")
        guard fm.fileExists(atPath: safariDir.path) else { return ([], false) }

        // Check read access to ~/Library/Safari (TCC protected unless Full Disk Access granted)
        if (try? fm.contentsOfDirectory(atPath: safariDir.path)) == nil {
            return ([], true)
        }

        let candidates = [
            safariDir.appendingPathComponent("UserNotificationPermissions.plist"),
            safariDir.appendingPathComponent("RemoteNotifications/Permissions.plist"),
        ]
        var results: [BrowserPushPermission] = []
        for plistURL in candidates where fm.fileExists(atPath: plistURL.path) {
            results.append(contentsOf: parseSafariNotificationPlist(at: plistURL))
        }
        return (results, false)
    }

    public static func parseSafariNotificationPlist(at plistURL: URL) -> [BrowserPushPermission] {
        guard let data = try? Data(contentsOf: plistURL),
              let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else {
            return []
        }
        var items: [BrowserPushPermission] = []
        for (rawKey, rawVal) in dict {
            let isAllowed: Bool = {
                if let sub = rawVal as? [String: Any] {
                    if let perm = sub["Permission"] as? Int { return perm == 1 }
                    if let allow = sub["Allow"] as? Bool { return allow }
                    if let allowNum = sub["Allow"] as? Int { return allowNum == 1 }
                    if let remoteAllowed = sub["RemoteNotificationsAllowed"] as? Bool { return remoteAllowed }
                } else if let num = rawVal as? Int {
                    return num == 1
                } else if let flag = rawVal as? Bool {
                    return flag
                }
                return false
            }()
            guard isAllowed else { continue }
            let (risk, reason) = evaluateRisk(for: rawKey)
            items.append(BrowserPushPermission(
                browser: .safari,
                profileName: "Safari",
                origin: rawKey,
                rawKey: rawKey,
                storeURL: plistURL,
                storeKind: .safariPlist,
                risk: risk,
                riskReason: reason
            ))
        }
        return items
    }

    public static func scanHijackPolicies(home: URL) -> [BrowserHijackPolicy] {
        let watchedKeys = [
            "HomepageLocation", "RestoreOnStartupURLs", "DefaultSearchProviderSearchURL",
            "DefaultSearchProviderName", "ExtensionInstallForcelist", "NewTabPageLocation"
        ]
        let targets: [(String, URL)] = [
            ("Google Chrome (Managed)", URL(fileURLWithPath: "/Library/Managed Preferences/com.google.Chrome.plist")),
            ("Google Chrome (User Policy)", home.appendingPathComponent("Library/Preferences/com.google.Chrome.plist")),
            ("Brave (Managed)", URL(fileURLWithPath: "/Library/Managed Preferences/com.brave.Browser.plist")),
            ("Microsoft Edge (Managed)", URL(fileURLWithPath: "/Library/Managed Preferences/com.microsoft.edgemac.plist")),
            ("Firefox (Managed)", URL(fileURLWithPath: "/Library/Managed Preferences/org.mozilla.firefox.plist")),
            ("Safari (Managed)", URL(fileURLWithPath: "/Library/Managed Preferences/com.apple.Safari.plist")),
        ]

        var findings: [BrowserHijackPolicy] = []
        for (browserName, plistURL) in targets {
            guard let data = try? Data(contentsOf: plistURL),
                  let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else {
                continue
            }
            for key in watchedKeys {
                guard let val = dict[key] else { continue }
                let summary = String(describing: val)
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !summary.isEmpty {
                    findings.append(BrowserHijackPolicy(
                        browserName: browserName,
                        key: key,
                        valueSummary: String(summary.prefix(140)),
                        plistURL: plistURL
                    ))
                }
            }
        }
        return findings
    }
}

public enum BrowserPushCleaner {
    public struct Outcome: Sendable {
        public let revokedCount: Int
        public let failedCount: Int
        public let backupDirectory: URL?

        public init(revokedCount: Int, failedCount: Int, backupDirectory: URL?) {
            self.revokedCount = revokedCount
            self.failedCount = failedCount
            self.backupDirectory = backupDirectory
        }
    }

    public static func revoke(
        _ permissions: [BrowserPushPermission],
        backupRoot: URL? = nil
    ) -> Outcome {
        guard !permissions.isEmpty else {
            return Outcome(revokedCount: 0, failedCount: 0, backupDirectory: nil)
        }

        let fm = FileManager.default
        let resolvedBackupDir: URL = backupRoot ?? fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/ClearMyMac/Backups/BrowserPush")
        try? fm.createDirectory(at: resolvedBackupDir, withIntermediateDirectories: true)

        let timestamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")

        let grouped = Dictionary(grouping: permissions, by: \.storeURL)
        var revoked = 0
        var failed = 0

        for (storeURL, items) in grouped {
            guard let first = items.first else { continue }
            // Create safety backup before modifying any profile file
            let safeBrowser = first.browser.rawValue.replacingOccurrences(of: " ", with: "_")
            let safeProfile = first.profileName.replacingOccurrences(of: " ", with: "_")
            let backupFile = resolvedBackupDir.appendingPathComponent(
                "\(timestamp)-\(safeBrowser)-\(safeProfile)-\(storeURL.lastPathComponent)"
            )
            try? fm.copyItem(at: storeURL, to: backupFile)

            switch first.storeKind {
            case .chromiumPreferences:
                let count = revokeChromium(at: storeURL, keys: Set(items.map(\.rawKey)))
                revoked += count
                failed += max(0, items.count - count)
            case .firefoxSQLite:
                let count = revokeFirefox(at: storeURL, origins: items.map(\.rawKey))
                revoked += count
                failed += max(0, items.count - count)
            case .safariPlist:
                let count = revokeSafari(at: storeURL, keys: Set(items.map(\.rawKey)))
                revoked += count
                failed += max(0, items.count - count)
            }
        }

        return Outcome(revokedCount: revoked, failedCount: failed, backupDirectory: resolvedBackupDir)
    }

    private static func revokeChromium(at prefsURL: URL, keys: Set<String>) -> Int {
        guard let data = try? Data(contentsOf: prefsURL),
              var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var profile = root["profile"] as? [String: Any],
              var contentSettings = profile["content_settings"] as? [String: Any],
              var exceptions = contentSettings["exceptions"] as? [String: Any],
              var notifications = exceptions["notifications"] as? [String: Any] else {
            return 0
        }

        var changed = 0
        for key in keys {
            if var entry = notifications[key] as? [String: Any] {
                // Setting 2 = explicitly BLOCKED so the site cannot prompt again either
                entry["setting"] = 2
                notifications[key] = entry
                changed += 1
            }
        }
        guard changed > 0 else { return 0 }

        exceptions["notifications"] = notifications
        contentSettings["exceptions"] = exceptions
        profile["content_settings"] = contentSettings
        root["profile"] = profile

        guard let outData = try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys]) else {
            return 0
        }
        do {
            try outData.write(to: prefsURL, options: [.atomic])
            return changed
        } catch {
            return 0
        }
    }

    private static func revokeFirefox(at dbURL: URL, origins: [String]) -> Int {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            if let db { sqlite3_close(db) }
            return 0
        }
        defer { sqlite3_close(db) }

        let sql = "UPDATE moz_perms SET permission = 2 WHERE origin = ? AND type IN ('desktop-notification', 'push');"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }

        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        var changed = 0
        for origin in origins {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            _ = origin.withCString { cStr in
                sqlite3_bind_text(stmt, 1, cStr, -1, transient)
            }
            if sqlite3_step(stmt) == SQLITE_DONE && sqlite3_changes(db) > 0 {
                changed += 1
            }
        }
        return changed
    }

    private static func revokeSafari(at plistURL: URL, keys: Set<String>) -> Int {
        guard let data = try? Data(contentsOf: plistURL) else { return 0 }
        var format = PropertyListSerialization.PropertyListFormat.binary
        guard var dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: &format)) as? [String: Any] else {
            return 0
        }

        var changed = 0
        for key in keys where dict[key] != nil {
            if var sub = dict[key] as? [String: Any] {
                if sub["Permission"] != nil { sub["Permission"] = 0 }
                if sub["Allow"] != nil { sub["Allow"] = false }
                if sub["RemoteNotificationsAllowed"] != nil { sub["RemoteNotificationsAllowed"] = false }
                dict[key] = sub
            } else {
                dict.removeValue(forKey: key)
            }
            changed += 1
        }
        guard changed > 0,
              let outData = try? PropertyListSerialization.data(fromPropertyList: dict, format: format, options: 0) else {
            return 0
        }
        do {
            try outData.write(to: plistURL, options: [.atomic])
            return changed
        } catch {
            return 0
        }
    }
}
