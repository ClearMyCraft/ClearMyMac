import Foundation
import SystemConfiguration
import ScanningCore

public enum PersistenceSeverity: Int, Comparable, Sendable, Codable, Hashable {
    case info = 0
    case review = 1
    case highRisk = 2

    public static func < (lhs: PersistenceSeverity, rhs: PersistenceSeverity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var label: String {
        switch self {
        case .info: return "Info"
        case .review: return "Review"
        case .highRisk: return "High Risk"
        }
    }
}

public enum PersistenceSurface: String, Sendable, Codable, Hashable {
    case userLaunchAgent = "User LaunchAgent"
    case systemLaunchAgent = "System LaunchAgent"
    case systemLaunchDaemon = "System LaunchDaemon"
    case browserPolicy = "Browser Policy Override"
    case networkProxy = "System Proxy / PAC"
    case configProfile = "Configuration Profile"
}

public struct PersistenceFinding: Identifiable, Sendable, Hashable {
    public let id: String
    public let title: String
    public let surface: PersistenceSurface
    public let severity: PersistenceSeverity
    public let path: URL?
    public let ruleID: String
    public let flagReason: String
    public let safetyNote: String
    public let canMoveToTrash: Bool

    public init(
        id: String? = nil,
        title: String,
        surface: PersistenceSurface,
        severity: PersistenceSeverity,
        path: URL?,
        ruleID: String,
        flagReason: String,
        safetyNote: String,
        canMoveToTrash: Bool
    ) {
        self.id = id ?? "\(ruleID):\(path?.path ?? title)"
        self.title = title
        self.surface = surface
        self.severity = severity
        self.path = path
        self.ruleID = ruleID
        self.flagReason = flagReason
        self.safetyNote = safetyNote
        self.canMoveToTrash = canMoveToTrash
    }
}

/// 100% offline, transparent, rule-based macOS persistence and adware auditor.
/// Flags suspicious LaunchAgents/Daemons, browser policy overrides, PAC/proxy hijacks, and configuration profiles
/// with an explicit plain-language explanation for every rule triggered.
public struct AdwarePersistenceScanner: Sendable {
    public init() {}

