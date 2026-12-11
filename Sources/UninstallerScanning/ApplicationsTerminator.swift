import AppKit

public enum ApplicationsTerminator {
    @MainActor
    public static func runningProcesses(bundleID: String?, bundleURL: URL) -> [NSRunningApplication] {
        var processes: [NSRunningApplication] = []
        if let bundleID {
            processes.append(contentsOf: NSRunningApplication.runningApplications(withBundleIdentifier: bundleID))
        }
        for application in NSWorkspace.shared.runningApplications where application.bundleURL == bundleURL {
            if !processes.contains(where: { $0.processIdentifier == application.processIdentifier }) {
                processes.append(application)
            }
        }
        return processes
    }

    @MainActor
    public static func terminate(_ processes: [NSRunningApplication], timeout: TimeInterval = 5) async -> Int {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var requested = 0
        for process in processes where process.processIdentifier != ownPID {
            process.terminate()
            requested += 1
        }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if processes.allSatisfy({ $0.isTerminated || $0.processIdentifier == ownPID }) { break }
            try? await Task.sleep(for: .milliseconds(120))
        }
        return requested
    }
}
