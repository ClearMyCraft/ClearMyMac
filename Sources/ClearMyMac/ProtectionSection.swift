import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ScanningCore
import ToolkitScanning
import CleaningCore

@MainActor
final class ProtectionEngine: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case pushAlerts = "Web Push Alerts"
        case persistence = "Persistence Audit"
        case privacy = "Privacy Traces"
        case extensions = "Browser Extensions"
        case scrubber = "Metadata & Links"

        var id: String { rawValue }
    }

    enum Phase: Equatable {
        case idle
        case scanning
        case browsing
        case removing
        case done(freed: Int64, removed: Int, failed: Int, label: String)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle {
        didSet { SoundFX.phaseChanged(from: oldValue, to: phase) }
    }
    @Published private(set) var pushResults: BrowserPushScanResults?
    @Published private(set) var persistenceFindings: [PersistenceFinding] = []
    @Published private(set) var privacy: PrivacyTracesScanResults?
    @Published private(set) var extensions: BrowserExtensionsScanResults?
    @Published private(set) var selectedPushIDs = Set<String>()
    @Published private(set) var selectedPersistenceIDs = Set<String>()
    @Published private(set) var selectedTraces = Set<String>()
    @Published private(set) var selectedExtensions = Set<String>()
    @Published private(set) var scrubItems: [ScrubbableMetadataItem] = []
    @Published private(set) var scrubStatusMessage: String?
    @Published var clipboardInput: String = ""
    @Published private(set) var clipboardResult: ClipboardSanitizer.Result?
    @Published private(set) var clipboardFeedback: String?
    @Published private(set) var progress = 0.0
    @Published private(set) var progressText = ""
    @Published var tab: Tab = .pushAlerts
    @Published var moveToTrash = true
    @Published var showOverview = true

    private var scanTask: Task<Void, Never>?

    var isBusy: Bool {
        switch phase {
        case .scanning, .removing: return true
        default: return false
        }
    }

    init() {
        if DemoMode.isEnabled { loadDemo() }
    }

    func loadDemo() {
        pushResults = DemoData.pushPermissions
        persistenceFindings = DemoData.persistenceFindings
        privacy = DemoData.privacy
        extensions = DemoData.extensions
        scrubItems = DemoData.scrubItems
        selectedPushIDs = Set(
            DemoData.pushPermissions.permissions
                .filter { $0.risk >= .suspicious }
                .map(\.id)
        )
        selectedPersistenceIDs = Set(
            DemoData.persistenceFindings
                .filter { $0.canMoveToTrash && $0.severity == .highRisk }
                .map(\.id)
        )
        selectedTraces = Set(allTraces.map(\.id))
        selectedExtensions = []
        clipboardInput = "https://example.org/release-notes?utm_source=newsletter&utm_medium=email&fbclid=IwAR3x91LmQ"
        clipboardResult = ClipboardSanitizer.sanitize(clipboardInput)
        progress = 1
        showOverview = true
        phase = .browsing
    }

    func startScan() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }
        pushResults = nil
        persistenceFindings = []
        privacy = nil
        extensions = nil
        selectedPushIDs = []
        selectedPersistenceIDs = []
        selectedTraces = []
        selectedExtensions = []
        progress = 0
        progressText = "Preparing…"
        phase = .scanning
        scanTask = Task { await runScan() }
    }

    func backToOverview() { showOverview = true }

    func startOver() {
        guard !isBusy else { return }
        pushResults = nil
        persistenceFindings = []
        privacy = nil
        extensions = nil
        selectedPushIDs = []
        selectedPersistenceIDs = []
        selectedTraces = []
        selectedExtensions = []
        showOverview = true
        phase = .idle
    }

    func open(_ tab: Tab) {
        self.tab = tab
        if tab == .scrubber {
            refreshClipboardPreview()
        }
        showOverview = false
    }

    func cancel() {
        guard phase == .scanning else { return }
        scanTask?.cancel()
        scanTask = nil
        phase = privacy == nil ? .idle : .browsing
    }

    private func runScan() async {
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let pushSink = ProgressSink { fraction, text in
            await sink.report(fraction * 0.35, text)
        }
        let privacySink = ProgressSink { fraction, text in
            await sink.report(0.35 + fraction * 0.30, text)
        }
        let extensionSink = ProgressSink { fraction, text in
            await sink.report(0.65 + fraction * 0.35, text)
        }
        async let pushTask = offMain {
            await BrowserPushScanner().scan(sink: pushSink)
        }
        async let privacyTask = offMain {
            await PrivacyTracesScanner().scan(sink: privacySink)
        }
        async let extensionTask = offMain {
            await BrowserExtensionScanner().scan(sink: extensionSink)
        }
        async let persistenceTask = offMain {
            AdwarePersistenceScanner().scan()
        }
        let (pushFound, privacyResults, extensionResults, persistenceFound) = await (pushTask, privacyTask, extensionTask, persistenceTask)
        guard !Task.isCancelled else { return }

        pushResults = pushFound
        persistenceFindings = persistenceFound
        privacy = privacyResults
        extensions = extensionResults
        // Pre-select only high-risk/suspicious web-push domains so trusted sites stay untouched unless chosen
        selectedPushIDs = Set(pushFound.permissions.filter { $0.risk >= .suspicious }.map(\.id))
        selectedPersistenceIDs = Set(persistenceFound.filter { $0.canMoveToTrash && $0.severity == .highRisk }.map(\.id))
        selectedTraces = Set(privacyResults.groups.flatMap { $0.traces }.map(\.id))
        selectedExtensions = []
        refreshClipboardPreview()
        progress = 1
        showOverview = true
        phase = .browsing
    }

    private func applyProgress(_ fraction: Double, _ text: String) {
        progress = fraction
        progressText = text
    }

    var allPushPermissions: [BrowserPushPermission] {
        pushResults?.permissions ?? []
    }

    var allHijackPolicies: [BrowserHijackPolicy] {
        pushResults?.hijackPolicies ?? []
    }

    var allTraces: [TraceRecord] {
        privacy?.groups.flatMap { $0.traces } ?? []
    }

    var allExtensions: [BrowserExtension] {
        extensions?.extensions ?? []
    }

    var selectedPushItems: [BrowserPushPermission] {
        allPushPermissions.filter { selectedPushIDs.contains($0.id) }
    }

    var selectedTraceRecords: [TraceRecord] {
        allTraces.filter { selectedTraces.contains($0.id) }
    }

    var selectedExtensionItems: [BrowserExtension] {
        allExtensions.filter { selectedExtensions.contains($0.id) && $0.browser != .safari }
    }

    var runningSelectedBrowsers: [BrowserKind] {
        guard tab == .pushAlerts else { return [] }
        let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let involved = Set(selectedPushItems.map(\.browser))
        return BrowserKind.allCases.filter { kind in
            involved.contains(kind) && kind.bundleIdentifiers.contains(where: { runningIDs.contains($0) })
        }
    }

    private var scopedTraces: [TraceRecord] { tab == .privacy ? selectedTraceRecords : [] }
    private var scopedExtensions: [BrowserExtension] { tab == .extensions ? selectedExtensionItems : [] }
    private var scopedPush: [BrowserPushPermission] { tab == .pushAlerts ? selectedPushItems : [] }
    private var scopedPersistence: [PersistenceFinding] {
        tab == .persistence ? persistenceFindings.filter { selectedPersistenceIDs.contains($0.id) && $0.canMoveToTrash } : []
    }

    var selectedBytes: Int64 {
        scopedTraces.map(\.bytes).reduce(0, +)
            + scopedExtensions.map(\.bytes).reduce(0, +)
            + Int64(scopedPersistence.count * 4_096)
    }

    var selectedCount: Int {
        switch tab {
        case .pushAlerts: return scopedPush.count
        case .persistence: return scopedPersistence.count
        case .privacy: return scopedTraces.count
        case .extensions: return scopedExtensions.count
        case .scrubber: return scrubItems.count
        }
    }

    var selectedNames: [String] {
        switch tab {
        case .pushAlerts:
            return scopedPush.map { "\($0.displayHost) (\($0.browser.rawValue))" }
        case .persistence:
            return scopedPersistence.map { "\($0.title) [\($0.ruleID)]" }
        case .privacy:
            return scopedTraces.sorted { $0.bytes > $1.bytes }.map(\.name)
        case .extensions:
            return scopedExtensions.map { "\($0.name) (\($0.browser.rawValue))" }
        case .scrubber:
            return scrubItems.map { $0.url.lastPathComponent }
        }
    }

    func togglePush(_ item: BrowserPushPermission) {
        if selectedPushIDs.contains(item.id) {
            selectedPushIDs.remove(item.id)
        } else {
            selectedPushIDs.insert(item.id)
        }
    }

    func toggleTrace(_ trace: TraceRecord) {
        if selectedTraces.contains(trace.id) {
            selectedTraces.remove(trace.id)
        } else {
            selectedTraces.insert(trace.id)
        }
    }

    func toggleExtension(_ extensionItem: BrowserExtension) {
        guard extensionItem.browser != .safari else { return }
        if selectedExtensions.contains(extensionItem.id) {
            selectedExtensions.remove(extensionItem.id)
        } else {
            selectedExtensions.insert(extensionItem.id)
        }
    }

    func togglePersistence(_ finding: PersistenceFinding) {
        guard finding.canMoveToTrash else { return }
        if selectedPersistenceIDs.contains(finding.id) {
            selectedPersistenceIDs.remove(finding.id)
        } else {
            selectedPersistenceIDs.insert(finding.id)
        }
    }

    func setAll(_ enabled: Bool) {
        switch tab {
        case .pushAlerts:
            selectedPushIDs = enabled ? Set(allPushPermissions.map(\.id)) : []
        case .persistence:
            selectedPersistenceIDs = enabled ? Set(persistenceFindings.filter(\.canMoveToTrash).map(\.id)) : []
        case .privacy:
            selectedTraces = enabled ? Set(allTraces.map(\.id)) : []
        case .extensions:
            selectedExtensions = enabled ? Set(allExtensions.filter { $0.browser != .safari }.map(\.id)) : []
        case .scrubber:
            if !enabled { scrubItems = [] }
        }
    }

    func selectOnlyRiskyPush() {
        selectedPushIDs = Set(allPushPermissions.filter { $0.risk >= .suspicious }.map(\.id))
    }

    func removeSelected(quitRunningBrowsers: Bool = false) async {
        guard !isBusy, !DemoMode.isEnabled else { return }

        if tab == .pushAlerts {
            let items = scopedPush
            guard !items.isEmpty else { return }
            phase = .removing
            progress = 0.15
            if quitRunningBrowsers {
                progressText = "Closing open browsers cleanly…"
                let bundleIDs = Set(runningSelectedBrowsers.flatMap(\.bundleIdentifiers))
                for app in NSWorkspace.shared.runningApplications {
                    if let bid = app.bundleIdentifier, bundleIDs.contains(bid) {
                        app.terminate()
                    }
                }
                try? await Task.sleep(for: .milliseconds(650))
            }
            progress = 0.55
            progressText = "Backing up profiles & revoking web push permissions…"
            let outcome = await Task.detached(priority: .userInitiated) {
                BrowserPushCleaner.revoke(items)
            }.value

            if outcome.revokedCount > 0, let existing = pushResults {
                let revokedSet = Set(items.map(\.id))
                let remaining = existing.permissions.filter { !revokedSet.contains($0.id) }
                pushResults = BrowserPushScanResults(
                    permissions: remaining,
                    hijackPolicies: existing.hijackPolicies,
                    safariNeedsAccess: existing.safariNeedsAccess
                )
                selectedPushIDs.subtract(revokedSet)
            }
            phase = .done(
                freed: 0,
                removed: outcome.revokedCount,
                failed: outcome.failedCount,
                label: "push site\(outcome.revokedCount == 1 ? "" : "s") blocked"
            )
            applyProgress(1, "Done")
            return
        }

        let traces = scopedTraces
        let extensionItems = scopedExtensions
        let persistenceItems = scopedPersistence
        guard !traces.isEmpty || !extensionItems.isEmpty || !persistenceItems.isEmpty else { return }
        phase = .removing
        progress = 0
        progressText = "Removing selected items…"

        var targets = traces.map { RemovalTarget(url: $0.url, bytes: $0.bytes) }
        targets.append(contentsOf: extensionItems.map { RemovalTarget(url: $0.directory, bytes: $0.bytes) })
        for finding in persistenceItems {
            if let path = finding.path {
                targets.append(RemovalTarget(url: path, bytes: 4_096, safetyReason: finding.safetyNote))
            }
        }
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)
        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink, sectionName: "Protection")
        }.value

        let failedPaths = Set(outcome.failed)
        let removedPaths = Set(targets.map(\.url.path)).subtracting(failedPaths)
        selectedTraces.subtract(removedPaths)
        selectedExtensions.subtract(removedPaths)
        persistenceFindings.removeAll { item in
            guard let p = item.path?.path else { return false }
            return removedPaths.contains(p)
        }
        selectedPersistenceIDs = selectedPersistenceIDs.filter { id in
            persistenceFindings.contains(where: { $0.id == id })
        }

        applyPrivacyUpdate(removedPaths: removedPaths)
        applyExtensionUpdate(removedPaths: removedPaths)

        let removedCount = targets.count - failedPaths.count
        phase = .done(
            freed: outcome.freed,
            removed: removedCount,
            failed: failedPaths.count,
            label: "item\(removedCount == 1 ? "" : "s")"
        )
        applyProgress(1, "Done")
    }

    // MARK: Metadata Scrubber & Clipboard Sanitizer

    func addScrubFiles(_ urls: [URL]) {
        guard !DemoMode.isEnabled else { return }
        Task {
            let inspected: [ScrubbableMetadataItem] = await Task.detached(priority: .userInitiated) {
                urls.compactMap { PrivacyScrubber.inspect($0.standardizedFileURL) }
            }.value
            var existing = Set(scrubItems.map(\.id))
            for item in inspected where existing.insert(item.id).inserted {
                scrubItems.append(item)
            }
            scrubStatusMessage = nil
        }
    }

    func removeScrubItem(_ item: ScrubbableMetadataItem) {
        scrubItems.removeAll { $0.id == item.id }
    }

    func clearScrubQueue() {
        scrubItems = []
        scrubStatusMessage = nil
    }

    func exportScrubbedCopies(replaceOriginalsViaTrash: Bool = false) async {
        guard !scrubItems.isEmpty, !DemoMode.isEnabled else { return }
        let snapshot = scrubItems
        let summary = await Task.detached(priority: .userInitiated) { () -> (Int, Int) in
            var ok = 0
            var fail = 0
            for entry in snapshot {
                do {
                    if replaceOriginalsViaTrash {
                        let tempOut = entry.url.deletingLastPathComponent()
                            .appendingPathComponent(".clearmymac-scrub-\(UUID().uuidString).\(entry.url.pathExtension)")
                        _ = try PrivacyScrubber.scrubCopy(of: entry.url, to: tempOut)
                        try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
                        try FileManager.default.moveItem(at: tempOut, to: entry.url)
                    } else {
                        _ = try PrivacyScrubber.scrubCopy(of: entry.url)
                    }
                    ok += 1
                } catch {
                    fail += 1
                }
            }
            return (ok, fail)
        }.value

        if replaceOriginalsViaTrash {
            addScrubFiles(snapshot.map(\.url))
        }
        let modeLabel = replaceOriginalsViaTrash ? "replaced (originals in Trash)" : "saved as *-clean copies"
        scrubStatusMessage = summary.1 == 0
            ? "Scrubbed metadata from \(summary.0) file\(summary.0 == 1 ? "" : "s") — \(modeLabel)."
            : "Scrubbed \(summary.0) file\(summary.0 == 1 ? "" : "s"), \(summary.1) failed."
        SoundFX.play(.success)
    }

    func refreshClipboardPreview() {
        guard !DemoMode.isEnabled else { return }
        let current = NSPasteboard.general.string(forType: .string) ?? ""
        clipboardInput = current
        clipboardResult = ClipboardSanitizer.sanitize(current)
    }

    func updateClipboardInput(_ text: String) {
        clipboardInput = text
        clipboardResult = ClipboardSanitizer.sanitize(text)
    }

    func sanitizeClipboardNow() {
        let target = clipboardInput.isEmpty
            ? (NSPasteboard.general.string(forType: .string) ?? "")
            : clipboardInput
        let res = ClipboardSanitizer.sanitize(target)
        clipboardInput = res.cleaned
        clipboardResult = res
        if !DemoMode.isEnabled {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(res.cleaned, forType: .string)
        }
        clipboardFeedback = res.didClean
            ? "Cleaned \(res.strippedParameters.count) tracking parameter\(res.strippedParameters.count == 1 ? "" : "s") & copied!"
            : "No tracking query parameters detected."
    }

    func clearSystemClipboard() {
        if !DemoMode.isEnabled {
            NSPasteboard.general.clearContents()
        }
        clipboardInput = ""
        clipboardResult = nil
        clipboardFeedback = "Clipboard cleared."
    }

    private func applyPrivacyUpdate(removedPaths: Set<String>) {
        guard let privacy else { return }
        let groups = privacy.groups.compactMap { group -> PrivacyTraceGroup? in
            let remaining = group.traces.filter { !removedPaths.contains($0.id) }
            guard !remaining.isEmpty else { return nil }
            return PrivacyTraceGroup(category: group.category, traces: remaining)
        }
        self.privacy = PrivacyTracesScanResults(groups: groups)
    }

    private func applyExtensionUpdate(removedPaths: Set<String>) {
        guard let extensions else { return }
        let remaining = extensions.extensions.filter { !removedPaths.contains($0.id) }
        self.extensions = BrowserExtensionsScanResults(
            extensions: remaining,
            safariNeedsAccess: extensions.safariNeedsAccess
        )
    }

    func dismissSummary() {
        phase = .browsing
    }
}

