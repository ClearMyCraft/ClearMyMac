import Foundation

/// Curated footprints for popular apps whose data lives under names that do not contain
/// their bundle ID or app name (e.g. VS Code writes to `Application Support/Code`).
///
/// Every path is either a reconstructible cache/log, or user data that is surfaced under
/// `.userData` so it is never selected by default. Browser profiles (passwords, cookies),
/// keychains and credential files are deliberately absent.
public struct KnownAppFootprint: Sendable {
    public struct Path: Sendable {
        public let kind: AppFileKind
        /// Relative to the user's home folder (e.g. `Library/Caches/JetBrains`, `.vscode`).
        public let relativePath: String
        /// When set, every child of `relativePath` whose name starts with this prefix matches
        /// (JetBrains and Android Studio keep one folder per installed version).
        public let childPrefix: String?

        public init(_ kind: AppFileKind, _ relativePath: String, childPrefix: String? = nil) {
            self.kind = kind
            self.relativePath = relativePath
            self.childPrefix = childPrefix
        }
    }

    /// Lower-cased bundle identifiers this footprint applies to.
    public let bundleIDs: Set<String>
    public let paths: [Path]

    public init(bundleIDs: [String], paths: [Path]) {
        self.bundleIDs = Set(bundleIDs.map { $0.lowercased() })
        self.paths = paths
    }

    public static func footprints(forBundleID bundleID: String?) -> [KnownAppFootprint] {
        guard let id = bundleID?.lowercased(), !id.isEmpty else { return [] }
        return all.filter { $0.bundleIDs.contains(id) }
    }

    private static func jetBrains(_ bundleIDs: [String], folder: String) -> KnownAppFootprint {
        KnownAppFootprint(bundleIDs: bundleIDs, paths: [
            Path(.caches, "Library/Caches/JetBrains", childPrefix: folder),
            Path(.logs, "Library/Logs/JetBrains", childPrefix: folder),
            Path(.userData, "Library/Application Support/JetBrains", childPrefix: folder),
        ])
    }

    private static func vscodeFamily(_ bundleIDs: [String], folder: String, dotFolder: String) -> KnownAppFootprint {
        let base = "Library/Application Support/\(folder)"
        return KnownAppFootprint(bundleIDs: bundleIDs, paths: [
            Path(.caches, "\(base)/Cache"),
            Path(.caches, "\(base)/CachedData"),
            Path(.caches, "\(base)/CachedExtensionVSIXs"),
            Path(.caches, "\(base)/Code Cache"),
            Path(.caches, "\(base)/GPUCache"),
            Path(.logs, "\(base)/logs"),
            Path(.logs, "\(base)/Crashpad"),
            Path(.userData, "\(base)/User"),
            Path(.userData, dotFolder),
        ])
    }

