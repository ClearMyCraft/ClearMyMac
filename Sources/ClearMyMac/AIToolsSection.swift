import AppKit
import CleaningCore
import ScanningCore
import SwiftUI
import ToolkitScanning

@MainActor
final class AIToolsEngine: ObservableObject {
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
    @Published private(set) var results: AIToolsScanResults?
    @Published private(set) var selectedIDs = Set<String>()
    @Published private(set) var progress = 0.0
    @Published private(set) var progressText = ""
    @Published var showOverview = true
    @Published var activeCategory: AICleanupCategory? = nil
    @Published var activeProvider: AIProvider? = nil
    @Published var searchText = ""
    @Published var moveToTrash: Bool = UserDefaults.standard.object(forKey: IgnoreStore.defaultMoveToTrashKey) as? Bool ?? true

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
        let demoResults = AIToolsScanResults(artifacts: DemoData.aiArtifacts)
        results = demoResults
        selectedIDs = Set(demoResults.artifacts.filter(\.isDefaultSelected).map(\.id))
        progress = 1
        showOverview = true
        activeCategory = nil
        activeProvider = nil
        phase = .browsing
    }

    func startScan() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }

        results = nil
        selectedIDs = []
        progress = 0
        progressText = "Preparing AI tools scan…"
        phase = .scanning

        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        scanTask = Task { [weak self] in
            let scanner = AIToolsScanner()
            let scanned = await offMain {
                await scanner.scan(sink: sink)
            }
            guard let self, !Task.isCancelled else { return }

            let filtered = scanned.artifacts.filter { !IgnoreStore.shared.isExcluded($0.url) }
            let resolved = AIToolsScanResults(artifacts: filtered)
            self.results = resolved
            self.selectedIDs = Set(resolved.artifacts.filter(\.isDefaultSelected).map(\.id))
            self.progress = 1
            self.showOverview = true
            self.activeCategory = nil
            self.activeProvider = nil
            self.phase = .browsing
        }
    }

    func cancel() {
        guard phase == .scanning else { return }
        scanTask?.cancel()
        scanTask = nil
        phase = results == nil ? .idle : .browsing
    }

    func startOver() {
        guard !isBusy else { return }
        results = nil
        selectedIDs = []
        activeCategory = nil
        activeProvider = nil
        showOverview = true
        phase = .idle
    }

    func open(_ category: AICleanupCategory?) {
        activeCategory = category
        showOverview = false
    }

    func backToOverview() {
        showOverview = true
    }

    var filteredArtifacts: [AIToolArtifact] {
        guard let artifacts = results?.artifacts else { return [] }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return artifacts.filter { item in
            if let cat = activeCategory, item.category != cat { return false }
            if let prov = activeProvider, item.provider != prov { return false }
            if !q.isEmpty {
                return item.title.localizedCaseInsensitiveContains(q)
                    || item.provider.rawValue.localizedCaseInsensitiveContains(q)
                    || item.url.path.localizedCaseInsensitiveContains(q)
            }
            return true
        }
    }

    func exclude(_ item: AIToolArtifact) {
        IgnoreStore.shared.add(item.url)
        selectedIDs.remove(item.id)
        if let current = results?.artifacts {
            results = AIToolsScanResults(artifacts: current.filter { !IgnoreStore.shared.isExcluded($0.url) })
        }
    }

    var selectedArtifacts: [AIToolArtifact] {
        (results?.artifacts ?? []).filter { selectedIDs.contains($0.id) }
    }

    var selectedBytes: Int64 {
        selectedArtifacts.reduce(0) { $0 + $1.bytes }
    }

    var selectedCount: Int {
        selectedArtifacts.count
    }

    var selectionIncludesOptInData: Bool {
        selectedArtifacts.contains { !$0.category.defaultSelected }
    }

    var selectionIncludesDirtyWorktree: Bool {
        selectedArtifacts.contains { $0.worktree?.hasUncommittedChanges == true }
    }

    func toggle(_ item: AIToolArtifact) {
        if selectedIDs.contains(item.id) {
            selectedIDs.remove(item.id)
        } else {
            selectedIDs.insert(item.id)
        }
    }

    func isCategorySelected(_ category: AICleanupCategory) -> Bool {
        let items = results?.items(in: category) ?? []
        guard !items.isEmpty else { return false }
        return items.contains { selectedIDs.contains($0.id) }
    }

    func setCategorySelected(_ category: AICleanupCategory, selected: Bool) {
        let items = results?.items(in: category) ?? []
        for item in items {
            if selected {
                // Never bulk-select a dirty worktree via category toggle; user must tick it individually.
                if item.worktree?.hasUncommittedChanges == true { continue }
                selectedIDs.insert(item.id)
            } else {
                selectedIDs.remove(item.id)
            }
        }
    }

    func setFilteredSelected(_ selected: Bool) {
        for item in filteredArtifacts {
            if selected {
                if item.worktree?.hasUncommittedChanges == true { continue }
                selectedIDs.insert(item.id)
            } else {
                selectedIDs.remove(item.id)
            }
        }
    }

    func revealInFinder(_ item: AIToolArtifact) {
        guard !DemoMode.isEnabled else { return }
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func removeSelected() async {
        guard !isBusy else { return }
        let chosen = selectedArtifacts
        guard !chosen.isEmpty else { return }
        guard !DemoMode.isEnabled else { return }

        phase = .removing
        progress = 0
        progressText = "Cleaning selected AI artifacts…"

        var targets: [RemovalTarget] = []
        let fm = FileManager.default

        for artifact in chosen {
            if artifact.cleanChildrenOnly {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: artifact.url.path, isDirectory: &isDir), isDir.boolValue {
                    let children = (try? fm.contentsOfDirectory(at: artifact.url, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [])) ?? []
                    for child in children {
                        if AIToolsScanner.protectedFileNames.contains(child.lastPathComponent) { continue }
                        if artifact.excludedChildNames.contains(child.lastPathComponent) { continue }
                        if (try? child.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { continue }
                        let childBytes = DirectoryWalker.attributes(of: child)?.size ?? 0
                        targets.append(RemovalTarget(url: child, bytes: childBytes, safetyReason: artifact.subtitle))
                    }
                }
            } else {
                if !AIToolsScanner.protectedFileNames.contains(artifact.url.lastPathComponent) {
                    targets.append(RemovalTarget(url: artifact.url, bytes: artifact.bytes, safetyReason: artifact.subtitle))
                }
            }
        }

        guard !targets.isEmpty else {
            selectedIDs.removeAll()
            phase = .browsing
            return
        }

        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)
        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink, sectionName: "AI Tools")
        }.value

        let failedCount = Set(outcome.failed).count
        selectedIDs.removeAll()
        phase = .done(freed: outcome.freed, removed: max(0, targets.count - failedCount), failed: failedCount)
        applyProgress(1, "Done")
    }

    func dismissSummary() {
        phase = results == nil ? .idle : .browsing
        startScan()
    }

    private func applyProgress(_ fraction: Double, _ text: String) {
        progress = fraction
        progressText = text
    }
}