struct ProtectionView: View {
    @EnvironmentObject private var engine: ProtectionEngine

    var body: some View {
        switch engine.phase {
        case .idle: ProtectionIntroView()
        case .scanning: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: { engine.cancel() })
        case .browsing:
            if engine.showOverview { ProtectionOverview() } else { ProtectionBrowserView() }
        case .removing: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: nil)
        case .done(let freed, let removed, let failed, let label):
            SectionDoneView(freed: freed, removed: removed, failed: failed, what: label, onDone: { engine.dismissSummary() })
        case .failed(let message): SectionFailureView(message: message) { engine.startScan() }
        }
    }
}

struct ProtectionIntroView: View {
    @EnvironmentObject private var engine: ProtectionEngine

    var body: some View {
        SectionHero(
            section: .protection,
            title: "Protection",
            subtitle: "Block rogue browser push alerts, wipe digital traces, and scrub hidden file & link trackers.",
            features: [
                HeroFeature(icon: "bell.slash.fill", title: "Scam browser push alert revoker"),
                HeroFeature(icon: "clock.arrow.circlepath", title: "Privacy traces & hijacker policy audit"),
                HeroFeature(icon: "location.slash.fill", title: "EXIF / PDF metadata & tracking-link scrubber"),
            ],
            satellites: ["bell.slash.fill", "eye.slash.fill", "puzzlepiece.extension.fill", "location.slash.fill"],
            action: { engine.startScan() }
        )
    }
}

