import Foundation

public struct CleanupHistoryEntryItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let originalPath: String
    public let trashedPath: String?
    public let bytes: Int64
    public let safetyReason: String
    public var restoredAt: Date?

    public init(
        id: String = UUID().uuidString,
        name: String,
        originalPath: String,
        trashedPath: String?,
        bytes: Int64,
        safetyReason: String,
        restoredAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.originalPath = originalPath
        self.trashedPath = trashedPath
        self.bytes = bytes
        self.safetyReason = safetyReason
        self.restoredAt = restoredAt
    }

    public var canRestoreFromTrash: Bool {
        guard restoredAt == nil, let trashedPath else { return false }
        return FileManager.default.fileExists(atPath: trashedPath)
    }
}

public struct CleanupHistoryBatch: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let timestamp: Date
    public let section: String
    public let strategy: String
    public let totalBytes: Int64
    public var items: [CleanupHistoryEntryItem]

    public init(
        id: String = UUID().uuidString,
        timestamp: Date = Date(),
        section: String,
        strategy: String,
        totalBytes: Int64,
        items: [CleanupHistoryEntryItem]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.section = section
        self.strategy = strategy
        self.totalBytes = totalBytes
        self.items = items
    }

    public var restorableCount: Int {
        items.filter(\.canRestoreFromTrash).count
    }
}

/// Thread-safe persistent JSON ledger of every cleanup operation, supporting 1-click restore
/// while items remain in macOS Trash and plain-text audit log export.
public final class CleanupHistoryStore: @unchecked Sendable {
    public static let shared = CleanupHistoryStore()

    private let lock = NSLock()
    private let fileURL: URL
    private let maxBatches: Int

    public init(storageURL: URL? = nil, maxBatches: Int = 100) {
        if let storageURL {
            self.fileURL = storageURL
        } else {
            let base = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/ClearMyMac", isDirectory: true)
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            self.fileURL = base.appendingPathComponent("cleanup-history.json")
        }
        self.maxBatches = maxBatches
    }

    public func loadBatches() -> [CleanupHistoryBatch] {
        lock.lock()
        defer { lock.unlock() }
        return readUnlocked()
    }

    @discardableResult
    public func record(
        section: String,
        strategy: String,
        records: [TrashedItemRecord],
        at timestamp: Date = Date()
    ) -> CleanupHistoryBatch {
        let entryItems = records.map {
            CleanupHistoryEntryItem(
                name: $0.name,
                originalPath: $0.originalPath,
                trashedPath: $0.trashedPath,
                bytes: $0.bytes,
                safetyReason: $0.safetyReason
            )
        }
        let batch = CleanupHistoryBatch(
            timestamp: timestamp,
            section: section,
            strategy: strategy,
            totalBytes: records.map(\.bytes).reduce(0, +),
            items: entryItems
        )

        lock.lock()
        defer { lock.unlock() }
        var all = readUnlocked()
        all.insert(batch, at: 0)
        if all.count > maxBatches {
            all = Array(all.prefix(maxBatches))
        }
        writeUnlocked(all)
        return batch
    }

    public struct RestoreOutcome: Sendable {
        public let restoredCount: Int
        public let failedCount: Int
        public let restoredBytes: Int64
    }

    public func restoreItem(batchID: String, itemID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        var batches = readUnlocked()
        guard let bIdx = batches.firstIndex(where: { $0.id == batchID }),
              let iIdx = batches[bIdx].items.firstIndex(where: { $0.id == itemID }) else {
            return false
        }
        let item = batches[bIdx].items[iIdx]
        guard item.restoredAt == nil,
              let trashedPath = item.trashedPath,
              FileManager.default.fileExists(atPath: trashedPath) else {
            return false
        }

        let fm = FileManager.default
        let src = URL(fileURLWithPath: trashedPath)
        var dst = URL(fileURLWithPath: item.originalPath)
        let parent = dst.deletingLastPathComponent()
        try? fm.createDirectory(at: parent, withIntermediateDirectories: true)

        if fm.fileExists(atPath: dst.path) {
            let ext = dst.pathExtension
            let stem = dst.deletingPathExtension().lastPathComponent
            let suffix = ext.isEmpty ? "" : ".\(ext)"
            dst = parent.appendingPathComponent("\(stem)-restored\(suffix)")
        }

        do {
            try fm.moveItem(at: src, to: dst)
            batches[bIdx].items[iIdx].restoredAt = Date()
            writeUnlocked(batches)
            return true
        } catch {
            return false
        }
    }

