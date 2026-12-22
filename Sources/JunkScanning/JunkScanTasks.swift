import Foundation
import ScanningCore

public struct CategoryScanTask: ScanTask, Sendable {
    public let label: String
    public let weight: Double
    public let category: JunkCategory
    private let roots: [URL]
    private let selectedByDefault: Bool
    private let unselectedNamePrefixes: [String]
    private let maxConcurrency: Int

    public init(
        label: String,
        category: JunkCategory,
        roots: [URL],
        weight: Double = 1,
        selectedByDefault: Bool = true,
        unselectedNamePrefixes: [String] = [],
        maxConcurrency: Int = 10
    ) {
        self.label = label
        self.category = category
        self.roots = roots
        self.weight = weight
        self.selectedByDefault = selectedByDefault
        self.unselectedNamePrefixes = unselectedNamePrefixes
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

            let rootPath = root.path
            guard let dirEntries = DirectoryWalker.readDirectory(atPath: rootPath) else { continue }
            let visibleNames = dirEntries
                .filter { $0.kind != .symlink && !$0.name.hasPrefix(".") }
                .map(\.name)
                .sorted()

            guard !visibleNames.isEmpty else { continue }
            let totalCount = visibleNames.count
            let category = self.category
            let selectedByDefault = self.selectedByDefault
            let unselectedNamePrefixes = self.unselectedNamePrefixes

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
                            bytes: attributes.size,
                            isSelected: selectedByDefault
                                && !unselectedNamePrefixes.contains(where: childName.hasPrefix)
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

/// Sizes whole named developer toolchain cache roots concurrently as single items.
public struct NamedDirectoryScanTask: ScanTask, Sendable {
    public let label: String
    public let weight: Double
    public let category: JunkCategory
    private let targets: [DeveloperToolchainsKnowledgeBase.Target]

    public init(
        label: String,
        category: JunkCategory,
        targets: [DeveloperToolchainsKnowledgeBase.Target],
        weight: Double = 1
    ) {
        self.label = label
        self.category = category
        self.targets = targets
        self.weight = weight
    }

    public func run(sink: ProgressSink) async throws -> [ScannedItem] {
        guard !targets.isEmpty else { return [] }
        let links = HardLinkRegistry()
        let category = self.category
        let total = targets.count

        let items = try await withThrowingTaskGroup(of: (String, ScannedItem?).self) { group in
            for target in targets {
                group.addTask {
                    try Task.checkCancellation()
                    var isDir: ObjCBool = false
                    guard FileManager.default.fileExists(atPath: target.url.path, isDirectory: &isDir),
                          isDir.boolValue,
                          let attrs = DirectoryWalker.attributes(of: target.url, links: links),
                          attrs.size > 0 else {
                        return (target.name, nil)
                    }
                    return (target.name, ScannedItem(
                        path: target.url,
                        name: target.name,
                        detail: target.url.path,
                        category: category,
                        bytes: attrs.size
                    ))
                }
            }

            var collected: [ScannedItem] = []
            var finished = 0
            while let (name, maybeItem) = try await group.next() {
                finished += 1
                if let item = maybeItem {
                    collected.append(item)
                }
                await sink.report(Double(finished) / Double(total), "Scanning \(name)…")
            }
            return collected
        }

        return items.sorted { $0.bytes > $1.bytes }
    }
}

public struct SmartScanTaskFactory {
    private let home: URL

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
    }

    /// The categories that read folders under `home`, without the scanners that ask the system.
    func folderTasks() -> [any ScanTask] {
        [
            // macOS keeps some of its own state here, and a name does not tell which folders are
            // plain caches. Apple's own are listed for the person to pick.
            CategoryScanTask(
                label: "Application Caches",
                category: .systemJunk,
                roots: CachesKnowledgeBase(home: home).scanRoots,
                weight: 3,
                unselectedNamePrefixes: ["com.apple."]
            ),
            CategoryScanTask(
                label: "Logs",
                category: .systemJunk,
                roots: LogsKnowledgeBase(home: home).scanRoots,
                weight: 1.5
            ),
            // Emptying the Trash cannot be undone, so each item waits for the person to pick it.
            CategoryScanTask(
                label: "Trash Bins",
                category: .trashBins,
                roots: TrashBinsKnowledgeBase(home: home).scanRoots,
                weight: 0.5,
                selectedByDefault: false
            ),
            CategoryScanTask(
                label: "Xcode Junk",
                category: .devJunk,
                roots: XcodeJunkKnowledgeBase(home: home).scanRoots,
                weight: 2
            ),
            CategoryScanTask(
                label: "Xcode Archives",
                category: .devJunk,
                roots: XcodeArchivesKnowledgeBase(home: home).scanRoots,
                weight: 0.5,
                selectedByDefault: false
            ),
        ]
    }

    public func makeSmartScanTask(minimumDuration: TimeInterval = 0) -> CompoundScanTask {
        CompoundScanTask(tasks: folderTasks() + [
            NamedDirectoryScanTask(
                label: "Developer Toolchain Caches",
                category: .devJunk,
                targets: DeveloperToolchainsKnowledgeBase().targets,
                weight: 1.5
            ),
            CreativeAndMessagingScanTask(),
            SystemDataScanTask(),
            BrokenPreferencesScanTask(),
        ], minimumDuration: minimumDuration)
    }
}