// MARK: - Root AI Tools View

struct AIToolsView: View {
    @EnvironmentObject private var engine: AIToolsEngine

    private var stageID: String {
        switch engine.phase {
        case .idle: return "idle"
        case .scanning: return "scanning"
        case .browsing: return engine.showOverview ? "overview" : "browser"
        case .removing: return "removing"
        case .done: return "done"
        case .failed: return "failed"
        }
    }

    var body: some View {
        ZStack {
            switch engine.phase {
            case .idle:
                AIToolsIntroView()
            case .scanning:
                RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: { engine.cancel() })
            case .browsing:
                if engine.showOverview {
                    AIToolsOverview()
                } else {
                    AIToolsBrowserView()
                }
            case .removing:
                RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: nil)
            case .done(let freed, let removed, let failed):
                SectionDoneView(
                    freed: freed,
                    removed: removed,
                    failed: failed,
                    what: "AI artifact\(removed == 1 ? "" : "s")",
                    onDone: { engine.dismissSummary() }
                )
            case .failed(let message):
                SectionFailureView(message: message) { engine.startScan() }
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: stageID)
    }
}

// MARK: - Hero Intro

private struct AIToolsIntroView: View {
    @EnvironmentObject private var engine: AIToolsEngine

    var body: some View {
        SectionHero(
            section: .aiTools,
            title: "AI Tools",
            subtitle: "Reclaim gigabytes from Claude Code, ChatGPT & Codex, Gemini, Grok, AI editors, and agent git worktrees — without touching logins, API keys, or rules.",
            features: [
                HeroFeature(icon: "arrow.triangle.2.circlepath.circle.fill", title: "Claude, ChatGPT, Codex, Gemini & Grok caches"),
                HeroFeature(icon: "arrow.triangle.branch", title: "Agent git worktrees & VM sandboxes"),
                HeroFeature(icon: "brain.head.profile", title: "Opt-in memories, transcripts & local models"),
            ],
            satellites: ["sparkles.rectangle.stack.fill", "arrow.triangle.branch", "brain.head.profile", "cpu.fill"],
            action: { engine.startScan() }
        )
    }
}