struct ProtectionBrowserView: View {
    @EnvironmentObject private var engine: ProtectionEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var pendingRemove = false

    var body: some View {
        VStack(spacing: 0) {
            ProtectionHeader()
            ProtectionTabStrip()
            GlowDivider()
            ScrollView {
                LazyVStack(spacing: 10) {
                    switch engine.tab {
                    case .pushAlerts:
                        pushAlertsContent
                    case .persistence:
                        persistenceAuditContent
                    case .privacy:
                        privacyGroups
                    case .extensions:
                        extensionRows
                    case .scrubber:
                        MetadataAndLinksScrubberView()
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
            }
            if engine.tab != .scrubber {
                ProtectionFooter(pendingRemove: $pendingRemove)
            }
        }
        .confirmationDialog(
            localizer.tr(engine.tab == .pushAlerts ? "Block \(engine.selectedCount) Websites" : "Remove selected items?"),
            isPresented: $pendingRemove,
            titleVisibility: .visible
        ) {
            if engine.tab == .pushAlerts {
                Button(localizer.tr("Block \(engine.selectedCount) Websites"), role: .destructive) {
                    Task { await engine.removeSelected(quitRunningBrowsers: !engine.runningSelectedBrowsers.isEmpty) }
                }
            } else {
                Button(
                    localizer.tr("Remove (\(Theme.byteString(engine.selectedBytes)))"),
                    role: .destructive
                ) {
                    Task { await engine.removeSelected() }
                }
            }
            Button(localizer.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(overviewNameList(engine.selectedNames) + "\n\n" + localizer.tr(engine.tab == .pushAlerts
                ? "Automatic backup saved before revoking browser push permissions."
                : (engine.moveToTrash
                    ? "Items are moved to the Trash — you can still restore them."
                    : "Items are deleted permanently. This cannot be undone.")))
        }
    }

    @ViewBuilder
    private var pushAlertsContent: some View {
        if !engine.allHijackPolicies.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .foregroundStyle(.orange)
                    Text(localizer.tr("Browser Policy Overrides Detected (\(engine.allHijackPolicies.count))"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                }
                ForEach(engine.allHijackPolicies) { policy in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(policy.browserName) · \(policy.key)")
                                .font(.system(size: 12, weight: .semibold))
                            Text(policy.valueSummary)
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Button(localizer.tr("Reveal")) {
                            NSWorkspace.shared.activateFileViewerSelecting([policy.plistURL])
                        }
                        .buttonStyle(.glassPill)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 3)
                }
            }
            .padding(14)
            .glassCard(cornerRadius: 10, glow: .orange)
        }

        if !engine.allPushPermissions.isEmpty {
            ForEach(engine.allPushPermissions) { item in
                PushPermissionRow(
                    item: item,
                    isSelected: engine.selectedPushIDs.contains(item.id),
                    onToggle: { engine.togglePush(item) }
                )
            }
        } else {
            emptyBlock(icon: "bell.badge.slash", text: "No websites are allowed to push desktop alerts")
        }

        if engine.pushResults?.safariNeedsAccess == true {
            HStack(spacing: 8) {
                Image(systemName: "lock")
                    .font(.system(size: 12))
                Text(localizer.tr("Grant Full Disk Access to also audit Safari notification permissions."))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.top, 6)
        }
    }

    @ViewBuilder
    private var persistenceAuditContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(localizer.tr("Rule-based 100% offline audit of LaunchAgents, LaunchDaemons, Browser Managed Policies, PAC Proxies, and Configuration Profiles. Every flag discloses its exact rule ID and reason."))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.bottom, 4)

