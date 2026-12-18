import SwiftUI
import AppKit
import ScanningCore
import ToolkitScanning
import CleaningCore

@MainActor
final class CloudCleanupEngine: ObservableObject {
    struct ProviderCard: Identifiable {
        let summary: CloudProviderSummary
        var caches: [CacheCache]

        var id: String { summary.name }
    }

    struct CacheCache: Identifiable {
        let url: URL
        let bytes: Int64

        var id: String { url.path }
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
    @Published private(set) var cards: [ProviderCard] = []
    @Published private(set) var selectedCaches = Set<String>()
    @Published private(set) var progress = 0.0
    @Published private(set) var progressText = ""
    @Published var moveToTrash = true

    var isBusy: Bool {
        switch phase {
        case .scanning, .removing: return true
        default: return false
        }
    }

    static let cacheCandidates: [(String, [String])] = [
        ("iCloud Drive", ["~/Library/Caches/CloudDocs", "~/Library/Caches/com.apple.iCloudDrive", "~/Library/Caches/com.apple.CloudDocs"]),
        ("Dropbox", ["~/Dropbox/.dropbox.cache", "~/Library/Caches/com.dropbox.DropboxMac"]),
        ("Google Drive", ["~/Library/Application Support/Google/DriveFS"]),
        ("OneDrive", ["~/Library/Containers/com.microsoft.OneDrive-mac/Data/Library/Caches", "~/Library/Caches/com.microsoft.OneDrive"]),
    ]

    init() {
        if DemoMode.isEnabled { loadDemo() }
    }

    /// Demo mode: made-up cloud providers and their caches.
    func loadDemo() {
        cards = DemoData.cloudProviders.map { provider in
            ProviderCard(summary: provider.summary, caches: provider.caches.map { CacheCache(url: $0.0, bytes: $0.1) })
        }
        selectedCaches = Set(cards.flatMap { $0.caches }.map(\.id))
        progress = 1
        showOverview = true
        phase = .browsing
    }

    func startScan() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }
        cards = []
        selectedCaches = []
        progress = 0
        progressText = "Preparing…"
        phase = .scanning
        scanTask = Task { [weak self] in
            guard let self else { return }
            let sink = ProgressSink { [weak self] fraction, text in
                await MainActor.run { self?.applyProgress(fraction, text) }
            }
            let mapper = CloudStorageMapper()
            let cacheCandidates = Self.cacheCandidates
            let built: [ProviderCard] = await offMain {
                let summaries = await mapper.scan(sink: ProgressSink { fraction, text in
                    await sink.report(fraction * 0.8, text)
                })
                guard !Task.isCancelled else { return [] }
                await sink.report(0.85, "Sizing provider caches…")
                var cards: [ProviderCard] = []
                for summary in summaries.providers {
                    var caches: [CacheCache] = []
                    for rawPath in cacheCandidates.first(where: { $0.0 == summary.name })?.1 ?? [] {
                        let url = URL(fileURLWithPath: NSString(string: rawPath).expandingTildeInPath)
                        guard let attributes = DirectoryWalker.attributes(of: url), attributes.size > 0 else { continue }
                        caches.append(CacheCache(url: url, bytes: attributes.size))
                    }
                    cards.append(ProviderCard(summary: summary, caches: caches))
                }
                return cards
            }
            guard !Task.isCancelled else { return }
            self.cards = built
            self.selectedCaches = Set(built.flatMap { $0.caches }.map(\.id))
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
        cards = []
        selectedCaches = []
        showOverview = true
        phase = .idle
    }

    func openList() { showOverview = false }

    var totalLocal: Int64 { cards.map { $0.summary.localBytes }.reduce(0, +) }
    var totalCacheBytes: Int64 { cards.flatMap { $0.caches }.map(\.bytes).reduce(0, +) }

    func cancel() {
        guard phase == .scanning else { return }
        scanTask?.cancel()
        scanTask = nil
        phase = cards.isEmpty ? .idle : .browsing
    }

    private func applyProgress(_ fraction: Double, _ text: String) {
        progress = fraction
        progressText = text
    }

    func toggleCache(_ cache: CacheCache) {
        if selectedCaches.contains(cache.id) {
            selectedCaches.remove(cache.id)
        } else {
            selectedCaches.insert(cache.id)
        }
    }

    var selectedBytes: Int64 {
        cards.flatMap { $0.caches }
            .filter { selectedCaches.contains($0.id) }
            .map(\.bytes)
            .reduce(0, +)
    }

    var selectedCount: Int { selectedCaches.count }

    func removeSelected() async {
        guard !isBusy else { return }
        let caches = cards.flatMap { $0.caches }.filter { selectedCaches.contains($0.id) }
        guard !caches.isEmpty else { return }
        guard !DemoMode.isEnabled else { return } // demo mode never touches the disk

        phase = .removing
        progressText = "Freeing cloud cache…"
        progress = 0

        var targets: [RemovalTarget] = []
        for cache in caches {
            let children = (try? FileManager.default.contentsOfDirectory(at: cache.url, includingPropertiesForKeys: nil, options: [])) ?? []
            if children.isEmpty {
                targets.append(RemovalTarget(url: cache.url, bytes: cache.bytes))
            } else {
                for child in children {
                    let bytes = DirectoryWalker.attributes(of: child)?.size ?? 0
                    targets.append(RemovalTarget(url: child, bytes: bytes))
                }
            }
        }

        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)
        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink)
        }.value

        let failedPaths = Set(outcome.failed)
        selectedCaches.removeAll()

        phase = .done(freed: outcome.freed, removed: targets.count - failedPaths.count, failed: failedPaths.count)
        applyProgress(1, "Done")
    }

    func dismissSummary() {
        phase = cards.isEmpty ? .idle : .browsing
        startScan()
    }
}

