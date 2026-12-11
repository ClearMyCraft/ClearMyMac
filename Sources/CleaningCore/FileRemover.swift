import Foundation
import ScanningCore

public struct RemovalTarget: Sendable {
    public let url: URL
    public let bytes: Int64

    public init(url: URL, bytes: Int64) {
        self.url = url
        self.bytes = bytes
    }
}

public protocol FileRemover: Sendable {
    var name: String { get }
    func remove(_ target: RemovalTarget) throws
}

public struct MoveToTrashFileRemover: FileRemover {
    public let name = "MoveToTrash"

    public init() {}

    public func remove(_ target: RemovalTarget) throws {
        try FileManager.default.trashItem(at: target.url, resultingItemURL: nil)
    }
}

public struct DirectFileRemover: FileRemover {
    public let name = "DirectRemove"

    public init() {}

    public func remove(_ target: RemovalTarget) throws {
        try FileManager.default.removeItem(at: target.url)
    }
}

public struct ConfigDependentFileRemover: FileRemover {
    public let name = "ConfigDependent"
    private let moveToTrash: Bool

    public init(moveToTrash: Bool) {
        self.moveToTrash = moveToTrash
    }

    public func remove(_ target: RemovalTarget) throws {
        let remover: FileRemover = moveToTrash ? MoveToTrashFileRemover() : DirectFileRemover()
        try remover.remove(target)
    }
}

public struct CleanOutcome: Sendable {
    public let freed: Int64
    public let failed: [String]
    public let strategy: String

    public init(freed: Int64, failed: [String], strategy: String) {
        self.freed = freed
        self.failed = failed
        self.strategy = strategy
    }
}

public enum CleaningProcessor {
    public static func clean(
        _ targets: [RemovalTarget],
        remover: FileRemover,
        sink: ProgressSink
    ) async -> CleanOutcome {
        var freed: Int64 = 0
        var failed: [String] = []
        for (index, target) in targets.enumerated() {
            if Task.isCancelled { break }
            await sink.report(
                Double(index) / Double(max(targets.count, 1)),
                "Removing \(target.url.lastPathComponent)…"
            )
            do {
                try remover.remove(target)
                freed += target.bytes
            } catch {
                failed.append(target.url.path)
            }
        }
        await sink.report(1, "Done")
        return CleanOutcome(freed: freed, failed: failed, strategy: remover.name)
    }
}
