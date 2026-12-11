import Foundation
import ScanningCore

public struct CategoryScanTask: ScanTask, Sendable {
    public let label: String
    public let weight: Double
    public let category: JunkCategory
    private let roots: [URL]
    private let perChild: Bool
    private let maxConcurrency: Int

    public init(
        label: String,
        category: JunkCategory,
        roots: [URL],
        weight: Double = 1,
        perChild: Bool = true,
        maxConcurrency: Int = 10
    ) {
        self.label = label
        self.category = category
        self.roots = roots
        self.weight = weight
        self.perChild = perChild
        self.maxConcurrency = max(1, maxConcurrency)
    }

    public func run(sink: ProgressSink) async throws -> [ScannedItem] {
        let fm = FileManager.default
        let links = HardLinkRegistry()
        var items: [ScannedItem] = []

        for root in roots {
            try Task.checkCancellation()
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else { continue }

            if !perChild {
                let attributes = DirectoryWalker.attributes(of: root, links: links)
                guard let attributes, attributes.size > 0 else { continue }
                items.append(ScannedItem(
                    path: root,
                    name: category == .trashBins ? "Trash" : root.lastPathComponent,
                    detail: root.path,
                    category: category,
                    bytes: attributes.size
                ))
                continue
            }

            let rootPath = root.path
            guard let dirEntries = DirectoryWalker.readDirectory(atPath: rootPath) else { continue }
            let visibleNames = dirEntries
                .filter { $0.kind != .symlink && !$0.name.hasPrefix(".") }
                .map(\.name)
                .sorted()

            guard !visibleNames.isEmpty else { continue }
            let totalCount = visibleNames.count
            let category = self.category

            let rootItems = try await withThrowingTaskGroup(of: (String, ScannedItem?).self) { group in
                var cursor = 0

                func enqueueNext() {
                    guard cursor < totalCount else { return }
                    let childName = visibleNames[cursor]
                    cursor += 1
                    let childURL = root.appendingPathComponent(childName)
                    group.addTask {
                        try Task.checkCancellation()
                        guard let attributes = DirectoryWalker.attributes(of: childURL, links: links),
                              attributes.size > 0 else {
                            return (childName, nil)
                        }
                        return (childName, ScannedItem(
                            path: childURL,
                            name: childName,
                            detail: rootPath,
                            category: category,
                            bytes: attributes.size
                        ))
                    }
                }

                for _ in 0..<min(maxConcurrency, totalCount) {
                    enqueueNext()
                }

                var collected: [ScannedItem] = []
                collected.reserveCapacity(totalCount)
                var finished = 0

                while let (childName, maybeItem) = try await group.next() {
                    finished += 1
                    if let item = maybeItem {
                        collected.append(item)
                    }
                    await sink.report(Double(finished) / Double(totalCount), "Scanning \(childName)…")
                    if !Task.isCancelled {
                        enqueueNext()
                    }
                }
                return collected
            }

            items.append(contentsOf: rootItems)
        }

        items.sort { $0.bytes > $1.bytes }
        return items
    }
}

public struct SmartScanTaskFactory {
    public init() {}

    public func makeSmartScanTask(minimumDuration: TimeInterval = 0) -> CompoundScanTask {
        CompoundScanTask(tasks: [
            CategoryScanTask(
                label: "Application Caches",
                category: .systemJunk,
                roots: CachesKnowledgeBase().scanRoots,
                weight: 3
            ),
            CategoryScanTask(
                label: "User & System Logs",
                category: .systemJunk,
                roots: LogsKnowledgeBase().scanRoots,
                weight: 1.5
            ),
            CategoryScanTask(
                label: "Trash Bins",
                category: .trashBins,
                roots: TrashBinsKnowledgeBase().scanRoots,
                weight: 0.5,
                perChild: false
            ),
            CategoryScanTask(
                label: "Xcode Junk",
                category: .devJunk,
                roots: XcodeJunkKnowledgeBase().scanRoots,
                weight: 2
            ),
        ], minimumDuration: minimumDuration)
    }
}