    public func restoreBatch(batchID: String) -> RestoreOutcome {
        let batches = loadBatches()
        guard let batch = batches.first(where: { $0.id == batchID }) else {
            return RestoreOutcome(restoredCount: 0, failedCount: 0, restoredBytes: 0)
        }
        var ok = 0
        var fail = 0
        var bytes: Int64 = 0
        for item in batch.items where item.canRestoreFromTrash {
            if restoreItem(batchID: batchID, itemID: item.id) {
                ok += 1
                bytes += item.bytes
            } else {
                fail += 1
            }
        }
        return RestoreOutcome(restoredCount: ok, failedCount: fail, restoredBytes: bytes)
    }

    public func clearHistory() {
        lock.lock()
        defer { lock.unlock() }
        writeUnlocked([])
    }

    public static func formatPlainTextLog(batches: [CleanupHistoryBatch]) -> String {
        let formatter = ISO8601DateFormatter()
        let byteFmt = ByteCountFormatter()
        byteFmt.countStyle = .file

        var lines: [String] = [
            "ClearMyMac Cleanup Audit Log",
            "Generated: \(formatter.string(from: Date()))",
            "Total Sessions: \(batches.count)",
            String(repeating: "=", count: 72),
            ""
        ]

        for batch in batches {
            lines.append("[\(formatter.string(from: batch.timestamp))] \(batch.section) · \(byteFmt.string(fromByteCount: batch.totalBytes)) (\(batch.strategy))")
            for item in batch.items {
                let status: String
                if item.restoredAt != nil {
                    status = "RESTORED"
                } else if item.canRestoreFromTrash {
                    status = "IN TRASH"
                } else {
                    status = "REMOVED"
                }
                lines.append("  - [\(status)] \(item.originalPath) (\(byteFmt.string(fromByteCount: item.bytes)))")
                lines.append("    Why safe: \(item.safetyReason)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public func exportPlainTextLog() -> String {
        Self.formatPlainTextLog(batches: loadBatches())
    }

    private func readUnlocked() -> [CleanupHistoryBatch] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([CleanupHistoryBatch].self, from: data)) ?? []
    }

    private func writeUnlocked(_ batches: [CleanupHistoryBatch]) {
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(batches) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }
}

// MARK: - Storage Trend History ("What Grew Since Last Scan")

public struct StorageSnapshotPoint: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let timestamp: Date
    public let diskFreeBytes: Int64
    public let diskTotalBytes: Int64
    public let categoryBytes: [String: Int64]

    public init(
        id: String = UUID().uuidString,
        timestamp: Date = Date(),
        diskFreeBytes: Int64,
        diskTotalBytes: Int64,
        categoryBytes: [String: Int64]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.diskFreeBytes = diskFreeBytes
        self.diskTotalBytes = diskTotalBytes
        self.categoryBytes = categoryBytes
    }

    public var diskUsedBytes: Int64 {
        max(0, diskTotalBytes - diskFreeBytes)
    }
}

public struct CategoryGrowthDelta: Identifiable, Hashable, Sendable {
    public let category: String
    public let previousBytes: Int64
    public let currentBytes: Int64
    public var deltaBytes: Int64 { currentBytes - previousBytes }
    public var id: String { category }