        if engine.persistenceFindings.isEmpty {
            emptyBlock(icon: "checkmark.shield.fill", text: "No suspicious persistence plists, proxy hijacks, or policy overrides found")
        } else {
            ForEach(engine.persistenceFindings) { finding in
                let isSelected = engine.selectedPersistenceIDs.contains(finding.id)
                let sevColor: Color = finding.severity == .highRisk ? Theme.glowPink : (finding.severity == .review ? .orange : Theme.glowCyan)
                HStack(alignment: .top, spacing: 12) {
                    if finding.canMoveToTrash {
                        GlassCheck(isOn: isSelected, size: 20)
                            .padding(.top, 2)
                            .onTapGesture { engine.togglePersistence(finding) }
                    } else {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(sevColor)
                            .frame(width: 20)
                            .padding(.top, 2)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(finding.title)
                                .font(.system(size: 13, weight: .semibold))
                            Text(localizer.tr(finding.surface.rawValue))
                                .font(.system(size: 9.5, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.white.opacity(0.10)))
                                .foregroundStyle(Theme.textSecondary)
                            Text("\(localizer.tr(finding.severity.label)) · \(finding.ruleID)")
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(sevColor.opacity(0.18)))
                                .foregroundStyle(sevColor)
                        }
                        Text(localizer.tr(finding.flagReason))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textPrimary.opacity(0.9))
                        Text(localizer.tr(finding.safetyNote))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textSecondary)
                        if let path = finding.path {
                            Text(path.path.replacingOccurrences(of: DemoMode.homePath, with: "~"))
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    Spacer()
                    if let path = finding.path {
                        Button(localizer.tr("Reveal")) {
                            NSWorkspace.shared.activateFileViewerSelecting([path])
                        }
                        .buttonStyle(.glassPill)
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassCard(cornerRadius: 10)
                .contentShape(Rectangle())
                .accessibleRow(selected: finding.canMoveToTrash ? isSelected : nil) {
                    if finding.canMoveToTrash { engine.togglePersistence(finding) }
                }
            }
        }
    }

    @ViewBuilder
    private var privacyGroups: some View {
        if let groups = engine.privacy?.groups, !groups.isEmpty {
            ForEach(groups) { group in
                PrivacyGroupCard(group: group)
            }
        } else {
            emptyBlock(icon: "sparkles", text: "No privacy traces left")
        }
    }

    @ViewBuilder
    private var extensionRows: some View {
        if let results = engine.extensions {
            if results.extensions.isEmpty && !results.safariNeedsAccess {
                emptyBlock(icon: "puzzlepiece", text: "No browser extensions found")
            }
            ForEach(results.extensions) { item in
                ExtensionRow(
                    item: item,
                    isSelected: engine.selectedExtensions.contains(item.id),
                    onToggle: { engine.toggleExtension(item) }
                )
            }
            if results.safariNeedsAccess {
                HStack(spacing: 8) {
                    Image(systemName: "lock")
                        .font(.system(size: 12))
                    Text(localizer.tr("Safari extensions need Full Disk Access to be listed"))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        } else {
            emptyBlock(icon: "puzzlepiece", text: "No browser extensions found")
        }
    }

    private func emptyBlock(icon: String, text: String) -> some View {
        VStack(spacing: 10) {
            Spacer().frame(height: 40)
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(Theme.accent)
            Text(localizer.tr(text))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

private struct ProtectionTabStrip: View {
    @EnvironmentObject private var engine: ProtectionEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ProtectionEngine.Tab.allCases) { tab in
                let active = engine.tab == tab
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                        engine.open(tab)
                    }
                } label: {
                    Text(localizer.tr(tab.rawValue))
                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? .white : Theme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(active ? Color.white.opacity(0.16) : Color.white.opacity(0.05))
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 10)
    }
}

private struct PushPermissionRow: View {
    let item: BrowserPushPermission
    let isSelected: Bool
    let onToggle: () -> Void
    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    private var badgeColor: Color {
        switch item.risk {
        case .highRisk: return Theme.glowPink
        case .suspicious: return .orange
        case .standard: return .green
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
                .contentShape(Rectangle())
                .onTapGesture { onToggle() }

            Image(systemName: item.risk >= .suspicious ? "bell.badge.waveform.fill" : "bell.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(badgeColor)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.displayHost)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(item.browser.rawValue)
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                        .foregroundStyle(Theme.textSecondary)
                    if item.profileName != "Default" && item.profileName != "Safari" {
                        Text(item.profileName)
                            .font(.system(size: 9.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Text(localizer.tr(item.risk.rawValue))
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(badgeColor.opacity(0.18)))
                        .foregroundStyle(badgeColor)
                }
                Text(localizer.tr(item.riskReason))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassCard(cornerRadius: 10)
        .background(HoverHighlight(active: hover, cornerRadius: 10))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibleRow(selected: isSelected) { onToggle() }
        .fileContextMenu(url: item.storeURL)
    }
}

private struct MetadataAndLinksScrubberView: View {
    @EnvironmentObject private var engine: ProtectionEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 1. Clipboard Tracking-URL Sanitizer Card
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "link.badge.plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.glowCyan)
                    Text(localizer.tr("Clipboard Tracking-Link Sanitizer"))
                        .font(.system(size: 14.5, weight: .semibold))
                    Spacer()
                    Button(localizer.tr("Read Clipboard")) { engine.refreshClipboardPreview() }
                        .buttonStyle(.glassPill)
                        .controlSize(.small)
                    Button(localizer.tr("Wipe Clipboard")) { engine.clearSystemClipboard() }
                        .buttonStyle(.glassPill)
                        .controlSize(.small)
                }

                Text(localizer.tr("Strips hidden tracking parameters (utm_*, fbclid, gclid, igshid, si, mc_eid, mkt_tok, ref_) locally before you share links."))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)

                TextField(
                    localizer.tr("Paste or inspect a URL with tracking parameters…"),
                    text: Binding(
                        get: { engine.clipboardInput },
                        set: { engine.updateClipboardInput($0) }
                    )
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))

                HStack {
                    if let res = engine.clipboardResult, res.didClean {
                        Text("\(localizer.tr("Cleaned \(res.strippedParameters.count) trackers")): \(res.strippedParameters.joined(separator: ", "))")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.glowCyan)
                    } else if let feedback = engine.clipboardFeedback {
                        Text(localizer.tr(feedback))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                    } else {
                        Text(localizer.tr("Clipboard runs 100% offline — nothing leaves your Mac."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    Button {
                        engine.sanitizeClipboardNow()
                    } label: {
                        Label(localizer.tr("Sanitize & Copy Clean Link"), systemImage: "sparkles")
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.glow)
                }
            }
            .padding(16)
            .glassCard(cornerRadius: 12)

            // 2. EXIF / GPS & PDF Document Metadata Scrubber Card
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "location.slash.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.glowPurple)
                    Text(localizer.tr("Photo & PDF Metadata Scrubber"))
                        .font(.system(size: 14.5, weight: .semibold))
                    Spacer()
                    Button(localizer.tr("Choose Files…")) { pickFiles() }
                        .buttonStyle(.glassPill)
                        .controlSize(.small)
                    if !engine.scrubItems.isEmpty {
                        Button(localizer.tr("Clear List")) { engine.clearScrubQueue() }
                            .buttonStyle(.glassPill)
                            .controlSize(.small)
                    }
                }

                Text(localizer.tr("Drop JPEG, PNG, HEIC, TIFF, WebP, or PDF files to strip GPS coordinates, camera serials, device maker notes, and PDF author/creator history."))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)

                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            dropTargeted ? Theme.glowCyan : Color.white.opacity(0.16),
                            style: StrokeStyle(lineWidth: dropTargeted ? 2 : 1, dash: [6, 4])
                        )
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(dropTargeted ? 0.08 : 0.03))
                        )

                    if engine.scrubItems.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(Theme.textSecondary)
                            Text(localizer.tr("Drop photos or PDFs here, or click Choose Files…"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .padding(.vertical, 24)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(engine.scrubItems) { item in
                                HStack(spacing: 10) {
                                    Image(nsImage: FileIcon.image(forPath: item.url.path))
                                        .resizable()
                                        .frame(width: 24, height: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.url.lastPathComponent)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .lineLimit(1)
                                        Text(item.detectedTags.isEmpty
                                            ? localizer.tr("Clean — no embedded GPS/EXIF/author tags detected")
                                            : item.detectedTags.joined(separator: " · "))
                                            .font(.system(size: 11))
                                            .foregroundStyle(item.detectedTags.isEmpty ? .green : .orange)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(Theme.byteString(item.bytes))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(Theme.textSecondary)
                                    Button {
                                        engine.removeScrubItem(item)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(Theme.textTertiary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)))
                            }
                        }
                        .padding(10)
                    }
                }
                .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                    handleDrop(providers)
                }

                HStack {
                    if let status = engine.scrubStatusMessage {
                        Text(localizer.tr(status))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.green)
                    } else {
                        Text(localizer.tr("Pixel resolution & color profiles stay intact."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    Button(localizer.tr("Scrub In-Place (Trash Originals)")) {
                        Task { await engine.exportScrubbedCopies(replaceOriginalsViaTrash: true) }
                    }
                    .buttonStyle(.glassPill)
                    .disabled(engine.scrubItems.isEmpty)

                    Button {
                        Task { await engine.exportScrubbedCopies(replaceOriginalsViaTrash: false) }
                    } label: {
                        Label(localizer.tr("Save Clean Copies"), systemImage: "checkmark.shield.fill")
                            .padding(.horizontal, 6)
                    }
                    .buttonStyle(.glow)
                    .disabled(engine.scrubItems.isEmpty)
                }
            }
            .padding(16)
            .glassCard(cornerRadius: 12)
        }
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .pdf]
        if panel.runModal() == .OK {
            engine.addScrubFiles(panel.urls)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                guard let raw = data as? Data,
                      let url = URL(dataRepresentation: raw, relativeTo: nil) else { return }
                Task { @MainActor in
                    engine.addScrubFiles([url])
                }
            }
        }
        return accepted
    }
}

