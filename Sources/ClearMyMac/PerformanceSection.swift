import SwiftUI
import AppKit
import ScanningCore
import ToolkitScanning

@MainActor
final class PerformanceEngine: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case startup = "Startup Items"
        case consumers = "Heavy Consumers"

        var id: String { rawValue }
    }

    enum LastAction {
        case startup
        case quit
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
    @Published private(set) var selectedStartup = Set<String>()
    @Published private(set) var selectedPids = Set<Int32>()
    @Published private(set) var progress = 0.0
    @Published private(set) var progressText = ""
    @Published private(set) var refreshing = false
    @Published private(set) var lastAction = LastAction.startup
    @Published var tab: Tab = .startup

    var isBusy: Bool {
        switch phase {
        case .scanning, .removing: return true
        default: return false
        }
    }

    init() {
        if DemoMode.isEnabled { loadDemo() }
    }

    /// Demo mode: made-up startup items and processes.
    func loadDemo() {
        tab = .startup
        lastAction = .startup
        install(items: DemoData.startupItems, snapshot: HeavyConsumersSnapshot(processes: DemoData.processes, collectedAt: Date()))
    }

    func startScan() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }
        results = nil
        consumers = nil
        selectedStartup = []
        selectedPids = []
        progress = 0
        progressText = "Preparing…"
        lastAction = .startup
        tab = .startup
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
        results = nil
        consumers = nil
        selectedStartup = []
        selectedPids = []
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
            await MainActor.run { self?.applyProgress(fraction * 0.55, text) }
        }
        let firstSink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(0.55 + fraction * 0.2, text) }
        }
        let finalSink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(0.95 + fraction * 0.05, text) }
        }

        let startupResults = await offMain {
            await StartupItemsScanner().scan(sink: startupSink)
        }
        guard !Task.isCancelled else { return }

        applyProgress(0.55, "Inspecting running processes…")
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

        install(items: startupResults.items, snapshot: second)
    }

    private func applyProgress(_ fraction: Double, _ text: String) {
        progress = fraction
        progressText = text
    }

    private func install(items: [StartupItem], snapshot: HeavyConsumersSnapshot) {
        let chosen = items.filter { $0.type != .launchDaemon && !$0.isApple }
        results = StartupItemsScanResults(items: items)
        consumers = snapshot
        selectedStartup = Set(chosen.map(\.id))
        selectedPids = []
        progress = 1
        showOverview = true
        phase = .browsing
    }

    func toggle(_ item: StartupItem) {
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

    func setAll(_ enabled: Bool) {
        guard let items = results?.items else { return }
        selectedStartup = enabled
            ? Set(items.filter { Self.isRemovable($0) }.map(\.id))
            : []
    }

    func setAllConsumers(_ enabled: Bool) {
        selectedPids = enabled ? Set((consumers?.processes ?? []).map(\.pid)) : []
    }

    static func isRemovable(_ item: StartupItem) -> Bool {
        item.type == .loginItem || !item.url.path.hasPrefix("/System/")
    }

    var selectedConsumerBytes: Int64 {
        (consumers?.processes ?? []).filter { selectedPids.contains($0.pid) }
            .map(\.memoryBytes)
            .reduce(0, +)
    }

    func removeSelected() async {
        guard let items = results?.items else { return }
        let targets = items.filter { selectedStartup.contains($0.id) && Self.isRemovable($0) }
        guard !targets.isEmpty else { return }
        guard !DemoMode.isEnabled else { return } // demo mode never touches the disk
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
        guard !targets.isEmpty, !isBusy else { return }
        guard !DemoMode.isEnabled else { return } // demo mode never quits real processes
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
            if engine.lastAction == .quit {
                QuitDoneView(freed: freed, quit: removed, failed: failed, onDone: { engine.dismissSummary() })
            } else {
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
            subtitle: "Everything that starts with your Mac — and everything eating your RAM right now.",
            features: [
                HeroFeature(icon: "power", title: "Login items"),
                HeroFeature(icon: "bolt.horizontal.fill", title: "Launch agents"),
                HeroFeature(icon: "memorychip.fill", title: "Heavy apps & memory hogs"),
            ],
            satellites: ["bolt.fill", "memorychip.fill", "power", "gauge.with.needle.fill"],
            action: { engine.startScan() }
        )
    }
}

struct PerformanceBrowserView: View {
    @EnvironmentObject private var engine: PerformanceEngine

    var body: some View {
        VStack(spacing: 0) {
            PerformanceHeader()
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
                            VStack(spacing: 10) {
                                Spacer().frame(height: 40)
                                Image(systemName: "speedometer")
                                    .font(.system(size: 40))
                                    .foregroundStyle(Theme.textTertiary)
                                Text("No startup items found")
                                    .foregroundStyle(Theme.textSecondary)
                            }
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
                            VStack(spacing: 10) {
                                Spacer().frame(height: 40)
                                Image(systemName: "gauge.with.dots.needle.33percent")
                                    .font(.system(size: 40))
                                    .foregroundStyle(Theme.textTertiary)
                                Text("No running processes measured")
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
            }
            PerformanceFooter()
        }
    }
}

