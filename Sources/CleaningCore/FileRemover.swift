import Foundation
import ScanningCore

public struct RemovalTarget: Sendable {
    public let url: URL
    public let bytes: Int64
    public let safetyReason: String

    public init(
        url: URL,
        bytes: Int64,
        safetyReason: String = "Moved safely to macOS Trash first so you can restore it anytime."
    ) {
        self.url = url
        self.bytes = bytes
        self.safetyReason = safetyReason
    }
}

public struct TrashedItemRecord: Codable, Hashable, Sendable {
    public let name: String
    public let originalPath: String
    public let trashedPath: String?
    public let bytes: Int64
    public let safetyReason: String

    public init(
        name: String,
        originalPath: String,
        trashedPath: String?,
        bytes: Int64,
        safetyReason: String
    ) {
        self.name = name
        self.originalPath = originalPath
        self.trashedPath = trashedPath
        self.bytes = bytes
        self.safetyReason = safetyReason
    }
}

public protocol FileRemover: Sendable {
    var name: String { get }
    @discardableResult
    func remove(_ target: RemovalTarget) throws -> URL?
}

public struct MoveToTrashFileRemover: FileRemover {
    public let name = "MoveToTrash"

    public init() {}

    @discardableResult
    public func remove(_ target: RemovalTarget) throws -> URL? {
        var resulting: NSURL?
        try FileManager.default.trashItem(at: target.url, resultingItemURL: &resulting)
        return resulting as URL?
    }
}

public struct DirectFileRemover: FileRemover {
    public let name = "DirectRemove"

    public init() {}

    @discardableResult
    public func remove(_ target: RemovalTarget) throws -> URL? {
        try FileManager.default.removeItem(at: target.url)
        return nil
    }
}

/// Moves items to the Trash, or deletes them when the person turned "Move to Trash" off.
/// Items that are already in the Trash are deleted, because emptying it is what was asked for.
public struct ConfigDependentFileRemover: FileRemover {
    public let name: String
    private let moveToTrash: Bool

    public init(moveToTrash: Bool) {
        self.moveToTrash = moveToTrash
        self.name = moveToTrash ? "MoveToTrash" : "DirectRemove"
    }

    @discardableResult
    public func remove(_ target: RemovalTarget) throws -> URL? {
        let useTrash = moveToTrash && !TrashLocation.contains(target.url)
        let remover: FileRemover = useTrash ? MoveToTrashFileRemover() : DirectFileRemover()
        return try remover.remove(target)
    }
}

public struct CleanOutcome: Sendable {
    public let freed: Int64
    public let failed: [String]
    public let strategy: String
    public let records: [TrashedItemRecord]

    /// Part of `freed` that now sits in the Trash. It takes up space until the Trash is emptied.
    public var bytesInTrash: Int64 {
        records.filter { $0.trashedPath != nil }.map(\.bytes).reduce(0, +)
    }

    public init(
        freed: Int64,
        failed: [String],
        strategy: String,
        records: [TrashedItemRecord] = []
    ) {
        self.freed = freed
        self.failed = failed
        self.strategy = strategy
        self.records = records
    }
}

public enum CleaningProcessor {
    public static func clean(
        _ targets: [RemovalTarget],
        remover: FileRemover,
        sink: ProgressSink,
        sectionName: String? = nil,
        recordHistory: Bool = true,
        protectedPaths: ProtectedPaths = ProtectedPaths(),
        exclusions: Exclusions = .saved()
    ) async -> CleanOutcome {
        var freed: Int64 = 0
        var failed: [String] = []
        var records: [TrashedItemRecord] = []

        for (index, target) in targets.enumerated() {
            if Task.isCancelled { break }
            await sink.report(
                Double(index) / Double(max(targets.count, 1)),
                "Removing \(target.url.lastPathComponent)…"
            )
            guard !protectedPaths.isProtected(target.url), !exclusions.protects(path: target.url.path) else {
                failed.append(target.url.path)
                continue
            }
            do {
                let trashedURL = try remover.remove(target)
                freed += target.bytes
                records.append(TrashedItemRecord(
                    name: target.url.lastPathComponent,
                    originalPath: target.url.path,
                    trashedPath: trashedURL?.path,
                    bytes: target.bytes,
                    safetyReason: target.safetyReason
                ))
            } catch {
                failed.append(target.url.path)
            }
        }
        await sink.report(1, "Done")
        let outcome = CleanOutcome(freed: freed, failed: failed, strategy: remover.name, records: records)
        if recordHistory && !records.isEmpty {
            CleanupHistoryStore.shared.record(
                section: sectionName ?? "Cleanup",
                strategy: remover.name,
                records: records
            )
        }
        return outcome
    }
}
