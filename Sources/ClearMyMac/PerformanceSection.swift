import SwiftUI
import AppKit
import ScanningCore
import ToolkitScanning

@MainActor
final class PerformanceEngine: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case startup = "Startup Items"
        case consumers = "Heavy Consumers"
        case snapshots = "Snapshots & VMs"

        var id: String { rawValue }
    }

    enum LastAction {
        case startup
        case quit
        case snapshots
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
    @Published private(set) var results: StartupItemsScanResults?
    @Published private(set) var consumers: HeavyConsumersSnapshot?
    @Published private(set) var snapshots: SystemSnapshotsScanResults?
    @Published private(set) var selectedStartup = Set<String>()
    @Published private(set) var selectedPids = Set<Int32>()
    @Published private(set) var selectedSnapshotIDs = Set<String>()
    @Published private(set) var progress = 0.0
    @Published private(set) var progressText = ""
    @Published private(set) var refreshing = false
    @Published private(set) var lastAction = LastAction.startup
    @Published var tab: Tab = .startup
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
        tab = .startup
        lastAction = .startup
        install(
            items: DemoData.startupItems,
            snapshot: HeavyConsumersSnapshot(processes: DemoData.processes, collectedAt: Date()),
            systemSnapshots: DemoData.systemSnapshots
        )
    }

    func startScan() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }
        results = nil
        consumers = nil
        snapshots = nil
        selectedStartup = []
        selectedPids = []
        selectedSnapshotIDs = []
        progress = 0
        progressText = "Preparing…"
        lastAction = .startup
        tab = .startup
        phase = .scanning
        scanTask = Task { await runScan() }
    }

    func backToOverview() { showOverview = true }

    func startOver() {
        guard !isBusy else { return }
        results = nil
        consumers = nil
        snapshots = nil
        selectedStartup = []
        selectedPids = []
        selectedSnapshotIDs = []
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
        phase = results == nil ? .idle : .browsing
    }

    private func runScan() async {
        let startupSink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction * 0.45, text) }
        }
        let snapshotSink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(0.45 + fraction * 0.15, text) }
        }
        let firstSink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(0.60 + fraction * 0.15, text) }
        }
        let finalSink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(0.95 + fraction * 0.05, text) }
        }

        async let startupTask = offMain {
            await StartupItemsScanner().scan(sink: startupSink)
        }
        async let snapshotsTask = offMain {
            await SystemSnapshotsScanner().scan(sink: snapshotSink)
        }
        let (startupResults, snapshotResults) = await (startupTask, snapshotsTask)
        guard !Task.isCancelled else { return }

        applyProgress(0.60, "Inspecting running processes…")
        let first = await offMain {
            await ProcessScanner.sample(previous: nil, sink: firstSink)
        }
        guard !Task.isCancelled else { return }

        applyProgress(0.75, "Measuring CPU & memory usage…")
        let startedAt = Date()
        while Date().timeIntervalSince(startedAt) < ProcessScanner.interval {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            applyProgress(
                0.75 + min(Date().timeIntervalSince(startedAt) / ProcessScanner.interval, 1) * 0.2,
                "Measuring CPU & memory usage…"
            )
        }

        let second = await offMain {
            await ProcessScanner.sample(previous: first, sink: finalSink)
        }
        guard !Task.isCancelled else { return }

        install(items: startupResults.items, snapshot: second, systemSnapshots: snapshotResults)
    }

    private func applyProgress(_ fraction: Double, _ text: String) {
        progress = fraction
        progressText = text
    }

    private func install(
        items: [StartupItem],
        snapshot: HeavyConsumersSnapshot,
        systemSnapshots: SystemSnapshotsScanResults
    ) {
        // Pre-select orphaned or suspicious non-Apple agents by default so users spot dead persistence first
        let autoChosen = items.filter {
            $0.type != .launchDaemon && !$0.isApple && ($0.isOrphaned || $0.isSuspiciousLocation)
        }
        results = StartupItemsScanResults(items: items)
        consumers = snapshot
        snapshots = systemSnapshots
        selectedStartup = Set(autoChosen.map(\.id))
        selectedPids = []
        selectedSnapshotIDs = []
        progress = 1
        showOverview = true
        phase = .browsing
    }

    func toggle(_ item: StartupItem) {
        guard Self.isRemovable(item) else { return }
        if selectedStartup.contains(item.id) {
            selectedStartup.remove(item.id)
        } else {
            selectedStartup.insert(item.id)
        }
    }

    func toggle(_ process: RunningProcess) {
        if selectedPids.contains(process.pid) {
            selectedPids.remove(process.pid)
        } else {
            selectedPids.insert(process.pid)
        }
    }

    func toggleSnapshot(_ snap: LocalTimeMachineSnapshot) {
        if selectedSnapshotIDs.contains(snap.id) {
            selectedSnapshotIDs.remove(snap.id)
        } else {
            selectedSnapshotIDs.insert(snap.id)
        }
    }

    func setAll(_ enabled: Bool) {
        guard let items = results?.items else { return }
        selectedStartup = enabled
            ? Set(items.filter { Self.isRemovable($0) }.map(\.id))
            : []
    }

    func selectOrphanedStartup() {
        guard let items = results?.items else { return }
        selectedStartup = Set(
            items.filter { Self.isRemovable($0) && ($0.isOrphaned || $0.isSuspiciousLocation || $0.isUnsigned) }
                .map(\.id)
        )
    }

    func setAllConsumers(_ enabled: Bool) {
        selectedPids = enabled ? Set((consumers?.processes ?? []).map(\.pid)) : []
    }

    func setAllSnapshots(_ enabled: Bool) {
        selectedSnapshotIDs = enabled ? Set((snapshots?.snapshots ?? []).map(\.id)) : []
    }

    static func isRemovable(_ item: StartupItem) -> Bool {
        !item.isApple && (item.type == .loginItem || !item.url.path.hasPrefix("/System/"))
    }

    var orphanedOrFlaggedCount: Int {
        (results?.items ?? []).filter { !$0.isApple && ($0.isOrphaned || $0.isSuspiciousLocation || $0.isUnsigned) }.count
    }

    var selectedConsumerBytes: Int64 {
        (consumers?.processes ?? []).filter { selectedPids.contains($0.pid) }
            .map(\.memoryBytes)
            .reduce(0, +)
    }

    func removeSelected() async {
        guard let items = results?.items else { return }
        let targets = items.filter { selectedStartup.contains($0.id) && Self.isRemovable($0) }
        guard !targets.isEmpty, !DemoMode.isEnabled else { return }
        lastAction = .startup
        phase = .removing
        progressText = "Removing startup items…"
        progress = 0

        var bytes: Int64 = 0
        var removedIDs = Set<String>()
        var failedCount = 0
        for (index, item) in targets.enumerated() {
            applyProgress(Double(index) / Double(targets.count), "Removing \(item.name)…")
            let success = await Task.detached(priority: .userInitiated) {
                StartupItemRemoval.remove(item)
            }.value
            if success {
                removedIDs.insert(item.id)
                bytes += item.bytes
            } else {
                failedCount += 1
            }
        }

        if let remaining = results {
            results = StartupItemsScanResults(items: remaining.items.filter { !removedIDs.contains($0.id) })
        }
        selectedStartup = []
        phase = .done(freed: bytes, removed: removedIDs.count, failed: failedCount)
        applyProgress(1, "Done")
    }

    func thinSelectedSnapshots() async {
        let all = snapshots?.snapshots ?? []
        let targets = all.filter { selectedSnapshotIDs.contains($0.id) }
        guard !targets.isEmpty, !DemoMode.isEnabled else { return }
        lastAction = .snapshots
        phase = .removing
        progress = 0
        progressText = "Thinning local APFS Time Machine snapshots…"

        var removedIDs = Set<String>()
        var failedCount = 0
        for (index, snap) in targets.enumerated() {
            applyProgress(Double(index) / Double(targets.count), "Deleting \(snap.displayDate)…")
            let ok = await Task.detached(priority: .userInitiated) {
                SystemSnapshotsScanner.deleteLocalSnapshot(dateToken: snap.dateToken)
            }.value
            if ok {
                removedIDs.insert(snap.id)
            } else {
                failedCount += 1
            }
        }

        if let existing = snapshots {
            snapshots = SystemSnapshotsScanResults(
                snapshots: existing.snapshots.filter { !removedIDs.contains($0.id) },
                virtualDisks: existing.virtualDisks
            )
        }
        selectedSnapshotIDs.subtract(removedIDs)
        phase = .done(freed: 0, removed: removedIDs.count, failed: failedCount)
        applyProgress(1, "Done")
    }

    func refreshConsumers() {
        guard !refreshing, !isBusy, consumers != nil, !DemoMode.isEnabled else { return }
        refreshing = true
        Task { await runSamplingRefresh() }
    }

    private func runSamplingRefresh() async {
        let silent = ProgressSink { _, _ in }
        let previous = consumers
        let first = await Task.detached(priority: .userInitiated) {
            await ProcessScanner.sample(previous: previous, sink: silent)
        }.value
        try? await Task.sleep(for: .milliseconds(ProcessScanner.interval * 1000))
        let second = await Task.detached(priority: .userInitiated) {
            await ProcessScanner.sample(previous: first, sink: silent)
        }.value
        consumers = second
        selectedPids = selectedPids.intersection(Set(second.processes.map(\.pid)))
        refreshing = false
    }

    func quitSelected() async {
        let targets = (consumers?.processes ?? []).filter { selectedPids.contains($0.pid) }
        guard !targets.isEmpty, !isBusy, !DemoMode.isEnabled else { return }
        lastAction = .quit
        phase = .removing
        progress = 0
        progressText = "Asking \(targets.count) app\(targets.count == 1 ? "" : "s") to quit…"

        let pids = targets.map(\.pid)
        await Task.detached(priority: .userInitiated) {
            for pid in pids {
                _ = ProcessScanner.terminate(pid: pid, forced: false)
            }
        }.value

        try? await Task.sleep(for: .milliseconds(700))
        let alive = await Task.detached(priority: .userInitiated) {
            pids.filter { ProcessScanner.isAlive(pid: $0) }
        }.value
        if !alive.isEmpty {
            progressText = "Force quitting \(alive.count) app\(alive.count == 1 ? "" : "s")…"
            await Task.detached(priority: .userInitiated) {
                for pid in alive {
                    _ = ProcessScanner.terminate(pid: pid, forced: true)
                }
            }.value
            try? await Task.sleep(for: .milliseconds(200))
        }

        progressText = "Refreshing measurements…"
        let before = consumers
        let refreshed = await Task.detached(priority: .userInitiated) {
            await ProcessScanner.sample(previous: before, sink: ProgressSink { _, _ in })
        }.value
        try? await Task.sleep(for: .milliseconds(600))
        let settled = await Task.detached(priority: .userInitiated) {
            await ProcessScanner.sample(previous: refreshed, sink: ProgressSink { _, _ in })
        }.value
        consumers = settled
        selectedPids = []

        let presentPids = Set(settled.processes.map(\.pid))
        let gone = Set(pids).subtracting(presentPids)
        let freed = targets.filter { gone.contains($0.pid) }.map(\.memoryBytes).reduce(0, +)
        phase = .done(freed: freed, removed: gone.count, failed: pids.count - gone.count)
        applyProgress(1, "Done")
    }

    func dismissSummary() {
        phase = results == nil ? .idle : .browsing
    }
}