struct CloudCleanupView: View {
    @EnvironmentObject private var engine: CloudCleanupEngine

    var body: some View {
        switch engine.phase {
        case .idle: CloudIntroView()
        case .scanning: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: { engine.cancel() })
        case .browsing:
            if engine.showOverview { CloudOverview() } else { CloudBrowserView() }
        case .removing: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: nil)
        case .done(let freed, let removed, let failed): SectionDoneView(freed: freed, removed: removed, failed: failed, what: "cache item\(removed == 1 ? "" : "s")", onDone: { engine.dismissSummary() })
        case .failed(let message): SectionFailureView(message: message) { engine.startScan() }
        }
    }
}

private struct CloudIntroView: View {
    @EnvironmentObject private var engine: CloudCleanupEngine

    var body: some View {
        SectionHero(
            section: .cloudCleanup,
            title: "Cloud Cleanup",
            subtitle: "Keep cloud storage light on disk without touching what's synced.",
            features: [
                HeroFeature(icon: "icloud.fill", title: "iCloud Drive footprint"),
                HeroFeature(icon: "shippingbox.fill", title: "Dropbox, Google Drive, OneDrive"),
                HeroFeature(icon: "arrow.triangle.2.circlepath", title: "Sync caches"),
            ],
            satellites: ["icloud.fill", "arrow.up.circle.fill", "externaldrive.fill.badge.icloud", "arrow.triangle.2.circlepath"],
            action: { engine.startScan() }
        )
    }
}

private struct CloudBrowserView: View {
    @EnvironmentObject private var engine: CloudCleanupEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var pendingRemove = false

    var body: some View {
        VStack(spacing: 0) {
            CloudHeader()
            GlowDivider()
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(engine.cards) { card in
                        CloudProviderCardView(card: card)
                    }
                    if engine.cards.isEmpty {
                        VStack(spacing: 10) {
                            Spacer().frame(height: 40)
                            Image(systemName: "cloud")
                                .font(.system(size: 40))
                                .foregroundStyle(Theme.textTertiary)
                            Text(localizer.tr("No cloud storage providers found"))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
            }
            CloudFooter(pendingRemove: $pendingRemove)
        }
        .confirmationDialog(
            localizer.tr("Remove selected items?"),
            isPresented: $pendingRemove,
            titleVisibility: .visible
        ) {
            Button(localizer.tr("Clear \(engine.selectedCount) Caches (\(Theme.byteString(engine.selectedBytes)))"), role: .destructive) {
                Task { await engine.removeSelected() }
            }
            Button(localizer.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(localizer.tr(engine.moveToTrash
                ? "Items are moved to the Trash — you can still restore them."
                : "Items are deleted permanently. This cannot be undone."))
        }
    }
}

private struct CloudHeader: View {
    @EnvironmentObject private var engine: CloudCleanupEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(alignment: .center) {
            OverviewBackButton { engine.backToOverview() }
            VStack(alignment: .leading, spacing: 2) {
                OverviewBreadcrumb(parent: "Cloud Cleanup", current: "Sync caches")
                Text(Theme.byteString(totalLocal))
                    .font(.system(size: 26, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text(localizer.tr("kept locally by \(engine.cards.count) providers"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    private var totalLocal: Int64 {
        engine.cards.map { $0.summary.localBytes }.reduce(0, +)
    }
}

private struct CloudProviderCardView: View {
    let card: CloudCleanupEngine.ProviderCard
    @EnvironmentObject private var engine: CloudCleanupEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "cloud.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.summary.name)
                        .font(.system(size: 14, weight: .semibold))
                    Text(localizer.tr(Theme.byteString(card.summary.localBytes) + " local · \(card.summary.itemCount) files" + (card.summary.datalessCount > 0 ? " · \(card.summary.datalessCount) dataless (online-only)" : "")))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            ForEach(card.caches) { cache in
                HStack(spacing: 12) {
                    GlassCheck(isOn: engine.selectedCaches.contains(cache.id), size: 19)
                        .contentShape(Rectangle())
                        .onTapGesture { engine.toggleCache(cache) }
                    Image(systemName: "externaldrive.badge.timemachine")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                    Text(localizer.tr("Sync cache"))
                        .font(.system(size: 12, weight: .medium))
                    Text(cache.url.path)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(Theme.byteString(cache.bytes))
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .accessibleRow(selected: engine.selectedCaches.contains(cache.id)) { engine.toggleCache(cache) }
                .fileContextMenu(url: cache.url)
            }

            if card.caches.isEmpty {
                Text(localizer.tr("No local sync caches worth clearing"))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }
        }
        .glassCard(cornerRadius: 10)
    }
}

private struct CloudFooter: View {
    @Binding var pendingRemove: Bool
    @EnvironmentObject private var engine: CloudCleanupEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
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
                    ? "Select caches first"
                    : "Clear \(engine.selectedCount) Caches (\(Theme.byteString(engine.selectedBytes)))"))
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
