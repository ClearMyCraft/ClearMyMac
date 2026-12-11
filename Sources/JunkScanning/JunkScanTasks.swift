import Foundation
import ScanningCore

public struct CategoryScanTask: ScanTask, Sendable {
    public let label: String
    public let weight: Double
    public let category: JunkCategory
    private let roots: [URL]
    private let perChild: Bool

    public init(label: String, category: JunkCategory, roots: [URL], weight: Double = 1, perChild: Bool = true) {
        self.label = label
        self.category = category
        self.roots = roots
        self.weight = weight
        self.perChild = perChild
    }

    public func run(sink: ProgressSink) async throws -> [ScannedItem] {
        let fm = FileManager.default
        var items: [ScannedItem] = []

        for root in roots {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else { continue }

            if !perChild {
                let attributes = DirectoryWalker.attributes(of: root)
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

            let children = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            let visible = children
                .filter { !$0.lastPathComponent.hasPrefix(".") }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }

            for (index, child) in visible.enumerated() {
                try Task.checkCancellation()
                await sink.report(Double(index) / Double(max(visible.count, 1)), "Scanning \(child.lastPathComponent)…")
                guard let attributes = DirectoryWalker.attributes(of: child), attributes.size > 0 else { continue }
                items.append(ScannedItem(
                    path: child,
                    name: child.lastPathComponent,
                    detail: root.path,
                    category: category,
                    bytes: attributes.size
                ))
            }
        }

        items.sort { $0.bytes > $1.bytes }
        return items
    }
}

public struct SmartScanTaskFactory {
    public init() {}

    public func makeSmartScanTask(minimumDuration: TimeInterval = 4) -> CompoundScanTask {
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
