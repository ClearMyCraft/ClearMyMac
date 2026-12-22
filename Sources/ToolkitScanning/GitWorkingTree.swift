import Foundation

/// Answers one question before a folder is offered for removal: could unsaved work be lost?
///
/// Every doubt counts as yes. If Git is missing, fails, or takes too long, the folder is treated as
/// having changes, so it is shown but never selected.
public enum GitWorkingTree {
    /// `false` only when the folder is outside any repository, or Git reports nothing to commit.
    public static func mayHaveUncommittedChanges(
        in directory: URL,
        git: URL = URL(fileURLWithPath: "/usr/bin/git"),
        timeout: TimeInterval = 10
    ) -> Bool {
        guard isInsideRepository(directory) else { return false }
        return statusReportsChangesOrFails(in: directory, git: git, timeout: timeout)
    }

    /// Looks for `.git` in the folder and every parent. It is a folder in a normal checkout and a
    /// file in a linked worktree or submodule.
    static func isInsideRepository(_ directory: URL) -> Bool {
        var candidate = directory.standardizedFileURL
        while true {
            if FileManager.default.fileExists(atPath: candidate.appendingPathComponent(".git").path) {
                return true
            }
            let parent = candidate.deletingLastPathComponent().standardizedFileURL
            if parent.path == candidate.path || candidate.path == "/" { return false }
            candidate = parent
        }
    }

    private static func statusReportsChangesOrFails(in directory: URL, git: URL, timeout: TimeInterval) -> Bool {
        let process = Process()
        process.executableURL = git
        process.arguments = [
            // A repository can name a program to run as its file system monitor. Never start it.
            "-c", "core.fsmonitor=false",
            "-C", directory.path,
            "status", "--porcelain", "--untracked-files=normal", "--", ".",
        ]
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        process.environment = environment

        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return true
        }

        let processID = process.processIdentifier
        let watchdog = DispatchWorkItem { kill(processID, SIGTERM) }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        defer { watchdog.cancel() }

        // One byte is enough to know. Reading before waiting keeps a long list from filling the pipe
        // and blocking Git for ever.
        let firstByte = output.fileHandleForReading.readData(ofLength: 1)
        if !firstByte.isEmpty {
            process.terminate()
            process.waitUntilExit()
            return true
        }
        process.waitUntilExit()
        return process.terminationReason != .exit || process.terminationStatus != 0
    }
}
