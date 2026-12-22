import Foundation
import SwiftUI
import ScanningCore
import JunkScanning
import CleaningCore

@MainActor
final class ScanEngine: ObservableObject {
    enum Phase: Equatable {
        case idle
        case scanning
        case review
        case cleaning
        case cleaned(freed: Int64, inTrash: Int64, failed: Int)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle {
        didSet { SoundFX.phaseChanged(from: oldValue, to: phase) }
    }
    @Published private(set) var results: ScanResults?
    @Published private(set) var progress: Double = 0
    @Published private(set) var progressText = ""
    @Published var searchText = ""
    @Published var moveToTrash: Bool = UserDefaults.standard.object(forKey: IgnoreStore.defaultMoveToTrashKey) as? Bool ?? true

    private var task: Task<Void, Never>?

    init() {
        if DemoMode.isEnabled { loadDemo() }
    }

    /// Demo mode: made-up results, ready to review.
    func loadDemo() {
        results = ScanResults(items: DemoData.junk)
        progress = 1
        progressText = ""
        showOverview = true
        focusCategory = nil
        phase = .review
    }

    // MARK: Overview navigation

    /// After a scan the section opens on a short brief; cards drill into the list.
    @Published var showOverview = true

    func backToOverview() { showOverview = true }
    /// Back to the section's start page with the results cleared, ready to run again.
    func startOver() {
        guard !isBusy else { return }
        showOverview = true
        focusCategory = nil
        done()
    }
    /// Category to expand and scroll to when the list opens from a card.
    @Published private(set) var focusCategory: JunkCategory?

    func open(_ category: JunkCategory?) {
        focusCategory = category
        searchText = ""
        showOverview = false
    }

    func exclude(_ item: ScannedItem) {
        IgnoreStore.shared.add(item.path)
        guard var remaining = results else { return }
        remaining.items.removeAll { IgnoreStore.shared.isExcluded($0.path) }
        results = remaining
    }

    func isCategorySelected(_ category: JunkCategory) -> Bool {
        results?.items(in: category).contains(where: \.isSelected) ?? false
    }

    var isBusy: Bool { phase == .scanning || phase == .cleaning }

    var selectedItems: [ScannedItem] {
        results?.items.filter(\.isSelected) ?? []
    }

    var selectedBytes: Int64 {
        results?.selectedBytes ?? 0
    }

    func startScan() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }
        results = nil
        progress = 0
        progressText = "Preparing…"
        showOverview = true
        focusCategory = nil
        phase = .scanning
        task = Task { await runScan() }
    }

    func cancel() {
        guard phase == .scanning else { return }
        task?.cancel()
        task = nil
        phase = .idle
    }

    func toggle(_ item: ScannedItem) {
        guard var items = results?.items,
              let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].isSelected.toggle()
        results?.items = items
    }

    func setCategorySelected(_ category: JunkCategory, selected: Bool) {
        guard var items = results?.items else { return }
        for index in items.indices where items[index].category == category {
            items[index].isSelected = selected
        }
        results?.items = items
    }

    func setAllSelected(_ selected: Bool) {
        guard var items = results?.items else { return }
        for index in items.indices { items[index].isSelected = selected }
        results?.items = items
    }

    /// Items in the list the user is looking at: one category when opened
    /// from its card, everything when opened with Review All.
    var scopedItems: [ScannedItem] {
        guard let focusCategory else { return results?.items ?? [] }
        return results?.items(in: focusCategory) ?? []
    }

    var scopedSelectedItems: [ScannedItem] { scopedItems.filter(\.isSelected) }
    var scopedSelectedBytes: Int64 { scopedSelectedItems.map(\.bytes).reduce(0, +) }

    func setScopeSelected(_ selected: Bool) {
        if let focusCategory {
            setCategorySelected(focusCategory, selected: selected)
        } else {
            setAllSelected(selected)
        }
    }

    /// Says what will happen to these items, for the confirmation dialog.
    func removalNotice(for items: [ScannedItem]) -> String {
        let alreadyInTrash = items.filter { $0.category == .trashBins }.count
        if !moveToTrash || alreadyInTrash == items.count {
            return "Items are deleted permanently. This cannot be undone."
        }
        let notice = "Items are moved to the Trash so you can restore them if needed."
        return alreadyInTrash == 0
            ? notice
            : notice + "\nItems already in the Trash are deleted permanently."
    }

    /// Cleans what is selected. `scoped` limits it to the open list, so a
    /// category page can never remove items from another category.
    func clean(scoped: Bool = false) {
        let items = scoped ? scopedSelectedItems : selectedItems
        guard !items.isEmpty, !isBusy else { return }
        guard !DemoMode.isEnabled else { return } // demo mode never touches the disk
        progress = 0
        progressText = "Preparing removal…"
        phase = .cleaning
        task = Task { await performClean(items) }
    }

    func done() {
        results = nil
        progress = 0
        progressText = ""
        phase = .idle
    }

    private func runScan() async {
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        do {
            let scanTask = SmartScanTaskFactory().makeSmartScanTask()
            let items = try await offMainThrowing {
                try await scanTask.run(sink: sink)
            }
            guard !Task.isCancelled else { return }
            let filtered = items.filter { !IgnoreStore.shared.isExcluded($0.path) }
            let resolved = ScanResults(items: filtered)
            var catBytes: [String: Int64] = [:]
            for cat in resolved.categories {
                catBytes[cat.rawValue] = resolved.bytes(in: cat)
            }
            _ = StorageTrendStore.shared.recordSnapshot(categoryBytes: catBytes)
            results = resolved
            progress = 1
            phase = resolved.items.isEmpty
                ? .failed("Nothing to clean — your Mac is already spotless.")
                : .review
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            phase = .failed(error.localizedDescription)
        }
    }

    private func performClean(_ items: [ScannedItem]) async {
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)
        let targets = items.map { RemovalTarget(url: $0.path, bytes: $0.bytes, safetyReason: $0.safetyReason) }

        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink, sectionName: "Smart Care")
        }.value

        if var remaining = results {
            remaining.items.removeAll { outcome.failed.contains($0.id) }
            results = remaining.items.isEmpty ? nil : remaining
        }
        progress = 1
        phase = .cleaned(freed: outcome.freed, inTrash: outcome.bytesInTrash, failed: outcome.failed.count)
    }

    private func applyProgress(_ fraction: Double, _ text: String) {
        progress = fraction
        progressText = text
    }
}