    public func scan(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        includeSystemRoots: Bool = true
    ) -> [PersistenceFinding] {
        var findings: [PersistenceFinding] = []
        let fm = FileManager.default

        let userAgentsDir = homeDirectory.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        findings.append(contentsOf: scanLaunchDirectory(userAgentsDir, surface: .userLaunchAgent, userWritable: true))

        if includeSystemRoots {
            findings.append(contentsOf: scanLaunchDirectory(
                URL(fileURLWithPath: "/Library/LaunchAgents", isDirectory: true),
                surface: .systemLaunchAgent,
                userWritable: false
            ))
            findings.append(contentsOf: scanLaunchDirectory(
                URL(fileURLWithPath: "/Library/LaunchDaemons", isDirectory: true),
                surface: .systemLaunchDaemon,
                userWritable: false
            ))
        }

        // Browser Managed Preferences & local policy plists
        var policyDirs: [URL] = [
            homeDirectory.appendingPathComponent("Library/Preferences", isDirectory: true)
        ]
        if includeSystemRoots {
            policyDirs.append(URL(fileURLWithPath: "/Library/Managed Preferences", isDirectory: true))
        }

        let watchedBrowserPlists = [
            "com.google.Chrome.plist",
            "com.brave.Browser.plist",
            "com.microsoft.Edge.plist",
            "org.mozilla.firefox.plist",
            "com.apple.Safari.plist"
        ]

        for dir in policyDirs {
            for plistName in watchedBrowserPlists {
                let candidate = dir.appendingPathComponent(plistName)
                if fm.fileExists(atPath: candidate.path) {
                    let isManagedDir = dir.path.hasPrefix("/Library/Managed Preferences")
                    findings.append(contentsOf: Self.evaluateBrowserPolicyPlist(at: candidate, isSystemManaged: isManagedDir))
                }
            }
        }

        if includeSystemRoots {
            if let proxyDict = SCDynamicStoreCopyProxies(nil) as? [String: Any] {
                findings.append(contentsOf: Self.evaluateSystemProxies(proxyDict))
            }
            findings.append(contentsOf: scanConfigurationProfiles())
        }

        return findings.sorted { lhs, rhs in
            if lhs.severity != rhs.severity { return lhs.severity > rhs.severity }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    private func scanLaunchDirectory(
        _ directory: URL,
        surface: PersistenceSurface,
        userWritable: Bool
    ) -> [PersistenceFinding] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var results: [PersistenceFinding] = []
        for url in urls where url.pathExtension.lowercased() == "plist" {
            if let finding = Self.evaluateLaunchPlist(at: url, surface: surface, userWritable: userWritable) {
                results.append(finding)
            }
        }
        return results
    }

    // MARK: - Pure Rule Evaluators (Unit-Testable)

    public static func evaluateLaunchPlist(
        at url: URL,
        surface: PersistenceSurface,
        userWritable: Bool = true,
        verifyExecutableExists: Bool = true
    ) -> PersistenceFinding? {
        guard let dict = NSDictionary(contentsOf: url) as? [String: Any] else {
            return PersistenceFinding(
                title: url.lastPathComponent,
                surface: surface,
                severity: .review,
                path: url,
                ruleID: "PERSIST-MALFORMED-PLIST",
                flagReason: "Launch plist could not be parsed as valid XML/binary property list.",
                safetyNote: "Why safe: Corrupt launch plists cannot load cleanly; moving to Trash allows easy restoration if needed.",
                canMoveToTrash: userWritable
            )
        }

        let label = (dict["Label"] as? String) ?? url.deletingPathExtension().lastPathComponent
        if label.hasPrefix("com.apple.") || label.hasPrefix("com.clearmymac.") {
            return nil
        }

        var args: [String] = []
        if let prog = dict["Program"] as? String, !prog.isEmpty {
            args.append(prog)
        }
        if let progArgs = dict["ProgramArguments"] as? [String] {
            for item in progArgs where !args.contains(item) {
                args.append(item)
            }
        }

        let joinedCommand = args.joined(separator: " ")
        let lowerCommand = joinedCommand.lowercased()
        let executablePath = args.first ?? ""

        // Rule 1: Inline shell / script dropper or remote fetch in LaunchAgent
        let shellInterpreters = ["/bin/sh", "/bin/bash", "/bin/zsh", "sh", "bash", "zsh", "osascript", "python", "python3", "perl", "ruby"]
        let execBasename = URL(fileURLWithPath: executablePath).lastPathComponent.lowercased()
        let usesShellOrScript = shellInterpreters.contains(execBasename) || shellInterpreters.contains(executablePath.lowercased())
        let riskyTokens = ["curl ", "wget ", "base64", "eval ", "http://", "https://", "launchctl "]
        if usesShellOrScript && riskyTokens.contains(where: { lowerCommand.contains($0) }) {
            return PersistenceFinding(
                title: label,
                surface: surface,
                severity: .highRisk,
                path: url,
                ruleID: "PERSIST-INLINE-SCRIPT",
                flagReason: "Executes an inline script or network command (\(execBasename)) at login: \(truncateCommand(joinedCommand))",
                safetyNote: "Why safe: Legitimate apps run signed binaries from .app bundles rather than inline curl/base64 shell commands. Moves plist to Trash.",
                canMoveToTrash: userWritable && FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path)
            )
        }

        // Rule 2: Executable stored in /tmp, /var/tmp, /Users/Shared, or hidden dot-folder
        let suspiciousRoots = ["/tmp/", "/private/tmp/", "/var/tmp/", "/private/var/tmp/", "/users/shared/"]
        let hasHiddenSegment = executablePath.split(separator: "/").contains { $0.hasPrefix(".") && $0.count > 1 }
        if suspiciousRoots.contains(where: { executablePath.lowercased().hasPrefix($0) }) || hasHiddenSegment {
            return PersistenceFinding(
                title: label,
                surface: surface,
                severity: .highRisk,
                path: url,
                ruleID: "PERSIST-HIDDEN-EXEC",
                flagReason: "Launches an executable from a temporary, shared, or hidden dot-directory (\(executablePath)).",
                safetyNote: "Why safe: Persistent binaries in /tmp, /Users/Shared, or hidden folders are a classic adware persistence pattern. Moves plist to Trash.",
                canMoveToTrash: userWritable && FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path)
            )
        }

