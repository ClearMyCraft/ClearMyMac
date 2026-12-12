import SwiftUI
import AppKit
import ScanningCore
import ToolkitScanning
import CleaningCore

@MainActor
final class ClutterEngine: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case large = "Large Files"
        case old = "Old Files"
        case duplicates = "Duplicates"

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
    @Published private(set) var results: ClutterScanResults?
    @Published private(set) var selectedFiles = Set<String>()
    @Published private(set) var selectedGroups = Set<String>()
    @Published private(set) var progress = 0.0
    @Published private(set) var progressText = ""
    @Published var tab: Tab = .large
    @Published var moveToTrash: Bool = UserDefaults.standard.object(forKey: IgnoreStore.defaultMoveToTrashKey) as? Bool ?? true

    var isBusy: Bool {
        switch phase {
        case .scanning, .removing: return true
        default: return false
        }
    }

    init() {
        if DemoMode.isEnabled { loadDemo() }
    }

    /// Demo mode: made-up large, old and duplicate files.
    func loadDemo() {
        let demo = DemoData.clutter
        results = demo
        selectedFiles = []
        selectedGroups = Set(demo.duplicates.map(\.id))
        progress = 1
        showOverview = true
        phase = .browsing
    }

    func startScan() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }
        results = nil
        selectedFiles = []
        selectedGroups = []
        progress = 0
        progressText = "Preparing…"
        phase = .scanning
        scanTask = Task { [weak self] in
            guard let self else { return }
            let sink = ProgressSink { [weak self] fraction, text in
                await MainActor.run { self?.applyProgress(fraction, text) }
            }
            let outcome = await offMain {
                await ClutterScanner().scan(sink: sink)
            }
            guard !Task.isCancelled else { return }
            let filtered = ClutterScanResults(
                largeFiles: outcome.largeFiles.filter { !IgnoreStore.shared.isExcluded($0.url) },
                oldFiles: outcome.oldFiles.filter { !IgnoreStore.shared.isExcluded($0.url) },
                duplicates: outcome.duplicates.compactMap { group in
                    let kept = group.files.filter { !IgnoreStore.shared.isExcluded($0.url) }
                    return kept.count > 1 ? DuplicateGroup(files: kept, contentHash: group.contentHash) : nil
                }
            )
            self.results = filtered
            // These are the user's own files: nothing is picked until they choose.
            self.selectedFiles = []
            self.selectedGroups = Set(filtered.duplicates.map(\.id))
            self.progress = 1
            self.showOverview = true
            self.phase = .browsing
        }
    }

    private var scanTask: Task<Void, Never>?

    // MARK: Overview navigation

    /// After a scan the section opens on a short brief; cards drill into the list.
    @Published var showOverview = true

    func backToOverview() { showOverview = true }
    /// Back to the section's start page with the results cleared, ready to run again.
    func startOver() {
        guard !isBusy else { return }
        results = nil
        selectedFiles = []
        selectedGroups = []
        showOverview = true
        phase = .idle
    }

    /// Opens one list with a clean slate: nothing picked anywhere else can
    /// ride along into this page's Remove button.
    func open(_ tab: Tab) {
        self.tab = tab
        selectedFiles = []
        selectedGroups = []
        showOverview = false
    }

    /// Unique bytes across all three lists (a file can be both large and old).
    var totalBytes: Int64 {
        guard let results else { return 0 }
        var seen = Set<String>()
        var bytes: Int64 = 0
        for file in results.largeFiles + results.oldFiles where seen.insert(file.id).inserted {
            bytes += file.bytes
        }
        return bytes + results.duplicates.map(\.wastedBytes).reduce(0, +)
    }

    func cancel() {
        guard phase == .scanning else { return }
        scanTask?.cancel()
        scanTask = nil
        phase = results == nil ? .idle : .browsing
    }

    private func applyProgress(_ fraction: Double, _ text: String) {
        progress = fraction
        progressText = text
    }

    func toggleFile(_ file: ClutterFile) {
        if selectedFiles.contains(file.id) {
            selectedFiles.remove(file.id)
        } else {
            selectedFiles.insert(file.id)
        }
    }

    func toggleGroup(_ group: DuplicateGroup) {
        if selectedGroups.contains(group.id) {
            selectedGroups.remove(group.id)
        } else {
            selectedGroups.insert(group.id)
        }
    }

    func setAll(_ enabled: Bool) {
        guard let results else { return }
        switch tab {
        case .large:
            selectedFiles = enabled ? Set(results.largeFiles.map(\.id)) : selectedFiles.subtracting(results.largeFiles.map(\.id))
        case .old:
            selectedFiles = enabled ? Set(results.oldFiles.map(\.id)) : selectedFiles.subtracting(results.oldFiles.map(\.id))
        case .duplicates:
            selectedGroups = enabled ? Set(results.duplicates.map(\.id)) : []
        }
    }

    /// Files in the list that is open. Selection and removal only ever look
    /// here, so the Large Files page can't remove an old file or a duplicate.
    var scopeFiles: [ClutterFile] {
        switch tab {
        case .large: return results?.largeFiles ?? []
        case .old: return results?.oldFiles ?? []
        case .duplicates: return []
        }
    }

    var scopeGroups: [DuplicateGroup] { tab == .duplicates ? results?.duplicates ?? [] : [] }

    var selectedBytes: Int64 {
        scopeFiles.filter { selectedFiles.contains($0.id) }.map(\.bytes).reduce(0, +)
            + scopeGroups.filter { selectedGroups.contains($0.id) }.map(\.wastedBytes).reduce(0, +)
    }

    var selectedCount: Int {
        scopeFiles.filter { selectedFiles.contains($0.id) }.count
            + scopeGroups.filter { selectedGroups.contains($0.id) }.reduce(0) { $0 + $1.files.count - 1 }
    }

    var selectedNames: [String] {
        scopeFiles.filter { selectedFiles.contains($0.id) }.sorted { $0.bytes > $1.bytes }.map(\.name)
            + scopeGroups.filter { selectedGroups.contains($0.id) }.map { "extra copies of \($0.files.first?.name ?? "file")" }
    }

    func removeSelected() async {
        guard results != nil, !isBusy else { return }
        var targets: [RemovalTarget] = []
        for file in scopeFiles where selectedFiles.contains(file.id) {
            targets.append(RemovalTarget(url: file.url, bytes: file.bytes))
        }
        for group in scopeGroups where selectedGroups.contains(group.id) {
            guard let keeper = group.files.first else { continue }
            for file in group.keep(keeper) {
                targets.append(RemovalTarget(url: file.url, bytes: file.bytes))
            }
        }
        guard !targets.isEmpty else { return }
        guard !DemoMode.isEnabled else { return } // demo mode never touches the disk

        phase = .removing
        progressText = "Cleaning up…"
        progress = 0
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)
        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink)
        }.value

        let failedPaths = Set(outcome.failed)
        let removedPaths = Set(targets.map(\.url.path)).subtracting(failedPaths)
        selectedFiles.subtract(removedPaths)
        applyRemovedPaths(removedPaths)

        phase = .done(freed: outcome.freed, removed: removedPaths.count, failed: failedPaths.count)
        applyProgress(1, "Done")
    }

    private func applyRemovedPaths(_ removed: Set<String>) {
        guard let results else { return }
        let large = results.largeFiles.filter { !removed.contains($0.id) }
        let old = results.oldFiles.filter { !removed.contains($0.id) }
        let duplicates = results.duplicates.compactMap { group -> DuplicateGroup? in
            let remaining = group.files.filter { !removed.contains($0.id) }
            guard remaining.count > 1 else { return nil }
            return DuplicateGroup(files: remaining, contentHash: group.contentHash)
        }
        self.results = ClutterScanResults(largeFiles: large, oldFiles: old, duplicates: duplicates)
    }

    func dismissSummary() {
        phase = .browsing
    }

    func exclude(_ file: ClutterFile) {
        IgnoreStore.shared.add(file.url)
        selectedFiles.remove(file.id)
        applyRemovedPaths([file.id])
    }
}