struct PerformanceView: View {
    @EnvironmentObject private var engine: PerformanceEngine

    var body: some View {
        switch engine.phase {
        case .idle: PerformanceIntroView()
        case .scanning: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: { engine.cancel() })
        case .browsing:
            if engine.showOverview { PerformanceOverview() } else { PerformanceBrowserView() }
        case .removing: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: nil)
        case .done(let freed, let removed, let failed):
            switch engine.lastAction {
            case .quit:
                QuitDoneView(freed: freed, quit: removed, failed: failed, onDone: { engine.dismissSummary() })
            case .snapshots:
                SectionDoneView(freed: freed, removed: removed, failed: failed, what: "local snapshot\(removed == 1 ? "" : "s")", onDone: { engine.dismissSummary() })
            case .startup:
                SectionDoneView(freed: freed, removed: removed, failed: failed, what: "startup item\(removed == 1 ? "" : "s")", onDone: { engine.dismissSummary() })
            }
        case .failed(let message): SectionFailureView(message: message) { engine.startScan() }
        }
    }
}

struct PerformanceIntroView: View {
    @EnvironmentObject private var engine: PerformanceEngine

    var body: some View {
        SectionHero(
            section: .performance,
            title: "Performance",
            subtitle: "Audit launch persistence, spot orphaned agents, free up RAM, and unmask APFS snapshots & VM disks.",
            features: [
                HeroFeature(icon: "power", title: "Login items & orphaned launch agents"),
                HeroFeature(icon: "memorychip.fill", title: "Heavy apps & memory hogs"),
                HeroFeature(icon: "clock.arrow.2.circlepath", title: "Local APFS snapshots & virtual disks"),
            ],
            satellites: ["bolt.fill", "memorychip.fill", "power", "externaldrive.badge.timemachine"],
            action: { engine.startScan() }
        )
    }
}

