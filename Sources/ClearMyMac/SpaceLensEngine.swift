import Foundation
import ScanningCore
import SpaceLensScanning
import CleaningCore

@MainActor
final class SpaceLensEngine: ObservableObject {
    enum LensPhase: Equatable {
        case idle
        case scanning
        case mapped
        case cleaning
        case cleaned(freed: Int64, failed: Int)
        case failed(String)
    }

    @Published private(set) var phase: LensPhase = .idle {
        didSet { SoundFX.phaseChanged(from: oldValue, to: phase) }
    }
    @Published private(set) var progress: Double = 0
    @Published private(set) var progressText = ""
    @Published private(set) var path: [SpaceLensNode] = [] {
        didSet { refreshVisible() }
    }
    @Published var filter: SpaceLensFilter = .all {
        didSet { refreshVisible() }
    }
    @Published var rootKind: SpaceLensRootKind = .home
    @Published var moveToTrash = true
    /// Selected node ids. Totals come from `selectedNodes`, never from walking
    /// the whole tree — a home folder can hold millions of entries.
    @Published private(set) var selection = Set<String>()
    private var selectedNodes: [String: SpaceLensNode] = [:]

    /// Children of the open folder that match the filter, worked out once per
    /// change instead of on every render (and every row).
    @Published private(set) var visibleChildren: [SpaceLensNode] = []
    @Published private(set) var maxSiblingBytes: Int64 = 1
    @Published private(set) var selectedBytes: Int64 = 0
    @Published private(set) var selectedCount = 0

    enum Mode: Equatable { case map, largeFiles }

    /// Switching views starts a fresh selection, so Remove only ever acts on
    /// what's visible in the current view.
    @Published var mode: Mode = .map {
        didSet { if mode != oldValue { clearSelection() } }
    }

    /// Every file of 100 MB or more in the mapped tree, biggest first.
    @Published private(set) var largeFiles: [SpaceLensNode] = []
    static let largeFileBytes: Int64 = 100_000_000

    private func collectLargeFiles() {
        var found: [SpaceLensNode] = []
        func visit(_ node: SpaceLensNode) {
            for child in node.children {
                if child.isFolder {
                    visit(child)
                } else if child.size >= Self.largeFileBytes {
                    found.append(child)
                }
            }
        }
        if let root = path.first { visit(root) }
        largeFiles = found.sorted { $0.size > $1.size }
    }

    /// Back to the section's start page with the results cleared, ready to run again.
    func startOver() {
        guard !isBusy else { return }
        clearSelection()
        mode = .map
        path = []
        largeFiles = []
        phase = .idle
    }

    func goUp() {
        guard path.count > 1 else { return }
        path.removeLast()
    }

    var selectedNames: [String] {
        selectedNodes.values.sorted { $0.size > $1.size }.map(\.name)
    }

    private var task: Task<Void, Never>?

    init() {
        if DemoMode.isEnabled { loadDemo() }
    }

    /// Demo mode: a made-up map of the chosen root.
    func loadDemo() {
        mode = .map
        clearSelection()
        path = [DemoData.spaceLensTree(for: rootKind)]
        collectLargeFiles()
        progress = 1
        phase = .mapped
    }

    var isBusy: Bool { phase == .scanning || phase == .cleaning }

    var currentNode: SpaceLensNode? { path.last }

    var totalMappedBytes: Int64 { path.first?.size ?? 0 }

    private func refreshVisible() {
        let children = currentNode?.children.filter { filter.matches($0) } ?? []
        visibleChildren = children
        maxSiblingBytes = max(children.map(\.size).max() ?? 0, 1)
    }

    /// Selected items, minus anything already covered by a selected parent folder.
    var removalTargets: [RemovalTarget] {
        let nodes = selectedNodes.values.filter { $0.id != rootId }
        let folders = nodes.filter(\.isFolder).map { $0.id.hasSuffix("/") ? $0.id : $0.id + "/" }
        return nodes
            .filter { node in !folders.contains { node.id.hasPrefix($0) } }
            .map { RemovalTarget(url: $0.url, bytes: $0.size) }
    }