struct MyClutterView: View {
    @EnvironmentObject private var engine: ClutterEngine

    var body: some View {
        switch engine.phase {
        case .idle: ClutterIntroView()
        case .scanning: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: { engine.cancel() })
        case .browsing:
            if engine.showOverview { ClutterOverview() } else { ClutterBrowserView() }
        case .removing: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: nil)
        case .done(let freed, let removed, let failed): SectionDoneView(freed: freed, removed: removed, failed: failed, what: "item\(removed == 1 ? "" : "s")", onDone: { engine.dismissSummary() })
        case .failed(let message): SectionFailureView(message: message) { engine.startScan() }
        }
    }
}

private struct ClutterIntroView: View {
    @EnvironmentObject private var engine: ClutterEngine

    var body: some View {
        SectionHero(
            section: .myClutter,
            title: "My Clutter",
            subtitle: "Find the weight hiding in Downloads, Documents, Desktop and your media folders.",
            features: [
                HeroFeature(icon: "externaldrive.fill", title: "Large files"),
                HeroFeature(icon: "clock.badge.questionmark", title: "Old, untouched copies"),
                HeroFeature(icon: "doc.on.doc.fill", title: "Exact duplicates"),
            ],
            satellites: ["doc.on.doc.fill", "photo.fill", "film.fill", "arrow.down.doc.fill"],
            action: { engine.startScan() }
        )
    }
}

private struct ClutterBrowserView: View {
    @EnvironmentObject private var engine: ClutterEngine
    @State private var pendingRemove = false

