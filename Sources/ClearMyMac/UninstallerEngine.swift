import Foundation
import SwiftUI
import AppKit
import ScanningCore
import UninstallerScanning
import ToolkitScanning
import CoreServices
import CleaningCore

@MainActor
final class UninstallerEngine: ObservableObject {
    enum UninstallPhase: Equatable {
        case idle
        case scanning
        case browsing
        case uninstalling(appName: String)
        case removingLeftovers
        case done(freed: Int64, failed: Int)
        case failed(String)
    }

    @Published private(set) var phase: UninstallPhase = .idle {
        didSet { SoundFX.phaseChanged(from: oldValue, to: phase) }
    }
    @Published private(set) var progress: Double = 0
    @Published private(set) var progressText = ""
    @Published private(set) var results: UninstallScanResults?
    @Published private(set) var expandedApps = Set<String>()
    @Published private(set) var appPlans: [String: AppPlan] = [:]
    @Published private(set) var leftoverSelection = Set<String>()
    @Published private(set) var browserTab: BrowserTab = .applications
    @Published var searchText = ""
    @Published var moveToTrash: Bool = UserDefaults.standard.object(forKey: IgnoreStore.defaultMoveToTrashKey) as? Bool ?? true
    /// Apps picked for batch uninstall (by app id / path).
    @Published private(set) var appSelection = Set<String>()
    /// Apps found but hidden because they can't be removed (system, read-only, no permission).
    @Published private(set) var protectedAppCount = 0
    /// After a scan the section opens on a summary; the full lists sit one level down.
    @Published var showOverview = true
    @Published var appFilter: AppFilter = .all
    /// When each app was last opened, from Spotlight (`kMDItemLastUsedDate`).
    @Published private(set) var lastUsed: [String: Date] = [:]
    @Published private(set) var insightsReady = false
    /// Disk images and installer packages left in Downloads / Desktop.
    @Published private(set) var installers: [InstallerFile] = []
    @Published private(set) var installerSelection = Set<String>()
    /// Opt-in non-App-Store update inventory (local by default; network check strictly opt-in).
    @Published private(set) var updateCandidates: [AppUpdateCandidate] = []
    @Published private(set) var isCheckingUpdates = false
    @Published private(set) var updaterStatusMessage: String?

    enum AppFilter: Equatable {
        case all, unused, largest
    }

    struct InstallerFile: Identifiable, Hashable, Sendable {
        let url: URL
        let bytes: Int64
        let modified: Date?
        var id: String { url.path }
        var name: String { url.lastPathComponent }
    }

    /// Not opened for this long counts as unused.
    static let unusedAfter: TimeInterval = 60 * 24 * 3600

    enum BrowserTab: String, CaseIterable, Identifiable {
        case applications = "Applications"
        case leftovers = "Leftovers"
        case installers = "Installers"
        case updates = "Updates (Opt-In)"
        var id: String { rawValue }
    }

    struct AppPlan {
        let plan: UninstallPlan
        var selectedKinds: Set<String>
        var isReady: Bool
    }

    private var task: Task<Void, Never>?

    init() {
        if DemoMode.isEnabled { loadDemo() }
    }

    /// Demo mode: made-up apps with their related files already looked up.
    func loadDemo() {
        let apps = DemoData.apps
        results = UninstallScanResults(applications: apps.map(\.app), leftovers: DemoData.leftovers)
        lastUsed = Dictionary(uniqueKeysWithValues: apps.map { ($0.app.id, $0.lastUsed) })
        appPlans = Dictionary(uniqueKeysWithValues: apps.map { entry in
            let plan = DemoData.plan(for: entry.app)
            return (entry.app.id, AppPlan(plan: plan, selectedKinds: Set(plan.groups.filter(\.kind.isSelectedByDefault).map(\.kind.rawValue)), isReady: true))
        })
        installers = DemoData.installers
        installerSelection = Set(installers.map(\.id))
        updateCandidates = DemoData.appUpdates
        updaterStatusMessage = "Demo preview · In live use, update checks stay offline unless you explicitly opt in."
        insightsReady = true
        protectedAppCount = 0
        expandedApps = []
        appSelection = []
        leftoverSelection = []
        appFilter = .all
        browserTab = .applications
        showOverview = true
        progress = 1
        phase = .browsing
    }

    var isBusy: Bool {
        switch phase {
        case .scanning, .uninstalling, .removingLeftovers: return true
        default: return false
        }
    }

    var selectedLeftovers: [Leftover] {
        results?.leftovers.filter { leftoverSelection.contains($0.id) } ?? []
    }

