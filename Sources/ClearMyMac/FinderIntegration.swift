import AppKit
import Foundation

/// Manages opt-in macOS Finder Quick Actions (`~/Library/Services/*.workflow`)
/// and NSServices pasteboard / command-line handoff into Space Lens and Applications Uninstaller.
@MainActor
final class FinderIntegrationManager: ObservableObject {
    static let shared = FinderIntegrationManager()
    private static let enabledKey = "clearmymac.finder.quickActionsEnabled"

    static let spaceLensWorkflowName = "Inspect in ClearMyMac Space Lens.workflow"
    static let uninstallWorkflowName = "Uninstall with ClearMyMac.workflow"

    @Published var isQuickActionsInstalled: Bool {
        didSet {
            UserDefaults.standard.set(isQuickActionsInstalled, forKey: Self.enabledKey)
            guard !DemoMode.isEnabled else { return }
            if isQuickActionsInstalled {
                installWorkflows()
            } else {
                removeWorkflows()
            }
        }
    }

    @Published private(set) var statusMessage: String?

    var onOpenFolderInSpaceLens: ((URL) -> Void)?
    var onOpenAppInUninstaller: ((URL) -> Void)?

    private let serviceProvider = ServicePasteboardReceiver()

    private init() {
        let servicesDir = Self.userServicesDirectory()
        let existsOnDisk = FileManager.default.fileExists(
            atPath: servicesDir.appendingPathComponent(Self.spaceLensWorkflowName).path
        )
        self.isQuickActionsInstalled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? existsOnDisk
        serviceProvider.owner = self
    }

    func registerNSServicesProvider() {
        NSApp.servicesProvider = serviceProvider
    }

    /// Checks launch arguments for `--space-lens <path>` or `--uninstall <app.app>` passed by Finder Quick Actions.
    func handleLaunchArguments(_ args: [String] = CommandLine.arguments) {
        guard !DemoMode.isEnabled else { return }
        if let idx = args.firstIndex(of: "--space-lens"), idx + 1 < args.count {
            let url = URL(fileURLWithPath: args[idx + 1])
            onOpenFolderInSpaceLens?(url)
        } else if let idx = args.firstIndex(of: "--uninstall"), idx + 1 < args.count {
            let url = URL(fileURLWithPath: args[idx + 1])
            onOpenAppInUninstaller?(url)
        }
    }

    nonisolated static func userServicesDirectory(
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        home.appendingPathComponent("Library/Services", isDirectory: true)
    }