    public init(category: String, previousBytes: Int64, currentBytes: Int64) {
        self.category = category
        self.previousBytes = previousBytes
        self.currentBytes = currentBytes
    }
}

public struct StorageTrendComparison: Sendable {
    public let previous: StorageSnapshotPoint
    public let current: StorageSnapshotPoint
    public let usedDeltaBytes: Int64
    public let categoryDeltas: [CategoryGrowthDelta]

    public var topGrowingCategories: [CategoryGrowthDelta] {
        categoryDeltas.filter { $0.deltaBytes > 0 }.sorted { $0.deltaBytes > $1.deltaBytes }
    }
}

public final class StorageTrendStore: @unchecked Sendable {
    public static let shared = StorageTrendStore()

    private let lock = NSLock()
    private let fileURL: URL
    private let maxPoints: Int

    public init(storageURL: URL? = nil, maxPoints: Int = 60) {
        if let storageURL {
            self.fileURL = storageURL
        } else {
            let base = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/ClearMyMac", isDirectory: true)
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            self.fileURL = base.appendingPathComponent("storage-trends.json")
        }
        self.maxPoints = maxPoints
    }

    public func loadSnapshots() -> [StorageSnapshotPoint] {
        lock.lock()
        defer { lock.unlock() }
        return readUnlocked()
    }

    @discardableResult
    public func recordSnapshot(
        diskFreeBytes: Int64? = nil,
        diskTotalBytes: Int64? = nil,
        categoryBytes: [String: Int64],
        at timestamp: Date = Date()
    ) -> StorageSnapshotPoint {
        let (free, total) = Self.currentVolumeUsage(overrideFree: diskFreeBytes, overrideTotal: diskTotalBytes)
        let point = StorageSnapshotPoint(
            timestamp: timestamp,
            diskFreeBytes: free,
            diskTotalBytes: total,
            categoryBytes: categoryBytes
        )
        lock.lock()
        defer { lock.unlock() }
        var all = readUnlocked()
        all.append(point)
        if all.count > maxPoints {
            all = Array(all.suffix(maxPoints))
        }
        writeUnlocked(all)
        return point
    }

    public func latestComparison() -> StorageTrendComparison? {
        let points = loadSnapshots()
        guard points.count >= 2 else { return nil }
        let prev = points[points.count - 2]
        let curr = points[points.count - 1]
        return Self.compare(previous: prev, current: curr)
    }

    public static func compare(previous: StorageSnapshotPoint, current: StorageSnapshotPoint) -> StorageTrendComparison {
        let keys = Set(previous.categoryBytes.keys).union(current.categoryBytes.keys)
        let deltas = keys.map { key in
            CategoryGrowthDelta(
                category: key,
                previousBytes: previous.categoryBytes[key] ?? 0,
                currentBytes: current.categoryBytes[key] ?? 0
            )
        }
        .filter { $0.deltaBytes != 0 }
        .sorted { abs($0.deltaBytes) > abs($1.deltaBytes) }

        return StorageTrendComparison(
            previous: previous,
            current: current,
            usedDeltaBytes: current.diskUsedBytes - previous.diskUsedBytes,
            categoryDeltas: deltas
        )
    }

    private static func currentVolumeUsage(overrideFree: Int64?, overrideTotal: Int64?) -> (Int64, Int64) {
        if let f = overrideFree, let t = overrideTotal { return (f, t) }
        let root = URL(fileURLWithPath: "/")
        let values = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        let free = overrideFree ?? Int64(values?.volumeAvailableCapacityForImportantUsage ?? 0)
        let total = overrideTotal ?? Int64(values?.volumeTotalCapacity ?? 0)
        return (free, total)
    }

    private func readUnlocked() -> [StorageSnapshotPoint] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([StorageSnapshotPoint].self, from: data)) ?? []
    }

    private func writeUnlocked(_ points: [StorageSnapshotPoint]) {
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(points) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }
}
