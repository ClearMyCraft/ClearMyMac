import SwiftUI
import AppKit
import ScanningCore
import ToolkitScanning
import CleaningCore

@MainActor
final class ProtectionEngine: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case privacy = "Privacy Traces"
        case extensions = "Browser Extensions"

        var id: String { rawValue }
    }

    enum Phase: Equatable {
        case idle
        case scanning
        case browsing
        case removing
        case done(freed: Int64, removed: Int, failed: Int)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle {
        didSet { SoundFX.phaseChanged(from: oldValue, to: phase) }
    }
    @Published private(set) var privacy: PrivacyTracesScanResults?
    @Published private(set) var extensions: BrowserExtensionsScanResults?
    @Published private(set) var selectedTraces = Set<String>()
    @Published private(set) var selectedExtensions = Set<String>()
    @Published private(set) var progress = 0.0
    @Published private(set) var progressText = ""
    @Published var tab: Tab = .privacy
    @Published var moveToTrash = true

    var isBusy: Bool {
        switch phase {
        case .scanning, .removing: return true
        default: return false
        }
    }

    init() {
        if DemoMode.isEnabled { loadDemo() }
    }

    /// Demo mode: made-up privacy traces and browser extensions.
    func loadDemo() {
        privacy = DemoData.privacy
        extensions = DemoData.extensions
        selectedTraces = Set(allTraces.map(\.id))
        selectedExtensions = []
        progress = 1
        showOverview = true
        phase = .browsing
    }

    func startScan() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }
        privacy = nil
        extensions = nil
        selectedTraces = []
        selectedExtensions = []
        progress = 0
        progressText = "Preparing…"
        phase = .scanning
        scanTask = Task { await runScan() }
    }

    private var scanTask: Task<Void, Never>?

    // MARK: Overview navigation

    /// After a scan the section opens on a short brief; cards drill into the list.
    @Published var showOverview = true

    func backToOverview() { showOverview = true }
    /// Back to the section's start page with the results cleared, ready to run again.
    func startOver() {
        guard !isBusy else { return }
        privacy = nil
        extensions = nil
        selectedTraces = []
        selectedExtensions = []
        showOverview = true
        phase = .idle
    }

    func open(_ tab: Tab) {
        self.tab = tab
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
        let privacySink = ProgressSink { fraction, text in
            await sink.report(fraction * 0.4, text)
        }
        let extensionSink = ProgressSink { fraction, text in
            await sink.report(0.4 + fraction * 0.6, text)
        }
        let privacyResults = await offMain {
            await PrivacyTracesScanner().scan(sink: privacySink)
        }
        guard !Task.isCancelled else { return }
        let extensionResults = await offMain {
            await BrowserExtensionScanner().scan(sink: extensionSink)
        }
        guard !Task.isCancelled else { return }
        privacy = privacyResults
        extensions = extensionResults
        selectedTraces = Set(privacyResults.groups.flatMap { $0.traces }.map(\.id))
        // Extensions are things the user installed on purpose: none pre-selected.
        selectedExtensions = []
        progress = 1
        showOverview = true
        phase = .browsing
    }

    private func applyProgress(_ fraction: Double, _ text: String) {
        progress = fraction
        progressText = text
    }

    var allTraces: [TraceRecord] {
        privacy?.groups.flatMap { $0.traces } ?? []
    }

    var allExtensions: [BrowserExtension] {
        extensions?.extensions ?? []
    }

    var selectedTraceRecords: [TraceRecord] {
        allTraces.filter { selectedTraces.contains($0.id) }
    }

    var selectedExtensionItems: [BrowserExtension] {
        allExtensions.filter { selectedExtensions.contains($0.id) && $0.browser != .safari }
    }

    // Everything below follows the open list only: the Privacy page never
    // removes extensions and the Extensions page never removes traces.
    private var scopedTraces: [TraceRecord] { tab == .privacy ? selectedTraceRecords : [] }
    private var scopedExtensions: [BrowserExtension] { tab == .extensions ? selectedExtensionItems : [] }

    var selectedBytes: Int64 {
        scopedTraces.map(\.bytes).reduce(0, +) + scopedExtensions.map(\.bytes).reduce(0, +)
    }

    var selectedCount: Int { scopedTraces.count + scopedExtensions.count }

    var selectedNames: [String] {
        scopedTraces.sorted { $0.bytes > $1.bytes }.map(\.name) + scopedExtensions.map { "\($0.name) (\($0.browser.rawValue))" }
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

    func setAll(_ enabled: Bool) {
        switch tab {
        case .privacy: selectedTraces = enabled ? Set(allTraces.map(\.id)) : []
        case .extensions: selectedExtensions = enabled ? Set(allExtensions.filter { $0.browser != .safari }.map(\.id)) : []
        }
    }

    func removeSelected() async {
        let traces = scopedTraces
        let extensionItems = scopedExtensions
        guard !traces.isEmpty || !extensionItems.isEmpty, isBusy == false else { return }
        guard !DemoMode.isEnabled else { return } // demo mode never touches the disk
        phase = .removing
        progress = 0
        progressText = "Removing traces…"

        var targets = traces.map { RemovalTarget(url: $0.url, bytes: $0.bytes) }
        targets.append(contentsOf: extensionItems.map { RemovalTarget(url: $0.directory, bytes: $0.bytes) })
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)
        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink)
        }.value

        let failedPaths = Set(outcome.failed)
        let removedPaths = Set(targets.map(\.url.path)).subtracting(failedPaths)
        selectedTraces.subtract(removedPaths)
        selectedExtensions.subtract(removedPaths)

        applyPrivacyUpdate(removedPaths: removedPaths)
        applyExtensionUpdate(removedPaths: removedPaths)

        let removedCount = targets.count - failedPaths.count
        phase = .done(freed: outcome.freed, removed: removedCount, failed: failedPaths.count)
        applyProgress(1, "Done")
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
        case .done(let freed, let removed, let failed): SectionDoneView(freed: freed, removed: removed, failed: failed, what: "item\(removed == 1 ? "" : "s")", onDone: { engine.dismissSummary() })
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
            subtitle: "Wipe your digital footprints and keep an eye on what plugs into your browsers.",
            features: [
                HeroFeature(icon: "clock.arrow.circlepath", title: "Recent items & history"),
                HeroFeature(icon: "arrow.down.circle.fill", title: "Downloads history"),
                HeroFeature(icon: "puzzlepiece.extension.fill", title: "Browser extensions & cookies"),
            ],
            satellites: ["lock.fill", "eye.slash.fill", "puzzlepiece.extension.fill", "hand.raised.fill"],
            action: { engine.startScan() }
        )
    }
}

