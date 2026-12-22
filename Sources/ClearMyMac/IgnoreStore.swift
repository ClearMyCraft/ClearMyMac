import AppKit
import SwiftUI
import CleaningCore

/// Persists user-excluded file, folder, and application paths so scanners and
/// cleanup passes never touch whitelisted locations.
@MainActor
final class IgnoreStore: ObservableObject {
    static let shared = IgnoreStore()

    static let defaultMoveToTrashKey = "defaultMoveToTrash"

    @Published private(set) var excludedPaths: [String] = []

    init() {
        if DemoMode.isEnabled {
            excludedPaths = []
        } else {
            let stored = UserDefaults.standard.stringArray(forKey: Exclusions.storageKey) ?? []
            excludedPaths = Array(Set(stored)).sorted()
        }
    }

    func isExcluded(_ url: URL) -> Bool {
        isExcluded(path: url.standardizedFileURL.path)
    }

    func isExcluded(path: String) -> Bool {
        Exclusions(paths: excludedPaths).protects(path: path)
    }

    func add(_ url: URL) {
        add(path: url.standardizedFileURL.path)
    }

    func add(path: String) {
        let normalized = (path as NSString).standardizingPath
        guard !normalized.isEmpty, normalized != "/", !excludedPaths.contains(normalized) else { return }
        excludedPaths.append(normalized)
        excludedPaths.sort()
        persist()
    }

    func remove(path: String) {
        excludedPaths.removeAll { $0 == path }
        persist()
    }

    func clearAll() {
        excludedPaths.removeAll()
        persist()
    }

    func presentAddPanel() {
        guard !DemoMode.isEnabled else { return }
        let panel = NSOpenPanel()
        panel.title = "Add Folder, File, or Application to Exclusions"
        panel.prompt = "Exclude"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.showsHiddenFiles = true
        panel.treatsFilePackagesAsDirectories = false
        if panel.runModal() == .OK {
            for url in panel.urls {
                add(url)
            }
        }
    }

    private func persist() {
        guard !DemoMode.isEnabled else { return }
        UserDefaults.standard.set(excludedPaths, forKey: Exclusions.storageKey)
    }
}