struct PerformanceBrowserView: View {
    @EnvironmentObject private var engine: PerformanceEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 0) {
            PerformanceHeader()
            PerformanceTabStrip()
            GlowDivider()
            ScrollView {
                LazyVStack(spacing: 8) {
                    switch engine.tab {
                    case .startup:
                        ForEach(engine.results?.items ?? []) { item in
                            StartupItemRow(
                                item: item,
                                isSelected: engine.selectedStartup.contains(item.id),
                                onToggle: { engine.toggle(item) }
                            )
                        }
                        if engine.results?.items.isEmpty == true {
                            emptyState(icon: "speedometer", text: "No startup items found")
                        }
                    case .consumers:
                        ForEach(engine.consumers?.processes ?? []) { process in
                            ConsumerRow(
                                process: process,
                                isSelected: engine.selectedPids.contains(process.pid),
                                onToggle: { engine.toggle(process) }
                            )
                        }
                        if engine.consumers?.processes.isEmpty == true {
                            emptyState(icon: "gauge.with.dots.needle.33percent", text: "No running processes measured")
                        }
                    case .snapshots:
                        SnapshotsAndVirtualDisksView()
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
            }
            PerformanceFooter()
        }
    }

    private func emptyState(icon: String, text: String) -> some View {
        VStack(spacing: 10) {
            Spacer().frame(height: 40)
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(Theme.textTertiary)
            Text(localizer.tr(text))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

private struct PerformanceTabStrip: View {
    @EnvironmentObject private var engine: PerformanceEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(spacing: 8) {
            ForEach(PerformanceEngine.Tab.allCases) { tab in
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

private struct SnapshotsAndVirtualDisksView: View {
    @EnvironmentObject private var engine: PerformanceEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        let snaps = engine.snapshots?.snapshots ?? []
        let vms = engine.snapshots?.virtualDisks ?? []

        VStack(alignment: .leading, spacing: 14) {
            // 1. Local APFS Time Machine Snapshots
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "clock.arrow.2.circlepath")
                        .foregroundStyle(Theme.glowCyan)
                    Text(localizer.tr("Local Time Machine APFS Snapshots (\(snaps.count))"))
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                }
                Text(localizer.tr("macOS retains hourly APFS snapshots inside \"System Data\" even before connecting an external backup drive. Thinning older local snapshots frees purgeable disk blocks without touching external backups."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)

                if snaps.isEmpty {
                    Text(localizer.tr("No local Time Machine snapshots currently mounted on /."))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(snaps) { snap in
                        let selected = engine.selectedSnapshotIDs.contains(snap.id)
                        HStack(spacing: 12) {
                            GlassCheck(isOn: selected, size: 19)
                            Image(systemName: "externaldrive.badge.timemachine")
                                .font(.system(size: 16))
                                .foregroundStyle(Theme.glowCyan)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("APFS · \(snap.displayDate)")
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(snap.fullName)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)))
                        .contentShape(Rectangle())
                        .accessibleRow(selected: selected) { engine.toggleSnapshot(snap) }
                    }
                }
            }
            .padding(16)
            .glassCard(cornerRadius: 12)

            // 2. Container & Virtual Machine Disk Footprints (Read-Only Safe Insights)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "cube.transparent.fill")
                        .foregroundStyle(Theme.glowPurple)
                    Text(localizer.tr("Container & Virtual Machine Disk Images"))
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    if (engine.snapshots?.totalVirtualDiskBytes ?? 0) > 0 {
                        Text(Theme.byteString(engine.snapshots?.totalVirtualDiskBytes ?? 0))
                            .font(.system(size: 13, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.glowPurple)
                    }
                }
                Text(localizer.tr("Read-only footprint of virtual Linux & macOS disks hidden inside ~/Library/Containers. Kept protected from automated deletion so container volumes are never wiped by accident."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)

                if vms.isEmpty {
                    Text(localizer.tr("No Docker, OrbStack, UTM, or Parallels virtual disk images detected."))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(vms) { vm in
                        HStack(spacing: 12) {
                            Image(nsImage: FileIcon.image(forPath: vm.url.path))
                                .resizable()
                                .frame(width: 26, height: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(vm.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(localizer.tr(vm.subtitle))
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer()
                            Text(Theme.byteString(vm.bytes))
                                .font(.system(size: 12.5, weight: .bold))
                                .monospacedDigit()
                            Button(localizer.tr("Reveal")) {
                                NSWorkspace.shared.activateFileViewerSelecting([vm.url])
                            }
                            .buttonStyle(.glassPill)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)))
                    }
                }
            }
            .padding(16)
            .glassCard(cornerRadius: 12)
        }
    }
}

private struct PerformanceHeader: View {
    @EnvironmentObject private var engine: PerformanceEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(alignment: .center) {
            OverviewBackButton { engine.backToOverview() }
            VStack(alignment: .leading, spacing: 2) {
                OverviewBreadcrumb(parent: "Performance", current: engine.tab.rawValue)
                Text(localizer.tr(headerValue))
                    .font(.system(size: 26, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text(localizer.tr(headerCaption))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 10) {
                    switch engine.tab {
                    case .startup:
                        if engine.orphanedOrFlaggedCount > 0 {
                            Button(localizer.tr("Select Orphaned/Flagged")) { engine.selectOrphanedStartup() }
                                .buttonStyle(.link)
                                .font(.caption)
                        }
                        Button(localizer.tr("Select All")) { engine.setAll(true) }
                            .buttonStyle(.link)
                            .font(.caption)
                        Button(localizer.tr("Deselect All")) { engine.setAll(false) }
                            .buttonStyle(.link)
                            .font(.caption)
                    case .consumers:
                        Button(localizer.tr(engine.refreshing ? "Measuring…" : "Refresh")) { engine.refreshConsumers() }
                            .buttonStyle(.link)
                            .font(.caption)
                            .disabled(engine.refreshing)
                        Button(localizer.tr("Select All")) { engine.setAllConsumers(true) }
                            .buttonStyle(.link)
                            .font(.caption)
                        Button(localizer.tr("Deselect All")) { engine.setAllConsumers(false) }
                            .buttonStyle(.link)
                            .font(.caption)
                    case .snapshots:
                        Button(localizer.tr("Select All")) { engine.setAllSnapshots(true) }
                            .buttonStyle(.link)
                            .font(.caption)
                        Button(localizer.tr("Deselect All")) { engine.setAllSnapshots(false) }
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

    private var headerValue: String {
        switch engine.tab {
        case .startup:
            return "\(engine.results?.items.count ?? 0)"
        case .consumers:
            return "\(engine.consumers?.processes.count ?? 0)"
        case .snapshots:
            return "\(engine.snapshots?.snapshots.count ?? 0) snapshots"
        }
    }

    private var headerCaption: String {
        switch engine.tab {
        case .startup:
            let flagged = engine.orphanedOrFlaggedCount
            let extra = flagged > 0 ? " · \(flagged) orphaned or unsigned" : ""
            return "startup items · \(Theme.byteString(engine.results?.totalBytes ?? 0)) on disk\(extra)"
        case .consumers:
            return "running processes · \(Theme.byteString(engine.consumers?.processes.map(\.memoryBytes).reduce(0, +) ?? 0)) combined"
        case .snapshots:
            return "\(Theme.byteString(engine.snapshots?.totalVirtualDiskBytes ?? 0)) in container & VM virtual disks"
        }
    }
}

private struct PerformanceFooter: View {
    @EnvironmentObject private var engine: PerformanceEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var confirmQuit = false
    @State private var confirmStartupRemove = false
    @State private var confirmSnapshotThin = false

    private var selectedProcesses: [RunningProcess] {
        (engine.consumers?.processes ?? []).filter { engine.selectedPids.contains($0.pid) }
    }

    private var selectedStartupItems: [StartupItem] {
        (engine.results?.items ?? []).filter { engine.selectedStartup.contains($0.id) }
    }

    var body: some View {
        HStack {
            Text(localizer.tr(footerNote))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            switch engine.tab {
            case .startup:
                Text(localizer.tr("\(engine.selectedStartup.count) selected"))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                Button {
                    confirmStartupRemove = true
                } label: {
                    Text(localizer.tr(engine.selectedStartup.isEmpty
                        ? "Select items to remove"
                        : "Remove \(engine.selectedStartup.count) Startup Items"))
                        .padding(.horizontal, 6)
                }
                .controlSize(.large)
                .buttonStyle(.glow)
                .disabled(engine.selectedStartup.isEmpty || engine.isBusy)
            case .consumers:
                Button {
                    confirmQuit = true
                } label: {
                    Text(localizer.tr(engine.selectedPids.isEmpty
                        ? "Select apps to quit"
                        : "Quit \(engine.selectedPids.count) (frees \(Theme.byteString(engine.selectedConsumerBytes)))"))
                        .padding(.horizontal, 6)
                }
                .controlSize(.large)
                .buttonStyle(.glow)
                .disabled(engine.selectedPids.isEmpty || engine.isBusy)
            case .snapshots:
                Button {
                    confirmSnapshotThin = true
                } label: {
                    Text(localizer.tr(engine.selectedSnapshotIDs.isEmpty
                        ? "Select snapshots to thin"
                        : "Thin \(engine.selectedSnapshotIDs.count) Local Snapshots"))
                        .padding(.horizontal, 6)
                }
                .controlSize(.large)
                .buttonStyle(.glow)
                .disabled(engine.selectedSnapshotIDs.isEmpty || engine.isBusy)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
        .glassBar()
        .confirmationDialog(
            localizer.tr("Remove selected items?"),
            isPresented: $confirmStartupRemove,
            titleVisibility: .visible
        ) {
            Button(localizer.tr("Remove Startup Items"), role: .destructive) {
                Task { await engine.removeSelected() }
            }
            Button(localizer.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(overviewNameList(selectedStartupItems.map(\.name)))
        }
        .confirmationDialog(
            localizer.tr("Quit \(selectedProcesses.count) (frees \(Theme.byteString(engine.selectedConsumerBytes)))"),
            isPresented: $confirmQuit,
            titleVisibility: .visible
        ) {
            Button(localizer.tr("Quit"), role: .destructive) {
                Task { await engine.quitSelected() }
            }
            Button(localizer.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(overviewNameList(selectedProcesses.map(\.name)))
        }
        .confirmationDialog(
            localizer.tr("Delete Local Snapshots"),
            isPresented: $confirmSnapshotThin,
            titleVisibility: .visible
        ) {
            Button(localizer.tr("Delete Local Snapshots"), role: .destructive) {
                Task { await engine.thinSelectedSnapshots() }
            }
            Button(localizer.tr("Cancel"), role: .cancel) {}
        }
    }

    private var footerNote: String {
        switch engine.tab {
        case .startup:
            return "Apple system items stay protected — orphaned & unsigned third-party agents are highlighted."
        case .consumers:
            return "Quit asks apps to exit first, then force-quits stubborn ones — unsaved work may be lost."
        case .snapshots:
            return "Container & VM disk images are read-only insights so active volumes stay safe."
        }
    }
}

struct StartupItemRow: View {
    let item: StartupItem
    let isSelected: Bool
    let onToggle: () -> Void

    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
                .opacity(item.isApple ? 0.35 : 1)
                .contentShape(Rectangle())
                .onTapGesture { onToggle() }
            Image(nsImage: FileIcon.image(forPath: item.url.path))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(localizer.tr(item.type.rawValue))
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.gray.opacity(0.18)))
                        .foregroundStyle(.gray)
                    if item.isApple {
                        pill("Apple", color: .blue)
                    }
                    if item.isOrphaned {
                        pill("Orphaned — binary missing", color: .orange)
                    }
                    if item.isSuspiciousLocation {
                        pill("Suspicious path", color: Theme.glowPink)
                    } else if item.isUnsigned && !item.isOrphaned && !item.isApple {
                        pill("Unsigned", color: .yellow)
                    }
                }
                Text(item.program.map { "\(item.url.path) → \($0)" } ?? item.url.path)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if item.bytes > 0 {
                Text(Theme.byteString(item.bytes))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(HoverHighlight(active: hover, cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibleRow(selected: isSelected) { onToggle() }
        .fileContextMenu(url: item.url)
        .opacity(isSelected ? 1 : 0.85)
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(localizer.tr(text))
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.16)))
            .foregroundStyle(color)
    }
}

private struct ConsumerRow: View {
    let process: RunningProcess
    let isSelected: Bool
    let onToggle: () -> Void

    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
                .contentShape(Rectangle())
                .onTapGesture { onToggle() }
            Image(nsImage: FileIcon.image(forPath: process.path))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(process.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if process.isApple {
                        Text("Apple")
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.blue.opacity(0.12)))
                            .foregroundStyle(.blue)
                    }
                    Text("pid \(process.pid)")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                }
                Text(process.path)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(String(format: "%.0f%% CPU", process.cpuPercent))
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                Text(Theme.byteString(process.memoryBytes))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
            .frame(width: 96, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(HoverHighlight(active: hover, cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibleRow(selected: isSelected) { onToggle() }
        .opacity(isSelected ? 1 : 0.85)
    }
}

private struct QuitDoneView: View {
    let freed: Int64
    let quit: Int
    let failed: Int
    let onDone: () -> Void
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            SuccessBadge(systemImage: "bolt.badge.checkmark")
            VStack(spacing: 8) {
                Text(localizer.tr("\(quit) apps quit"))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.textGradient)
                Text(localizer.tr("About \(Theme.byteString(freed)) of memory freed."))
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textSecondary)
            }
            Button(localizer.tr("Done"), action: onDone)
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