// MARK: - 2x2 Category Overview Dashboard

struct AIToolsOverview: View {
    @EnvironmentObject private var engine: AIToolsEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var confirm = false

    private let categoryRows: [[AICleanupCategory]] = [
        [.cachesAndLogs, .worktrees],
        [.memoriesAndHistory, .modelWeights],
    ]

    var body: some View {
        let total = engine.results?.totalBytes ?? 0
        let count = engine.results?.artifacts.count ?? 0
        OverviewPage {
            OverviewHeadline(
                value: Theme.byteString(total),
                label: "in AI tools & agents",
                subtitle: "\(count) finding\(count == 1 ? "" : "s") across Claude, OpenAI, Gemini, Grok & local LLMs · \(Theme.byteString(engine.selectedBytes)) selected (auth & configs stay protected)"
            ) {
                Button {
                    confirm = true
                } label: {
                    Label(
                        localizer.tr(engine.selectedCount == 0
                            ? "Select Items to Clean"
                            : "Clean \(Theme.byteString(engine.selectedBytes))"),
                        systemImage: "sparkles"
                    )
                    .padding(.horizontal, 6)
                }
                .buttonStyle(.glow)
                .disabled(engine.selectedCount == 0)

                Button(localizer.tr("Review All")) { engine.open(nil) }

                Button {
                    engine.startOver()
                } label: {
                    Label(localizer.tr("Start Over"), systemImage: "arrow.counterclockwise")
                }
                .help(localizer.tr("Back to the start page"))
            }
            .entrance()

            ForEach(Array(categoryRows.enumerated()), id: \.offset) { rowIndex, row in
                OverviewRow {
                    ForEach(Array(row.enumerated()), id: \.element.id) { colIndex, category in
                        categoryCard(category, tint: Self.tint(for: category))
                            .entrance(delay: 0.08 + Double(rowIndex * 2 + colIndex) * 0.06)
                    }
                }
            }
        }
        .confirmationDialog(localizer.tr("Clean selected AI tool items?"), isPresented: $confirm, titleVisibility: .visible) {
            Button(localizer.tr("Clean \(engine.selectedCount) items (\(Theme.byteString(engine.selectedBytes)))"), role: .destructive) {
                Task { await engine.removeSelected() }
            }
            Button(localizer.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(localizer.tr(confirmationMessage))
        }
    }

    private var confirmationMessage: String {
        var parts: [String] = []
        parts.append(engine.moveToTrash
            ? "Selected items are moved to the macOS Trash so you can restore them if needed."
            : "Selected items are deleted permanently.")
        if engine.selectionIncludesDirtyWorktree {
            parts.append("⚠️ At least one selected git worktree has uncommitted local edits.")
        } else if engine.selectionIncludesOptInData {
            parts.append("Includes opt-in worktrees, memories, transcripts or model weights.")
        }
        parts.append("Logins, API keys, settings.json, config.toml and CLAUDE.md/AGENTS.md rules are never touched.")
        return parts.joined(separator: " ")
    }

    private func categoryCard(_ category: AICleanupCategory, tint: [Color]) -> some View {
        let items = engine.results?.items(in: category) ?? []
        let bytes = engine.results?.bytes(in: category) ?? 0
        let top = max(items.first?.bytes ?? 1, 1)
        let included = engine.isCategorySelected(category)
        let policyTag = category.defaultSelected ? "Safe to rebuild" : "Opt-in"

        return OverviewCard(
            icon: category.symbol,
            tint: tint,
            title: items.isEmpty ? "0 KB" : Theme.byteString(bytes),
            detail: "\(category.rawValue) · \(items.count) item\(items.count == 1 ? "" : "s") · \(policyTag)\n\(category.summaryBlurb)",
            minHeight: 212
        ) {
            if items.isEmpty {
                OverviewEntries(
                    entries: [
                        OverviewEntry(
                            id: "empty-\(category.id)",
                            icon: .symbol("checkmark.circle.fill"),
                            name: "Nothing lingering in this category",
                            value: "Clean"
                        )
                    ],
                    tint: tint
                )
            } else {
                OverviewEntries(
                    entries: items.prefix(3).map { item in
                        OverviewEntry(
                            id: item.id,
                            icon: .symbol(item.provider.symbol),
                            name: item.title,
                            value: Theme.byteString(item.bytes),
                            fraction: Double(item.bytes) / Double(top)
                        )
                    },
                    tint: tint
                )
            }
        } actions: {
            if !items.isEmpty {
                Button {
                    engine.setCategorySelected(category, selected: !included)
                } label: {
                    HStack(spacing: 6) {
                        GlassCheck(isOn: included, size: 17)
                        Text(localizer.tr("Include"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Button(localizer.tr("Review")) { engine.open(category) }
                .buttonStyle(.glow)
                .disabled(items.isEmpty)
        }
    }

    private static func tint(for category: AICleanupCategory) -> [Color] {
        switch category {
        case .cachesAndLogs: return OverviewTint.violet
        case .worktrees: return OverviewTint.ocean
        case .memoriesAndHistory: return OverviewTint.rose
        case .modelWeights: return OverviewTint.gold
        }
    }
}

// MARK: - Drill-Down Browser View

private struct AIToolsBrowserView: View {
    @EnvironmentObject private var engine: AIToolsEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var pendingRemove = false

    var body: some View {
        let items = engine.filteredArtifacts
        let visibleBytes = items.reduce(0) { $0 + $1.bytes }

        VStack(spacing: 0) {
            // Header
            HStack(alignment: .center, spacing: 12) {
                OverviewBackButton { engine.backToOverview() }
                VStack(alignment: .leading, spacing: 2) {
                    OverviewBreadcrumb(
                        parent: "AI Tools",
                        current: engine.activeCategory?.rawValue ?? "All AI Artifacts"
                    )
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Theme.byteString(visibleBytes))
                            .font(.system(size: 26, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                        Text(localizer.tr("\(items.count) items shown"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                    TextField(localizer.tr("Filter AI artifacts…"), text: $engine.searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .frame(width: 150)
                    if !engine.searchText.isEmpty {
                        Button {
                            engine.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                HStack(spacing: 8) {
                    Button(localizer.tr("Select Safe")) {
                        for item in items where item.isDefaultSelected {
                            if !engine.selectedIDs.contains(item.id) {
                                engine.toggle(item)
                            }
                        }
                    }
                    .disabled(items.allSatisfy { !$0.isDefaultSelected })

                    Button(localizer.tr("Deselect Shown")) {
                        engine.setFilteredSelected(false)
                    }
                    .disabled(items.allSatisfy { !engine.selectedIDs.contains($0.id) })
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 18)
            .padding(.bottom, 10)

            // Filter Pills (Category + Provider)
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterPill(title: "All Categories", isActive: engine.activeCategory == nil) {
                            engine.activeCategory = nil
                        }
                        ForEach(AICleanupCategory.allCases) { cat in
                            let count = engine.results?.items(in: cat).count ?? 0
                            filterPill(title: "\(cat.rawValue) (\(count))", isActive: engine.activeCategory == cat) {
                                engine.activeCategory = cat
                            }
                        }
                    }
                    .padding(.horizontal, 28)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterPill(title: "All Tools", isActive: engine.activeProvider == nil) {
                            engine.activeProvider = nil
                        }
                        ForEach(AIProvider.allCases) { provider in
                            let count = engine.results?.items(for: provider).count ?? 0
                            if count > 0 {
                                filterPill(title: "\(provider.shortName) (\(count))", isActive: engine.activeProvider == provider) {
                                    engine.activeProvider = provider
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 28)
                }
            }
            .padding(.bottom, 10)

            GlowDivider()

            // Artifact List
            ScrollView {
                LazyVStack(spacing: 9) {
                    ForEach(items) { item in
                        AIArtifactRow(item: item)
                    }
                    if items.isEmpty {
                        VStack(spacing: 10) {
                            Spacer().frame(height: 44)
                            Image(systemName: "sparkles")
                                .font(.system(size: 38))
                                .foregroundStyle(Theme.textTertiary)
                            Text(localizer.tr("No AI artifacts match this filter"))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
            }

            // Footer
            HStack {
                Toggle(localizer.tr("Move to Trash (safe removal)"), isOn: $engine.moveToTrash)
                    .font(.caption)
                    .toggleStyle(.glassCheck)
                Spacer()
                Text(localizer.tr("\(engine.selectedCount) selected · \(Theme.byteString(engine.selectedBytes))"))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                Button {
                    pendingRemove = true
                } label: {
                    Text(localizer.tr(engine.selectedCount == 0
                        ? "Select items first"
                        : "Clean \(engine.selectedCount) items (\(Theme.byteString(engine.selectedBytes)))"))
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
        .confirmationDialog(
            localizer.tr("Clean selected AI tool items?"),
            isPresented: $pendingRemove,
            titleVisibility: .visible
        ) {
            Button(localizer.tr("Clean \(Theme.byteString(engine.selectedBytes))"), role: .destructive) {
                Task { await engine.removeSelected() }
            }
            Button(localizer.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(localizer.tr(engine.moveToTrash
                ? "Items are moved to the Trash — you can still restore them."
                : "Items are deleted permanently. This cannot be undone."))
        }
    }

    private func filterPill(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(localizer.tr(title))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isActive ? Color.black : Color.white.opacity(0.86))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(isActive ? Color.white : Color.white.opacity(0.08))
                )
                .overlay(
                    Capsule().strokeBorder(Color.white.opacity(isActive ? 0.9 : 0.16), lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
    }
}

private struct AIArtifactRow: View {
    let item: AIToolArtifact
    @EnvironmentObject private var engine: AIToolsEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    private var shortPath: String {
        let home = DemoMode.homePath
        if item.url.path.hasPrefix(home) {
            return "~" + item.url.path.dropFirst(home.count)
        }
        return item.url.path
    }

    var body: some View {
        let isSelected = engine.selectedIDs.contains(item.id)
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 19)
                .contentShape(Rectangle())
                .onTapGesture { engine.toggle(item) }

            Image(systemName: item.provider.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(item.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)

                    badge(text: item.provider.shortName, color: .purple)

                    if let wt = item.worktree {
                        if wt.hasUncommittedChanges {
                            badge(text: "Uncommitted edits", color: .orange)
                        } else if wt.isBrokenMetadataOnly {
                            badge(text: "Stale metadata", color: .yellow)
                        } else {
                            badge(text: "Branch: \(wt.branchLabel)", color: .green)
                        }
                    } else if !item.category.defaultSelected {
                        badge(text: "Opt-in", color: .blue)
                    }
                }

                Text(localizer.tr(item.subtitle))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)

                Text(shortPath)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            if !DemoMode.isEnabled {
                Button {
                    engine.revealInFinder(item)
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Reveal in Finder")
            }

            Text(Theme.byteString(item.bytes))
                .font(.system(size: 13, weight: .bold))
                .monospacedDigit()
                .frame(minWidth: 74, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 10)
        .contentShape(Rectangle())
        .accessibleRow(selected: isSelected) { engine.toggle(item) }
        .fileContextMenu(url: item.url) { engine.exclude(item) }
    }

    private func badge(text: String, color: Color) -> some View {
        Text(localizer.tr(text))
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.32)))
            .overlay(Capsule().strokeBorder(color.opacity(0.65), lineWidth: 0.7))
    }
}