struct ProtectionBrowserView: View {
    @EnvironmentObject private var engine: ProtectionEngine
    @State private var pendingRemove = false

    var body: some View {
        VStack(spacing: 0) {
            ProtectionHeader()
            GlowDivider()
            ScrollView {
                LazyVStack(spacing: 8) {
                    switch engine.tab {
                    case .privacy:
                        privacyGroups
                    case .extensions:
                        extensionRows
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
            }
            ProtectionFooter(pendingRemove: $pendingRemove)
        }
        .confirmationDialog(
            "Remove \(engine.selectedCount) item\(engine.selectedCount == 1 ? "" : "s") from \(engine.tab.rawValue)?",
            isPresented: $pendingRemove,
            titleVisibility: .visible
        ) {
            Button(
                "Remove (\(Theme.byteString(engine.selectedBytes)))",
                role: .destructive
            ) {
                Task { await engine.removeSelected() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(overviewNameList(engine.selectedNames) + "\n\nOnly \(engine.tab.rawValue) is affected. " + (engine.moveToTrash
                ? "Items are moved to the Trash — you can restore them."
                : "Items are deleted permanently. This cannot be undone."))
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
                    Text("Safari extensions need Full Disk Access to be listed")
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
            Text(text)
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

private struct PrivacyGroupCard: View {
    let group: PrivacyTraceGroup
    @EnvironmentObject private var engine: ProtectionEngine

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: group.category.symbol)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.accent)
                Text(group.category.rawValue)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Text("· \(group.traces.count) file\(group.traces.count == 1 ? "" : "s")")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(Theme.byteString(group.totalBytes))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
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
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture { onToggle() }
    }
}

private struct ExtensionRow: View {
    let item: BrowserExtension
    let isSelected: Bool
    let onToggle: () -> Void

    @State private var hover = false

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
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.gray.opacity(0.18)))
                        .foregroundStyle(.gray)
                    if !item.version.isEmpty {
                        Text(item.version)
                            .font(.system(size: 10, design: .rounded))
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
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(HoverHighlight(active: hover, cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { onToggle() }
        .opacity(isSelected ? 1 : 0.85)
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

    var body: some View {
        HStack(alignment: .center) {
            OverviewBackButton { engine.backToOverview() }
            VStack(alignment: .leading, spacing: 2) {
                OverviewBreadcrumb(parent: "Protection", current: engine.tab.rawValue)
                Text(headerBytes)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.accent)
                Text(headerCaption)
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 10) {
                    Button("Select All") { engine.setAll(true) }
                        .buttonStyle(.link)
                        .font(.caption)
                    Button("Deselect All") { engine.setAll(false) }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    private var headerBytes: String {
        engine.tab == .privacy
            ? Theme.byteString(engine.privacy?.totalBytes ?? 0)
            : Theme.byteString(engine.allExtensions.map(\.bytes).reduce(0, +))
    }

    private var headerCaption: String {
        engine.tab == .privacy
            ? "retrievable privacy traces on this Mac"
            : "extensions installed · click to remove"
    }
}

private struct ProtectionFooter: View {
    @Binding var pendingRemove: Bool
    @EnvironmentObject private var engine: ProtectionEngine

    var body: some View {
        HStack {
            Toggle("Move to Trash (safe removal)", isOn: $engine.moveToTrash)
                .font(.caption)
                .toggleStyle(.glassCheck)
            Spacer()
            Text("\(engine.selectedCount) selected · \(Theme.byteString(engine.selectedBytes))")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
            Button {
                pendingRemove = true
            } label: {
                Text(engine.selectedCount == 0
                    ? "Select items first"
                    : "Remove \(engine.selectedCount) from \(engine.tab.rawValue) (\(Theme.byteString(engine.selectedBytes)))")
                    .padding(.horizontal, 6)
            }
            .controlSize(.large)
            .buttonStyle(.glow)
            .disabled(engine.selectedCount == 0)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
        .glassBar()
    }
}