    var leftoverBytes: Int64 {
        selectedLeftovers.map(\.bytes).reduce(0, +)
    }

    /// Only apps in the list that is open — an app picked under another
    /// filter is never uninstalled from this page.
    var selectedApps: [InstalledApplication] {
        visibleApps.filter { appSelection.contains($0.id) }
    }

    /// App bundles plus any related files already looked up for them.
    var selectedAppsBytes: Int64 {
        selectedApps.map { planBytes(for: $0) }.reduce(0, +)
    }

    // MARK: - Overview insights

    var allApps: [InstalledApplication] { results?.applications ?? [] }

    var unusedApps: [InstalledApplication] {
        let cutoff = Date().addingTimeInterval(-Self.unusedAfter)
        return allApps
            .filter { app in lastUsed[app.id].map { $0 < cutoff } ?? false }
            .sorted { $0.bytes > $1.bytes }
    }

    var largestApps: [InstalledApplication] {
        allApps.sorted { $0.bytes > $1.bytes }
    }

    /// Apps for the list, following the overview card and optional search filter.
    var visibleApps: [InstalledApplication] {
        let base: [InstalledApplication]
        switch appFilter {
        case .all: base = allApps
        case .unused: base = unusedApps
        case .largest: base = largestApps
        }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || ($0.bundleID?.localizedCaseInsensitiveContains(q) ?? false)
                || $0.url.path.localizedCaseInsensitiveContains(q)
        }
    }

    var visibleLeftovers: [Leftover] {
        let base = results?.leftovers ?? []
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.bundleID.localizedCaseInsensitiveContains(q)
                || $0.url.path.localizedCaseInsensitiveContains(q)
        }
    }

    var allLeftoverBytes: Int64 { results?.leftovers.map(\.bytes).reduce(0, +) ?? 0 }
    var installerBytes: Int64 { installers.map(\.bytes).reduce(0, +) }
    var selectedInstallers: [InstallerFile] { installers.filter { installerSelection.contains($0.id) } }
    var selectedInstallerBytes: Int64 { selectedInstallers.map(\.bytes).reduce(0, +) }

    /// Opens a list from the overview.
    /// Opens one list with a clean slate, so its buttons act only on what
    /// the user picks on this page.
    func open(_ tab: BrowserTab, filter: AppFilter = .all) {
        browserTab = tab
        appFilter = filter
        searchText = ""
        appSelection = []
        leftoverSelection = []
        installerSelection = []
        showOverview = false
    }

    func excludeApp(_ app: InstalledApplication) {
        IgnoreStore.shared.add(app.url)
        appSelection.remove(app.id)
        expandedApps.remove(app.id)
        if let res = results {
            results = UninstallScanResults(
                applications: res.applications.filter { !IgnoreStore.shared.isExcluded($0.url) },
                leftovers: res.leftovers
            )
        }
    }

    func excludeLeftover(_ leftover: Leftover) {
        IgnoreStore.shared.add(leftover.url)
        leftoverSelection.remove(leftover.id)
        if let res = results {
            results = UninstallScanResults(
                applications: res.applications,
                leftovers: res.leftovers.filter { !IgnoreStore.shared.isExcluded($0.url) }
            )
        }
    }

    /// Instant drag-and-drop: inspects dropped `.app` bundles immediately
    /// alongside their `~/Library` leftovers without requiring a full system scan first.
    @discardableResult
    func inspectDroppedApps(_ urls: [URL]) -> Bool {
        let appURLs = urls
            .map(\.standardizedFileURL)
            .filter { $0.pathExtension.lowercased() == "app" }
        guard !appURLs.isEmpty, !isBusy else { return false }

        Task {
            let built: [InstalledApplication] = await Task.detached(priority: .userInitiated) {
                var out: [InstalledApplication] = []
                for url in appURLs {
                    let bundle = Bundle(url: url)
                    let info = bundle?.infoDictionary
                    let name = (info?["CFBundleDisplayName"] as? String)
                        ?? (info?["CFBundleName"] as? String)
                        ?? url.deletingPathExtension().lastPathComponent
                    let bundleID = bundle?.bundleIdentifier
                    let version = info?["CFBundleShortVersionString"] as? String
                    let bytes = DirectoryWalker.attributes(of: url)?.size ?? 0
                    let isSys = url.path.hasPrefix("/System/") || (bundleID?.hasPrefix("com.apple.") == true)
                    out.append(InstalledApplication(
                        url: url,
                        name: name,
                        bundleID: bundleID,
                        version: version,
                        bytes: bytes,
                        isSystem: isSys,
                        lastOpened: nil
                    ))
                }
                return out
            }.value

            let removable = built.filter(Self.isRemovable)
            guard !removable.isEmpty else { return }

            var merged = results?.applications ?? []
            for app in removable where !merged.contains(where: { $0.id == app.id }) {
                merged.insert(app, at: 0)
            }
            results = UninstallScanResults(
                applications: merged,
                leftovers: results?.leftovers ?? []
            )
            browserTab = .applications
            appFilter = .all
            searchText = removable.count == 1 ? removable[0].name : ""
            showOverview = false
            phase = .browsing
            for app in removable {
                expandedApps.insert(app.id)
                appSelection.insert(app.id)
                loadPlan(for: app)
            }
        }
        return true
    }

    var scopeName: String {
        switch browserTab {
        case .leftovers: return "Leftovers"
        case .installers: return "Installers"
        case .updates: return "App Updates (Opt-In)"
        case .applications:
            switch appFilter {
            case .all: return "All apps"
            case .unused: return "Unused apps"
            case .largest: return "Heaviest apps"
            }
        }
    }

    /// Back to the section's start page with the results cleared, ready to run again.
    func startOver() {
        guard !isBusy else { return }
        results = nil
        appSelection = []
        leftoverSelection = []
        installerSelection = []
        expandedApps = []
        appPlans = [:]
        installers = []
        lastUsed = [:]
        appFilter = .all
        browserTab = .applications
        showOverview = true
        phase = .idle
    }

    func backToOverview() {
        showOverview = true
        appFilter = .all
    }

    func toggleInstaller(_ file: InstallerFile) {
        if installerSelection.contains(file.id) {
            installerSelection.remove(file.id)
        } else {
            installerSelection.insert(file.id)
        }
    }

    func selectAllInstallers(_ selected: Bool) {
        installerSelection = selected ? Set(installers.map(\.id)) : []
    }

    private func loadInsights(for apps: [InstalledApplication]) {
        insightsReady = false
        let urls = apps.map(\.url)
        Task {
            let (used, found) = await Task.detached(priority: .utility) {
                (Self.lastUsedDates(urls), Self.findInstallers())
            }.value
            lastUsed = used
            installers = found
            installerSelection = Set(found.map(\.id))
            insightsReady = true
        }
    }

    nonisolated private static func lastUsedDates(_ urls: [URL]) -> [String: Date] {
        var out: [String: Date] = [:]
        for url in urls {
            guard let item = MDItemCreateWithURL(nil, url as CFURL) else { continue }
            // Never opened: fall back to when it was added, so an untouched old install still counts.
            let used = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
                ?? MDItemCopyAttribute(item, kMDItemDateAdded) as? Date
            if let used { out[url.path] = used }
        }
        return out
    }

    nonisolated private static func findInstallers() -> [InstallerFile] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let roots = ["Downloads", "Desktop"].map { home.appendingPathComponent($0) }
        let extensions: Set<String> = ["dmg", "pkg", "mpkg", "xip"]
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey, .isDirectoryKey]
        var found: [InstallerFile] = []
        for root in roots {
            guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in walker {
                if walker.level > 3 { walker.skipDescendants(); continue }
                guard extensions.contains(url.pathExtension.lowercased()) else { continue }
                let values = try? url.resourceValues(forKeys: Set(keys))
                var bytes = Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
                if values?.isDirectory == true { bytes = directorySize(url) } // .mpkg / bundle-style .pkg
                found.append(InstallerFile(url: url, bytes: bytes, modified: values?.contentModificationDate))
            }
        }
        return found.sorted { $0.bytes > $1.bytes }
    }

    nonisolated private static func directorySize(_ url: URL) -> Int64 {
        DirectoryWalker.attributes(of: url)?.size ?? 0
    }

    func removeSelectedInstallers() async {
        let selected = selectedInstallers
        guard !selected.isEmpty, !isBusy else { return }
        guard !DemoMode.isEnabled else { return } // demo mode never touches the disk
        phase = .removingLeftovers
        progress = 0
        progressText = "Removing installer files…"
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)
        let targets = selected.map { RemovalTarget(url: $0.url, bytes: $0.bytes) }
        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink)
        }.value
        let failed = Set(outcome.failed)
        let removed = Set(selected.map(\.id)).subtracting(failed)
        installers.removeAll { removed.contains($0.id) }
        installerSelection.subtract(removed)
        phase = .done(freed: outcome.freed, failed: outcome.failed.count)
        applyProgress(1, "Done")
    }

    func toggleAppSelection(_ app: InstalledApplication) {
        if appSelection.contains(app.id) {
            appSelection.remove(app.id)
        } else {
            appSelection.insert(app.id)
            loadPlan(for: app) // so the size includes related files
        }
    }

    func selectAllApps(_ selected: Bool) {
        let apps = visibleApps
        if selected { appSelection.formUnion(apps.map(\.id)) } else { appSelection.subtract(apps.map(\.id)) }
        if selected { apps.forEach { loadPlan(for: $0) } }
    }

    /// Only apps the user can actually remove: not part of macOS, not on the
    /// read-only system volume, deletable with the user's permissions, and not this app.
    nonisolated static func isRemovable(_ app: InstalledApplication) -> Bool {
        guard !app.isSystem else { return false }
        let path = app.url.path
        if path == Bundle.main.bundlePath { return false }
        if let readOnly = try? app.url.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly, readOnly {
            return false
        }
        return FileManager.default.isDeletableFile(atPath: path)
    }

    func startScan() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }
        results = nil
        expandedApps = []
        appPlans = [:]
        leftoverSelection = []
        appSelection = []
        browserTab = .applications
        showOverview = true
        appFilter = .all
        installers = []
        installerSelection = []
        lastUsed = [:]
        progress = 0
        progressText = "Preparing…"
        phase = .scanning
        task = Task { await runScan(includeLeftovers: true) }
    }

    func rescanExtensions() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }
        progress = 0
        progressText = "Listing applications…"
        phase = .scanning
        task = Task { await runScan(includeLeftovers: results == nil) }
    }

    func cancel() {
        guard phase == .scanning else { return }
        task?.cancel()
        task = nil
        phase = results == nil ? .idle : .browsing
    }

    private func runScan(includeLeftovers: Bool) async {
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        do {
            var apps: [InstalledApplication]
            var leftovers: [Leftover] = []

            if includeLeftovers {
                let scanner = UninstallScanner()
                let outcome = try await offMainThrowing {
                    try await scanner.scan(sink: sink)
                }
                apps = outcome.applications
                leftovers = outcome.leftovers
                leftoverSelection = []
            } else {
                let mapper = ApplicationsMapper()
                apps = await offMain {
                    await mapper.locateApplications(sink: sink)
                }
            }

            guard !Task.isCancelled else { return }
            install(apps: apps, leftovers: leftovers)
            progress = 1
            phase = .browsing
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    private func install(apps allApps: [InstalledApplication], leftovers: [Leftover]) {
        let apps = allApps.filter { Self.isRemovable($0) && !IgnoreStore.shared.isExcluded($0.url) }
        let filteredLeftovers = leftovers.filter { !IgnoreStore.shared.isExcluded($0.url) }
        protectedAppCount = allApps.count - allApps.filter(Self.isRemovable).count
        appSelection.formIntersection(apps.map(\.id))
        loadInsights(for: apps)
        let existing = results
        if !filteredLeftovers.isEmpty || existing == nil {
            results = UninstallScanResults(applications: apps, leftovers: filteredLeftovers)
            leftoverSelection = []
        } else {
            results = UninstallScanResults(
                applications: apps,
                leftovers: (results?.leftovers ?? []).filter { !IgnoreStore.shared.isExcluded($0.url) }
            )
        }
    }

    private func applyProgress(_ fraction: Double, _ text: String) {
        progress = fraction
        progressText = text
    }

    func toggleExpand(_ app: InstalledApplication) {
        if expandedApps.contains(app.id) {
            expandedApps.remove(app.id)
        } else {
            expandedApps.insert(app.id)
            loadPlan(for: app)
        }
    }

    func loadPlan(for app: InstalledApplication) {
        guard appPlans[app.id]?.isReady != true, !app.isSystem else { return }
        appPlans[app.id] = AppPlan(plan: UninstallPlan(app: app, groups: []), selectedKinds: [], isReady: false)
        let bundleID = app.bundleID
        let appName = app.name
        let appURL = app.url
        let locator = LeftoverLocator()
        let installed = allApps
        Task {
            let sink = ProgressSink { _, _ in }
            let lightweight = InstalledApplication(
                url: appURL, name: appName, bundleID: bundleID, version: nil,
                bytes: 0, isSystem: false, lastOpened: nil
            )
            let groups = await Task.detached(priority: .utility) {
                await locator.relatedFiles(for: lightweight, otherApps: installed, sink: sink)
            }.value
            guard !Task.isCancelled else { return }
            var selected = Set<String>()
            for group in groups where group.kind.isSelectedByDefault {
                selected.insert(group.kind.rawValue)
            }
            appPlans[app.id] = AppPlan(
                plan: UninstallPlan(app: app, groups: groups),
                selectedKinds: selected,
                isReady: true
            )
        }
    }

    func setGroupSelected(_ app: InstalledApplication, _ kind: String, _ selected: Bool) {
        guard var entry = appPlans[app.id] else { return }
        if selected {
            entry.selectedKinds.insert(kind)
        } else {
            entry.selectedKinds.remove(kind)
        }
        appPlans[app.id] = entry
    }

    func planBytes(for app: InstalledApplication) -> Int64 {
        guard let entry = appPlans[app.id] else { return app.bytes }
        let related = entry.plan.groups
            .filter { entry.selectedKinds.contains($0.kind.rawValue) }
            .map(\.totalBytes)
            .reduce(0, +)
        return app.bytes + related
    }

    func planTargets(for app: InstalledApplication) -> [RemovalTarget] {
        guard let entry = appPlans[app.id] else { return [] }
        var targets = [RemovalTarget(url: app.url, bytes: app.bytes)]
        for group in entry.plan.groups where entry.selectedKinds.contains(group.kind.rawValue) {
            for item in group.items {
                targets.append(RemovalTarget(url: item.url, bytes: item.bytes))
            }
        }
        return targets
    }

    func uninstall(_ app: InstalledApplication) async {
        let targets = planTargets(for: app)
        guard !targets.isEmpty, !isBusy else { return }
        guard !DemoMode.isEnabled else { return } // demo mode never touches the disk
        let appName = app.name
        phase = .uninstalling(appName: appName)
        progress = 0
        progressText = "Terminating \(appName)…"

        if let bundleID = app.bundleID {
            let processes = ApplicationsTerminator.runningProcesses(bundleID: bundleID, bundleURL: app.url)
            if !processes.isEmpty {
                _ = await ApplicationsTerminator.terminate(processes)
            }
        }

        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)
        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink)
        }.value

        finishRemoval(outcome: outcome, apps: [app])
    }

    /// Uninstalls every selected app with its related files in one pass.
    func uninstallSelected() async {
        let apps = selectedApps
        guard !apps.isEmpty, !isBusy else { return }
        guard !DemoMode.isEnabled else { return } // demo mode never touches the disk
        phase = .uninstalling(appName: apps.count == 1 ? apps[0].name : "\(apps.count) apps")
        progress = 0
        progressText = "Collecting related files…"

        let locator = LeftoverLocator()
        let installed = allApps
        var targets: [RemovalTarget] = []
        for (index, app) in apps.enumerated() {
            progressText = "Preparing \(app.name)…"
            if appPlans[app.id]?.isReady == true {
                targets += planTargets(for: app)
            } else {
                let lightweight = InstalledApplication(
                    url: app.url, name: app.name, bundleID: app.bundleID, version: nil,
                    bytes: 0, isSystem: false, lastOpened: nil
                )
                let groups = await Task.detached(priority: .userInitiated) {
                    await locator.relatedFiles(for: lightweight, otherApps: installed)
                }.value
                targets.append(RemovalTarget(url: app.url, bytes: app.bytes))
                for group in groups where group.kind.isSelectedByDefault {
                    targets += group.items.map { RemovalTarget(url: $0.url, bytes: $0.bytes) }
                }
            }
            progress = 0.2 * Double(index + 1) / Double(apps.count)
        }

        progressText = "Quitting running apps…"
        for app in apps {
            guard let bundleID = app.bundleID else { continue }
            let processes = ApplicationsTerminator.runningProcesses(bundleID: bundleID, bundleURL: app.url)
            if !processes.isEmpty {
                _ = await ApplicationsTerminator.terminate(processes)
            }
        }

        // Two apps can share a related file (group containers): remove it once.
        var seen = Set<String>()
        targets = targets.filter { seen.insert($0.url.path).inserted }

        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(0.2 + 0.8 * fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)
        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink)
        }.value

        finishRemoval(outcome: outcome, apps: apps)
    }

    func removeSelectedLeftovers() async {
        let selected = selectedLeftovers
        guard !selected.isEmpty, !isBusy else { return }
        guard !DemoMode.isEnabled else { return } // demo mode never touches the disk
        phase = .removingLeftovers
        progress = 0
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)
        let targets = selected.map { RemovalTarget(url: $0.url, bytes: $0.bytes) }
        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink)
        }.value

        let failed = Set(outcome.failed)
        leftoverSelection.subtract(failed)
        if let remaining = results {
            results = UninstallScanResults(
                applications: remaining.applications,
                leftovers: remaining.leftovers.filter { failed.contains($0.id) }
            )
        }
        phase = .done(freed: outcome.freed, failed: outcome.failed.count)
        applyProgress(1, "Done")
    }

    private func finishRemoval(outcome: CleanOutcome, apps: [InstalledApplication]) {
        let failed = Set(outcome.failed)
        let removed = Set(apps.map(\.id).filter { !failed.contains($0) })
        if !removed.isEmpty, let results {
            self.results = UninstallScanResults(
                applications: results.applications.filter { !removed.contains($0.id) },
                leftovers: results.leftovers
            )
        }
        for id in removed {
            appPlans[id] = nil
            expandedApps.remove(id)
            appSelection.remove(id)
        }
        phase = .done(freed: outcome.freed, failed: outcome.failed.count)
        applyProgress(1, "Done")
    }

    func selectAllLeftovers(_ selected: Bool) {
        guard let leftovers = results?.leftovers else { return }
        leftoverSelection = selected ? Set(leftovers.map(\.id)) : []
    }

    func dismissSummary() {
        phase = results == nil ? .idle : .browsing
    }

    func toggleLeftover(_ leftover: Leftover) {
        if leftoverSelection.contains(leftover.id) {
            leftoverSelection.remove(leftover.id)
        } else {
            leftoverSelection.insert(leftover.id)
        }
    }

    func setBrowserTab(_ tab: BrowserTab) {
        browserTab = tab
        if tab == .updates && updateCandidates.isEmpty && !DemoMode.isEnabled {
            refreshLocalUpdaterInventory()
        }
    }

    func refreshLocalUpdaterInventory() {
        guard !DemoMode.isEnabled else {
            updateCandidates = DemoData.appUpdates
            return
        }
        Task {
            let inventory = await Task.detached(priority: .userInitiated) {
                AppUpdaterScanner().scanLocalInventory()
            }.value
            self.updateCandidates = inventory
            self.updaterStatusMessage = "Loaded \(inventory.count) non-system apps locally (0 network calls). Enable Opt-In Network to check versions."
        }
    }

    func checkAppUpdatesOptIn() async {
        guard !isCheckingUpdates else { return }
        if DemoMode.isEnabled {
            updateCandidates = DemoData.appUpdates
            updaterStatusMessage = "Found \(updateCandidates.filter(\.isUpdateAvailable).count) available updates (check-only preview)."
            return
        }
        let optedIn = UserDefaults.standard.bool(forKey: AppUpdaterScanner.optInDefaultsKey)
        guard optedIn else {
            updaterStatusMessage = "Opt-In Network is currently OFF. Enable the consent switch first to check release feeds."
            return
        }

        isCheckingUpdates = true
        updaterStatusMessage = "Checking release feeds & Homebrew Casks (read-only, nothing will be installed)…"
        let currentInventory: [AppUpdateCandidate]
        if updateCandidates.isEmpty {
            currentInventory = await Task.detached(priority: .userInitiated) {
                AppUpdaterScanner().scanLocalInventory()
            }.value
        } else {
            currentInventory = updateCandidates
        }

        do {
            let scanner = AppUpdaterScanner()
            let checked = try await scanner.checkUpdates(for: currentInventory, optInNetworkConsent: optedIn)
            self.updateCandidates = checked
            let count = checked.filter(\.isUpdateAvailable).count
            self.updaterStatusMessage = count == 0
                ? "All checked apps are up to date (0 installs performed)."
                : "Found \(count) update\(count == 1 ? "" : "s") available — check-only mode never installs automatically."
        } catch {
            self.updaterStatusMessage = error.localizedDescription
        }
        isCheckingUpdates = false
    }

    func upgradeBrewCask(_ candidate: AppUpdateCandidate) async {
        guard let token = candidate.caskToken, !DemoMode.isEnabled else { return }
        isCheckingUpdates = true
        updaterStatusMessage = "Upgrading \(candidate.appName) via Homebrew Cask (\(token))…"
        let res = await AppUpdaterScanner.upgradeBrewCask(token: token)
        updaterStatusMessage = res.message
        isCheckingUpdates = false
        if res.ok {
            await checkAppUpdatesOptIn()
        }
    }
}