    var body: some View {
        VStack(spacing: 0) {
            ClutterHeader()
            GlowDivider()
            ScrollView {
                LazyVStack(spacing: 8) {
                    switch engine.tab {
                    case .large:
                        fileRows(engine.results?.largeFiles ?? [], emptyText: "No large files over 100 MB")
                    case .old:
                        fileRows(engine.results?.oldFiles ?? [], emptyText: "No files untouched in over a year")
                    case .duplicates:
                        duplicateRows
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
            }
            ClutterFooter(pendingRemove: $pendingRemove)
        }
        .confirmationDialog(
            "Remove \(engine.selectedCount) item\(engine.selectedCount == 1 ? "" : "s") from \(engine.tab.rawValue)?",
            isPresented: $pendingRemove,
            titleVisibility: .visible
        ) {
            Button("Remove (\(Theme.byteString(engine.selectedBytes)))", role: .destructive) {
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
    private func fileRows(_ files: [ClutterFile], emptyText: String) -> some View {
        if files.isEmpty {
            ClutterEmptyView(text: emptyText)
        }
        ForEach(files) { file in
            ClutterFileRow(
                file: file,
                isSelected: engine.selectedFiles.contains(file.id),
                onToggle: { engine.toggleFile(file) },
                onExclude: { engine.exclude(file) }
            )
        }
    }

    @ViewBuilder
    private var duplicateRows: some View {
        let groups = engine.results?.duplicates ?? []
        if groups.isEmpty {
            ClutterEmptyView(text: "No exact duplicates found — files are hashed by content")
        }
        ForEach(groups) { group in
            DuplicateGroupRow(
                group: group,
                isSelected: engine.selectedGroups.contains(group.id),
                onToggle: { engine.toggleGroup(group) }
            )
        }
    }
}

private struct ClutterHeader: View {
    @EnvironmentObject private var engine: ClutterEngine

    var body: some View {
        HStack(alignment: .center) {
            OverviewBackButton { engine.backToOverview() }
            VStack(alignment: .leading, spacing: 2) {
                OverviewBreadcrumb(parent: "My Clutter", current: engine.tab.rawValue)
                Text(headerBytes)
                    .font(.system(size: 26, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text(headerCaption)
                    .font(.system(size: 12.5))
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
        switch engine.tab {
        case .large:
            return Theme.byteString(engine.results?.largeFiles.map(\.bytes).reduce(0, +) ?? 0)
        case .old:
            return Theme.byteString(engine.results?.oldFiles.map(\.bytes).reduce(0, +) ?? 0)
        case .duplicates:
            return Theme.byteString(engine.results?.duplicates.map(\.wastedBytes).reduce(0, +) ?? 0)
        }
    }

    private var headerCaption: String {
        switch engine.tab {
        case .large: return "in files over 100 MB"
        case .old: return "in files untouched for 365+ days"
        case .duplicates: return "wasted by exact duplicate copies"
        }
    }
}

private struct ClutterFooter: View {
    @Binding var pendingRemove: Bool
    @EnvironmentObject private var engine: ClutterEngine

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

private struct ClutterEmptyView: View {
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Spacer().frame(height: 40)
            Image(systemName: "sparkles")
                .font(.system(size: 40))
                .foregroundStyle(Theme.accent)
            Text(text)
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

private struct ClutterFileRow: View {
    let file: ClutterFile
    let isSelected: Bool
    let onToggle: () -> Void
    var onExclude: (() -> Void)? = nil

    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
                .contentShape(Rectangle())
                .onTapGesture { onToggle() }
            Image(nsImage: FileIcon.image(forPath: file.url.path))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(file.url.deletingLastPathComponent().path)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let days = file.ageDays, engineShowsAge {
                        Text("· \(ageString(days)) old")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            Spacer()
            Text(Theme.byteString(file.bytes))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(HoverHighlight(active: hover, cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { onToggle() }
        .fileContextMenu(url: file.url, onExclude: onExclude)
        .opacity(isSelected ? 1 : 0.88)
    }

    private var engineShowsAge: Bool { true }

    private func ageString(_ days: Int) -> String {
        if days >= 365 { return "\(days / 365)y" }
        if days >= 30 { return "\(days / 30)mo" }
        return "\(days)d"
    }
}

private struct DuplicateGroupRow: View {
    let group: DuplicateGroup
    let isSelected: Bool
    let onToggle: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                GlassCheck(isOn: isSelected, size: 20)
                    .contentShape(Rectangle())
                    .onTapGesture { onToggle() }
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(group.files.count) identical copies · \(Theme.byteString(group.fileBytes)) each")
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text("Selecting removes \(group.files.count - 1) extra cop\(group.files.count - 1 == 1 ? "y" : "ies") and keeps one")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text("\(Theme.byteString(group.wastedBytes)) wasted")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(group.files.count > 1 ? AnyShapeStyle(Color.primary) : AnyShapeStyle(Theme.textSecondary))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .onTapGesture { onToggle() }

            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(group.files.enumerated()), id: \.element.id) { index, file in
                    HStack(spacing: 6) {
                        Image(systemName: index == 0 ? "pin" : "trash")
                            .font(.system(size: 9))
                            .foregroundStyle(index == 0 ? Color.green : Theme.textSecondary)
                        Text(file.url.path)
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(index == 0 ? "kept" : "removed")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(index == 0 ? .green : .secondary)
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 7)
        }
        .glassCard(cornerRadius: 8)
        .opacity(isSelected ? 1 : 0.85)
    }
}