private struct PerformanceHeader: View {
    @EnvironmentObject private var engine: PerformanceEngine

    var body: some View {
        HStack(alignment: .center) {
            OverviewBackButton { engine.backToOverview() }
            VStack(alignment: .leading, spacing: 2) {
                OverviewBreadcrumb(parent: "Performance", current: engine.tab.rawValue)
                Text(headerValue)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.accent)
                Text(headerCaption)
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 10) {
                    switch engine.tab {
                    case .startup:
                        Button("Select All") { engine.setAll(true) }
                            .buttonStyle(.link)
                            .font(.caption)
                        Button("Deselect All") { engine.setAll(false) }
                            .buttonStyle(.link)
                            .font(.caption)
                    case .consumers:
                        Button(engine.refreshing ? "Measuring…" : "Refresh") { engine.refreshConsumers() }
                            .buttonStyle(.link)
                            .font(.caption)
                            .disabled(engine.refreshing)
                        Button("Select All") { engine.setAllConsumers(true) }
                            .buttonStyle(.link)
                            .font(.caption)
                        Button("Deselect All") { engine.setAllConsumers(false) }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    private var headerValue: String {
        engine.tab == .startup
            ? "\(engine.results?.items.count ?? 0)"
            : "\(engine.consumers?.processes.count ?? 0)"
    }

    private var headerCaption: String {
        engine.tab == .startup
            ? "startup items · \(Theme.byteString(engine.results?.totalBytes ?? 0)) on disk"
            : "running processes · \(Theme.byteString(engine.consumers?.processes.map(\.memoryBytes).reduce(0, +) ?? 0)) combined"
    }
}

private struct PerformanceFooter: View {
    @EnvironmentObject private var engine: PerformanceEngine
    @State private var confirmQuit = false

    private var selectedProcesses: [RunningProcess] {
        (engine.consumers?.processes ?? []).filter { engine.selectedPids.contains($0.pid) }
    }

    var body: some View {
        HStack {
            Text(engine.tab == .startup
                ? "Apple system items are protected — removing them is disabled."
                : "Quit asks apps to exit first, then force-quits stubborn ones — unsaved work may be lost.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            switch engine.tab {
            case .startup:
                Text("\(engine.selectedStartup.count) selected")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            case .consumers:
                Button {
                    confirmQuit = true
                } label: {
                    Text(engine.selectedPids.isEmpty
                        ? "Select apps to quit"
                        : "Quit \(engine.selectedPids.count) (frees \(Theme.byteString(engine.selectedConsumerBytes)))")
                        .padding(.horizontal, 6)
                }
                .controlSize(.large)
                .buttonStyle(.glow)
                .disabled(engine.selectedPids.isEmpty || engine.isBusy)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
        .glassBar()
        .confirmationDialog(
            "Quit \(selectedProcesses.count) app\(selectedProcesses.count == 1 ? "" : "s")?",
            isPresented: $confirmQuit,
            titleVisibility: .visible
        ) {
            Button("Quit", role: .destructive) {
                Task { await engine.quitSelected() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(overviewNameList(selectedProcesses.map(\.name)) + "\n\nApps that don't quit on their own are force-quit, so unsaved work in them may be lost.")
        }
    }
}

struct StartupItemRow: View {
    let item: StartupItem
    let isSelected: Bool
    let onToggle: () -> Void

    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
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
                    Text(item.type.rawValue)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.gray.opacity(0.18)))
                        .foregroundStyle(.gray)
                    if item.isApple {
                        Text("Apple")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.blue.opacity(0.12)))
                            .foregroundStyle(.blue)
                    }
                }
                Text(item.url.path)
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
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.blue.opacity(0.12)))
                            .foregroundStyle(.blue)
                    }
                    Text("pid \(process.pid)")
                        .font(.system(size: 10, design: .rounded))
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
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(Theme.byteString(process.memoryBytes))
                    .font(.system(size: 11, design: .rounded))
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
        .onTapGesture { onToggle() }
        .opacity(isSelected ? 1 : 0.85)
    }
}

private struct QuitDoneView: View {
    let freed: Int64
    let quit: Int
    let failed: Int
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            SuccessBadge(systemImage: "bolt.badge.checkmark")
            VStack(spacing: 8) {
                Text("\(quit) app\(quit == 1 ? "" : "s") quit")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textGradient)
                if failed > 0 {
                    Text("About \(Theme.byteString(freed)) of memory freed · \(failed) couldn't be quit.")
                        .font(.system(size: 14))
                        .foregroundStyle(.orange)
                } else {
                    Text("About \(Theme.byteString(freed)) of memory freed.")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Button("Done", action: onDone)
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