    func installWorkflows(in directory: URL = FinderIntegrationManager.userServicesDirectory()) {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            let appExec = Bundle.main.executableURL?.path ?? "/Applications/ClearMyMac.app/Contents/MacOS/ClearMyMac"

            try Self.writeQuickActionWorkflow(
                at: directory.appendingPathComponent(Self.spaceLensWorkflowName, isDirectory: true),
                menuTitle: "Inspect in ClearMyMac Space Lens",
                inputTypeIdentifier: "com.apple.cocoa.path",
                itemContentType: "public.folder",
                shellCommand: "open -n -a \"ClearMyMac\" --args --space-lens \"$1\" 2>/dev/null || \"\(appExec)\" --space-lens \"$1\" &"
            )

            try Self.writeQuickActionWorkflow(
                at: directory.appendingPathComponent(Self.uninstallWorkflowName, isDirectory: true),
                menuTitle: "Uninstall with ClearMyMac",
                inputTypeIdentifier: "com.apple.cocoa.path",
                itemContentType: "com.apple.application-bundle",
                shellCommand: "open -n -a \"ClearMyMac\" --args --uninstall \"$1\" 2>/dev/null || \"\(appExec)\" --uninstall \"$1\" &"
            )

            NSUpdateDynamicServices()
            statusMessage = "Installed Finder Quick Actions in ~/Library/Services."
        } catch {
            statusMessage = "Could not install Finder Quick Actions: \(error.localizedDescription)"
        }
    }

    func removeWorkflows(in directory: URL = FinderIntegrationManager.userServicesDirectory()) {
        let fm = FileManager.default
        for name in [Self.spaceLensWorkflowName, Self.uninstallWorkflowName] {
            let url = directory.appendingPathComponent(name, isDirectory: true)
            try? fm.removeItem(at: url)
        }
        NSUpdateDynamicServices()
        statusMessage = "Removed Finder Quick Actions from ~/Library/Services."
    }

    nonisolated static func writeQuickActionWorkflow(
        at workflowURL: URL,
        menuTitle: String,
        inputTypeIdentifier: String,
        itemContentType: String,
        shellCommand: String
    ) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: workflowURL)
        let contentsDir = workflowURL.appendingPathComponent("Contents", isDirectory: true)
        try fm.createDirectory(at: contentsDir, withIntermediateDirectories: true)

        let infoPlist: [String: Any] = [
            "NSServices": [
                [
                    "NSMenuItem": ["default": menuTitle],
                    "NSMessage": "runWorkflowAsService",
                    "NSRequiredContext": [
                        "NSApplicationIdentifier": "com.apple.finder"
                    ],
                    "NSSendFileTypes": [itemContentType]
                ]
            ]
        ]
        let infoData = try PropertyListSerialization.data(fromPropertyList: infoPlist, format: .xml, options: 0)
        try infoData.write(to: contentsDir.appendingPathComponent("Info.plist"), options: .atomic)

        let docWflow: [String: Any] = [
            "AMApplicationBuild": "523",
            "AMApplicationVersion": "2.10",
            "AMDocumentVersion": "2",
            "actions": [
                [
                    "action": [
                        "AMAccepts": ["Container": "List", "Optional": true, "Types": [inputTypeIdentifier]],
                        "AMActionVersion": "2.0.3",
                        "AMApplication": ["Automator"],
                        "AMBundleIdentifier": "com.apple.RunShellScript",
                        "AMName": "Run Shell Script",
                        "ActionParameters": [
                            "COMMAND_STRING": shellCommand,
                            "CheckedForUserDefaultShell": true,
                            "inputMethod": 1,
                            "shell": "/bin/zsh",
                            "source": ""
                        ]
                    ],
                    "isViewVisible": 1
                ]
            ],
            "connectors": [:],
            "workflowMetaData": [
                "applicationBundleID": "com.apple.finder",
                "applicationBundleIDsByPath": ["/System/Library/CoreServices/Finder.app": "com.apple.finder"],
                "applicationPath": "/System/Library/CoreServices/Finder.app",
                "applicationPaths": ["/System/Library/CoreServices/Finder.app"],
                "inputTypeIdentifier": "com.apple.Automator.fileSystemObject",
                "outputTypeIdentifier": "com.apple.Automator.nothing",
                "presentationMode": 15,
                "processesInput": 0,
                "serviceApplicationBundleID": "com.apple.finder",
                "serviceApplicationPath": "/System/Library/CoreServices/Finder.app",
                "serviceInputTypeIdentifier": "com.apple.Automator.fileSystemObject",
                "serviceOutputTypeIdentifier": "com.apple.Automator.nothing",
                "serviceProcessesInput": 0,
                "systemImageName": "sparkles",
                "useAutomaticInputType": 0,
                "workflowTypeIdentifier": "com.apple.Automator.servicesMenu"
            ]
        ]
        let wflowData = try PropertyListSerialization.data(fromPropertyList: docWflow, format: .xml, options: 0)
        try wflowData.write(to: contentsDir.appendingPathComponent("document.wflow"), options: .atomic)
    }
}

private final class ServicePasteboardReceiver: NSObject {
    weak var owner: FinderIntegrationManager?

    @objc func inspectInSpaceLens(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        guard let urls = pboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
              let first = urls.first else { return }
        Task { @MainActor [weak owner] in
            owner?.onOpenFolderInSpaceLens?(first)
        }
    }

    @objc func uninstallWithClearMyMac(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        guard let urls = pboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
              let first = urls.first else { return }
        Task { @MainActor [weak owner] in
            owner?.onOpenAppInUninstaller?(first)
        }
    }
}