        // Rule 3: Behavioral adware/hijacker label tokens
        let lowerLabel = label.lowercased()
        let adwareTokens = ["searchhijack", "searchprotect", "adhelper", "popupsvc", "coupondaemon", "browserhelper", "proxyhelper", "toolbarhelper"]
        if let matched = adwareTokens.first(where: { lowerLabel.contains($0) || lowerCommand.contains($0) }) {
            return PersistenceFinding(
                title: label,
                surface: surface,
                severity: .highRisk,
                path: url,
                ruleID: "PERSIST-ADWARE-TOKEN",
                flagReason: "Matched known adware/search-hijack persistence signature '\(matched)' in \(url.lastPathComponent).",
                safetyNote: "Why safe: Removes only the persistence launch trigger to macOS Trash without deleting personal files.",
                canMoveToTrash: userWritable && FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path)
            )
        }

        // Rule 4: Missing / orphaned target binary on disk
        if verifyExecutableExists,
           executablePath.hasPrefix("/"),
           !FileManager.default.fileExists(atPath: executablePath) {
            return PersistenceFinding(
                title: label,
                surface: surface,
                severity: .review,
                path: url,
                ruleID: "PERSIST-ORPHAN-BINARY",
                flagReason: "Target executable no longer exists on disk (\(executablePath)) — leftover from an uninstalled app.",
                safetyNote: "Why safe: macOS launchd repeatedly fails trying to spawn this missing binary; moving the orphaned plist to Trash stops wasted retries.",
                canMoveToTrash: userWritable && FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path)
            )
        }

        // Rule 5: Aggressive sub-60-second StartInterval polling beacon
        if let interval = dict["StartInterval"] as? Int, interval > 0, interval < 60 {
            return PersistenceFinding(
                title: label,
                surface: surface,
                severity: .review,
                path: url,
                ruleID: "PERSIST-FAST-BEACON",
                flagReason: "Configured to respawn every \(interval)s (StartInterval < 60s), causing background wakeups.",
                safetyNote: "Why safe: Review whether you still use the owning application before moving its LaunchAgent to Trash.",
                canMoveToTrash: userWritable && FileManager.default.isWritableFile(atPath: url.deletingLastPathComponent().path)
            )
        }

        return nil
    }

    public static func evaluateBrowserPolicyPlist(
        at url: URL,
        isSystemManaged: Bool = false
    ) -> [PersistenceFinding] {
        guard let dict = NSDictionary(contentsOf: url) as? [String: Any] else { return [] }
        var findings: [PersistenceFinding] = []

        let watchedKeys: [(key: String, rule: String, severity: PersistenceSeverity, desc: String)] = [
            ("ExtensionInstallForcelist", "POLICY-FORCED-EXT", .highRisk, "Forces silent browser extension installation that cannot be removed inside the browser UI."),
            ("DefaultSearchProviderSearchURL", "POLICY-FORCED-SEARCH", .highRisk, "Overrides the default browser search engine URL via local device policy."),
            ("HomepageLocation", "POLICY-FORCED-HOME", .review, "Locks the browser homepage URL via managed preference."),
            ("NewTabPageLocation", "POLICY-FORCED-NEWTAB", .review, "Redirects every new browser tab to an enforced URL.")
        ]

        for entry in watchedKeys {
            if let value = dict[entry.key] {
                let preview = String(describing: value)
                    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                findings.append(
                    PersistenceFinding(
                        id: "\(entry.rule):\(url.path)",
                        title: "\(url.deletingPathExtension().lastPathComponent) · \(entry.key)",
                        surface: .browserPolicy,
                        severity: entry.severity,
                        path: url,
                        ruleID: entry.rule,
                        flagReason: "\(entry.desc) Value: \(truncateCommand(preview))",
                        safetyNote: isSystemManaged
                            ? "System-level managed policy in /Library/Managed Preferences. If this Mac is not work/school MDM-managed, inspect System Settings → General → Device Management."
                            : "Why safe: User-level preference override; review before moving or resetting browser policies.",
                        canMoveToTrash: false
                    )
                )
            }
        }
        return findings
    }

    public static func evaluateSystemProxies(_ proxyDict: [String: Any]) -> [PersistenceFinding] {
        var findings: [PersistenceFinding] = []

        if let pacEnabled = proxyDict["ProxyAutoConfigEnable"] as? Int, pacEnabled == 1,
           let pacURL = proxyDict["ProxyAutoConfigURLString"] as? String, !pacURL.isEmpty {
            findings.append(
                PersistenceFinding(
                    id: "PROXY-PAC:\(pacURL)",
                    title: "Automatic Proxy Configuration (PAC)",
                    surface: .networkProxy,
                    severity: .review,
                    path: nil,
                    ruleID: "PROXY-PAC-ACTIVE",
                    flagReason: "macOS network traffic is routed via automatic PAC script: \(pacURL)",
                    safetyNote: "Expected on corporate networks; if unrecognized on a personal Mac, disable it in System Settings → Network → Proxies.",
                    canMoveToTrash: false
                )
            )
        }

        if let httpEnabled = proxyDict["HTTPEnable"] as? Int, httpEnabled == 1,
           let host = proxyDict["HTTPProxy"] as? String, !host.isEmpty {
            let port = (proxyDict["HTTPPort"] as? Int) ?? 0
            findings.append(
                PersistenceFinding(
                    id: "PROXY-HTTP:\(host):\(port)",
                    title: "Active System HTTP Proxy (\(host):\(port))",
                    surface: .networkProxy,
                    severity: .info,
                    path: nil,
                    ruleID: "PROXY-HTTP-ACTIVE",
                    flagReason: "System HTTP proxy is active at \(host):\(port).",
                    safetyNote: "Expected when running a VPN or local debugging proxy; if unrecognized, review System Settings → Network → Proxies.",
                    canMoveToTrash: false
                )
            )
        }

        return findings
    }

    private func scanConfigurationProfiles() -> [PersistenceFinding] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/profiles")
        proc.arguments = ["status", "-type", "enrollment"]
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = Pipe()
        do {
            try proc.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard let text = String(data: data, encoding: .utf8) else { return [] }
            let lower = text.lowercased()
            if lower.contains("mdm enrollment: yes") || lower.contains("enrolled via dep: yes") {
                return [
                    PersistenceFinding(
                        id: "PROFILE-MDM-ENROLLED",
                        title: "Configuration Profile / MDM Enrollment Active",
                        surface: .configProfile,
                        severity: .info,
                        path: nil,
                        ruleID: "PROFILE-ENROLLMENT-STATUS",
                        flagReason: text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " · "),
                        safetyNote: "Normal on employer/school Macs. On a personal Mac, inspect installed profiles in System Settings → General → Device Management.",
                        canMoveToTrash: false
                    )
                ]
            }
        } catch {}
        return []
    }

    private static func truncateCommand(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > 120 {
            return String(trimmed.prefix(117)) + "…"
        }
        return trimmed
    }
}