private struct PrivacyGroupCard: View {
    let group: PrivacyTraceGroup
    @EnvironmentObject private var engine: ProtectionEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: group.category.symbol)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.accent)
                Text(localizer.tr(group.category.rawValue))
                    .font(.system(size: 14, weight: .semibold))
                Text("· \(localizer.tr("\(group.traces.count) files"))")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(Theme.byteString(group.totalBytes))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            ForEach(group.traces) { trace in
                TraceRow(
                    trace: trace,
                    isSelected: engine.selectedTraces.contains(trace.id),
                    onToggle: { engine.toggleTrace(trace) }
                )
            }
        }
        .glassCard(cornerRadius: 10)
    }
}

private struct TraceRow: View {
    let trace: TraceRecord
    let isSelected: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 19)
                .contentShape(Rectangle())
                .onTapGesture { onToggle() }
            Image(nsImage: FileIcon.image(forPath: trace.url.path))
                .resizable()
                .frame(width: 24, height: 24)
            Text(trace.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Spacer()
            Text(Theme.byteString(trace.bytes))
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .accessibleRow(selected: isSelected) { onToggle() }
        .fileContextMenu(url: trace.url)
    }
}

private struct ExtensionRow: View {
    let item: BrowserExtension
    let isSelected: Bool
    let onToggle: () -> Void

    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
                .contentShape(Rectangle())
                .onTapGesture { onToggle() }
            Image(nsImage: FileIcon.image(forPath: item.directory.path))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(item.browser.rawValue)
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.gray.opacity(0.18)))
                        .foregroundStyle(.gray)
                    if !item.version.isEmpty {
                        Text(item.version)
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Text(item.directory.path)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(Theme.byteString(item.bytes))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(HoverHighlight(active: hover, cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibleRow(selected: isSelected) { onToggle() }
        .fileContextMenu(url: item.directory)
        .opacity(isSelected ? 1 : 0.88)
        .disabledIf(item.browser == .safari)
    }
}

private extension View {
    @ViewBuilder
    func disabledIf(_ condition: Bool) -> some View {
        if condition {
            opacity(0.4).allowsHitTesting(false)
        } else {
            self
        }
    }
}

private struct ProtectionHeader: View {
    @EnvironmentObject private var engine: ProtectionEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(alignment: .center) {
            OverviewBackButton { engine.backToOverview() }
            VStack(alignment: .leading, spacing: 2) {
                OverviewBreadcrumb(parent: "Protection", current: engine.tab.rawValue)
                Text(localizer.tr(headerTitle))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.accent)
                Text(localizer.tr(headerCaption))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            if engine.tab != .scrubber {
                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 10) {
                        if engine.tab == .pushAlerts && (engine.pushResults?.highRiskCount ?? 0) > 0 {
                            Button(localizer.tr("Select Risky Only")) { engine.selectOnlyRiskyPush() }
                                .buttonStyle(.link)
                                .font(.caption)
                        }
                        Button(localizer.tr("Select All")) { engine.setAll(true) }
                            .buttonStyle(.link)
                            .font(.caption)
                        Button(localizer.tr("Deselect All")) { engine.setAll(false) }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 10)
    }

    private var headerTitle: String {
        switch engine.tab {
        case .pushAlerts:
            let count = engine.allPushPermissions.count
            return "\(count) \(count == 1 ? "site" : "sites")"
        case .persistence:
            let count = engine.persistenceFindings.count
            return "\(count) \(count == 1 ? "finding" : "findings")"
        case .privacy:
            return Theme.byteString(engine.privacy?.totalBytes ?? 0)
        case .extensions:
            return Theme.byteString(engine.allExtensions.map(\.bytes).reduce(0, +))
        case .scrubber:
            return "Local Scrubber"
        }
    }

    private var headerCaption: String {
        switch engine.tab {
        case .pushAlerts:
            let risky = engine.pushResults?.highRiskCount ?? 0
            return risky > 0
                ? "\(risky) flagged as scareware or high-spam · profile backups saved automatically"
                : "allowed to send browser desktop push alerts"
        case .persistence:
            return "offline rule-based audit across LaunchAgents, Daemons, browser policies & PAC proxies"
        case .privacy:
            return "retrievable privacy traces on this Mac"
        case .extensions:
            return "extensions installed across your browsers · click to remove"
        case .scrubber:
            return "strip photo GPS/EXIF, PDF author history, and URL tracking tags 100% offline"
        }
    }
}

private struct ProtectionFooter: View {
    @Binding var pendingRemove: Bool
    @EnvironmentObject private var engine: ProtectionEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack {
            if engine.tab == .pushAlerts {
                Text(localizer.tr("Automatic backup saved before revoking browser push permissions."))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Toggle(localizer.tr("Move to Trash (safe removal)"), isOn: $engine.moveToTrash)
                    .font(.caption)
                    .toggleStyle(.glassCheck)
            }
            Spacer()
            if engine.tab == .pushAlerts {
                Text(localizer.tr("\(engine.selectedCount) selected"))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                Button {
                    pendingRemove = true
                } label: {
                    Text(localizer.tr(engine.selectedCount == 0
                        ? "Select push sites first"
                        : "Block \(engine.selectedCount) Websites"))
                        .padding(.horizontal, 6)
                }
                .controlSize(.large)
                .buttonStyle(.glow)
                .disabled(engine.selectedCount == 0)
            } else {
                Text(localizer.tr("\(engine.selectedCount) selected · \(Theme.byteString(engine.selectedBytes))"))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                Button {
                    pendingRemove = true
                } label: {
                    Text(localizer.tr(engine.selectedCount == 0
                        ? "Select items first"
                        : "Remove \(engine.selectedCount) from \(engine.tab.rawValue) (\(Theme.byteString(engine.selectedBytes)))"))
                        .padding(.horizontal, 6)
                }
                .controlSize(.large)
                .buttonStyle(.glow)
                .disabled(engine.selectedCount == 0)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
        .glassBar()
    }
}