    private func refreshSelectionTotals() {
        let targets = removalTargets
        selectedCount = targets.count
        selectedBytes = targets.map(\.bytes).reduce(0, +)
    }

    private var rootId: String { path.first?.id ?? "" }

    func scan() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }
        progress = 0
        progressText = "Preparing map…"
        phase = .scanning
        selection = []
        selectedNodes = [:]
        refreshSelectionTotals()
        path = []
        let kind = rootKind
        task = Task { await runScan(kind) }
    }

    func setRoot(_ kind: SpaceLensRootKind) {
        guard kind != rootKind else { return }
        rootKind = kind
        scan()
    }

    func cancel() {
        guard phase == .scanning else { return }
        task?.cancel()
        task = nil
        phase = path.isEmpty ? .idle : .mapped
    }

    func open(_ node: SpaceLensNode) {
        guard node.isFolder else {
            toggle(node)
            return
        }
        if let index = path.firstIndex(where: { $0.id == node.id }) {
            path = Array(path.prefix(through: index))
        } else {
            path.append(node)
        }
    }

    func toggle(_ node: SpaceLensNode) {
        if selection.contains(node.id) {
            selection.remove(node.id)
            selectedNodes[node.id] = nil
        } else {
            selection.insert(node.id)
            selectedNodes[node.id] = node
        }
        refreshSelectionTotals()
    }

    func clearSelection() {
        selection.removeAll()
        selectedNodes.removeAll()
        refreshSelectionTotals()
    }

    var hasSelectionInView: Bool {
        guard let current = currentNode else { return false }
        if selection.contains(current.id) { return true }
        return current.children.contains { selection.contains($0.id) }
    }

    func setRootSelected(_ selected: Bool) {
        guard let root = path.first else { return }
        if selected {
            selection.insert(root.id)
            selectedNodes[root.id] = root
        } else {
            selection.remove(root.id)
            selectedNodes[root.id] = nil
        }
        refreshSelectionTotals()
    }

    var isRootSelected: Bool {
        guard let root = path.first else { return false }
        return selection.contains(root.id)
    }

    func clean() {
        let targets = removalTargets
        guard !targets.isEmpty, !isBusy else { return }
        guard !DemoMode.isEnabled else { return } // demo mode never touches the disk
        progress = 0
        progressText = "Preparing removal…"
        phase = .cleaning
        task = Task { await performClean(targets) }
    }

    func dismissSummary() {
        if case .cleaned = phase {
            phase = path.isEmpty ? .idle : .mapped
        }
    }

    private func runScan(_ kind: SpaceLensRootKind) async {
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        do {
            let scanner = SpaceLensScanner()
            let tree = try await offMainThrowing {
                try await scanner.scan(root: kind, sink: sink)
            }
            guard !Task.isCancelled else { return }
            path = [tree]
            collectLargeFiles()
            progress = 1
            phase = .mapped
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    private func performClean(_ targets: [RemovalTarget]) async {
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)

        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink)
        }.value

        let failedSet = Set(outcome.failed)
        let removed = Set(targets.map { $0.url.path }).subtracting(failedSet)
        selection.subtract(removed)
        for id in removed { selectedNodes[id] = nil }
        refreshSelectionTotals()

        if let root = path.first {
            SpaceLensTree.prune(root, removed)
            if removed.contains(currentNode?.id ?? "") || path.contains(where: { removed.contains($0.id) }) {
                path = [root]
            } else {
                refreshVisible()
            }
            collectLargeFiles()
        }
        progress = 1
        phase = .cleaned(freed: outcome.freed, failed: outcome.failed.count)
    }

    private func applyProgress(_ fraction: Double, _ text: String) {
        progress = fraction
        progressText = text
    }
}