    public static let all: [KnownAppFootprint] = [
        // Editors & IDEs
        vscodeFamily(["com.microsoft.VSCode"], folder: "Code", dotFolder: ".vscode"),
        vscodeFamily(["com.microsoft.VSCodeInsiders"], folder: "Code - Insiders", dotFolder: ".vscode-insiders"),
        vscodeFamily(["com.vscodium"], folder: "VSCodium", dotFolder: ".vscode-oss"),
        KnownAppFootprint(bundleIDs: ["com.todesktop.230313mzl4w4u92"], paths: [
            Path(.userData, ".cursor"),
        ]),
        jetBrains(["com.jetbrains.intellij"], folder: "IntelliJIdea"),
        jetBrains(["com.jetbrains.intellij.ce"], folder: "IdeaIC"),
        jetBrains(["com.jetbrains.pycharm"], folder: "PyCharm"),
        jetBrains(["com.jetbrains.pycharm.ce"], folder: "PyCharmCE"),
        jetBrains(["com.jetbrains.WebStorm"], folder: "WebStorm"),
        jetBrains(["com.jetbrains.goland"], folder: "GoLand"),
        jetBrains(["com.jetbrains.CLion"], folder: "CLion"),
        jetBrains(["com.jetbrains.rider"], folder: "Rider"),
        jetBrains(["com.jetbrains.PhpStorm"], folder: "PhpStorm"),
        jetBrains(["com.jetbrains.rubymine"], folder: "RubyMine"),
        jetBrains(["com.jetbrains.datagrip"], folder: "DataGrip"),
        jetBrains(["com.jetbrains.fleet"], folder: "Fleet"),
        KnownAppFootprint(bundleIDs: ["com.google.android.studio"], paths: [
            Path(.caches, "Library/Caches/Google", childPrefix: "AndroidStudio"),
            Path(.logs, "Library/Logs/Google", childPrefix: "AndroidStudio"),
            Path(.userData, "Library/Application Support/Google", childPrefix: "AndroidStudio"),
            Path(.userData, ".android/avd"),
            Path(.userData, "Library/Android/sdk"),
        ]),
        KnownAppFootprint(bundleIDs: ["com.apple.dt.Xcode"], paths: [
            Path(.caches, "Library/Developer/Xcode/DerivedData"),
            Path(.caches, "Library/Developer/Xcode/iOS DeviceSupport"),
            Path(.caches, "Library/Developer/Xcode/macOS DeviceSupport"),
            Path(.caches, "Library/Developer/Xcode/watchOS DeviceSupport"),
            Path(.userData, "Library/Developer/Xcode/Archives"),
            Path(.userData, "Library/Developer/CoreSimulator"),
        ]),

        // Browsers: caches only, never profiles (passwords, cookies, history)
        KnownAppFootprint(bundleIDs: ["com.google.Chrome"], paths: [
            Path(.caches, "Library/Caches/Google/Chrome"),
        ]),
        KnownAppFootprint(bundleIDs: ["com.brave.Browser"], paths: [
            Path(.caches, "Library/Caches/BraveSoftware"),
        ]),
        KnownAppFootprint(bundleIDs: ["com.microsoft.edgemac"], paths: [
            Path(.caches, "Library/Caches/Microsoft Edge"),
        ]),
        KnownAppFootprint(bundleIDs: ["org.mozilla.firefox"], paths: [
            Path(.userData, "Library/Application Support/Firefox"),
        ]),

        // Communication
        KnownAppFootprint(bundleIDs: ["us.zoom.xos"], paths: [
            Path(.appSupport, "Library/Application Support/zoom.us"),
            Path(.logs, "Library/Logs/zoom.us"),
        ]),
        KnownAppFootprint(bundleIDs: ["com.microsoft.teams2"], paths: [
            Path(.groupContainers, "Library/Group Containers/UBF8T346G9.com.microsoft.teams"),
        ]),

        // Creative, media & virtualization: projects, libraries and VMs are user data
        KnownAppFootprint(bundleIDs: ["com.obsproject.obs-studio"], paths: [
            Path(.userData, "Library/Application Support/obs-studio"),
        ]),
        KnownAppFootprint(bundleIDs: ["com.blackmagic-design.DaVinciResolve"], paths: [
            Path(.userData, "Library/Application Support/Blackmagic Design/DaVinci Resolve"),
        ]),
        KnownAppFootprint(bundleIDs: ["com.valvesoftware.steam"], paths: [
            Path(.userData, "Library/Application Support/Steam"),
        ]),
        KnownAppFootprint(bundleIDs: ["com.utmapp.UTM"], paths: [
            Path(.userData, "Library/Containers/com.utmapp.UTM"),
        ]),
        KnownAppFootprint(bundleIDs: ["com.google.drivefs"], paths: [
            Path(.userData, "Library/Application Support/Google/DriveFS"),
        ]),
        KnownAppFootprint(bundleIDs: ["com.unity3d.unityhub"], paths: [
            Path(.appSupport, "Library/Application Support/UnityHub"),
            Path(.logs, "Library/Logs/Unity"),
        ]),
    ]
}
