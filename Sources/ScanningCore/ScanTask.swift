import Darwin
import Foundation
import ScanningShims

private final class SinkThrottleState: @unchecked Sendable {
    private var lock = os_unfair_lock_s()
    private var lastReportNanoseconds: UInt64 = 0
    private let minIntervalNanoseconds: UInt64

    init(minInterval: TimeInterval) {
        self.minIntervalNanoseconds = UInt64(max(0, minInterval) * 1_000_000_000)
    }

    func shouldReport(fraction: Double) -> Bool {
        guard minIntervalNanoseconds > 0, fraction > 0.001, fraction < 0.999 else {
            os_unfair_lock_lock(&lock)
            lastReportNanoseconds = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            os_unfair_lock_unlock(&lock)
            return true
        }
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        if now &- lastReportNanoseconds >= minIntervalNanoseconds {
            lastReportNanoseconds = now
            return true
        }
        return false
    }
}

public struct ProgressSink: Sendable {
    public typealias Handler = @Sendable (Double, String) async -> Void

    private let handler: Handler
    private let throttle: SinkThrottleState

    public init(minInterval: TimeInterval = 0.06, handler: @escaping Handler) {
        self.handler = handler
        self.throttle = SinkThrottleState(minInterval: minInterval)
    }

    public func report(_ fraction: Double, _ text: String) async {
        let clamped = min(max(fraction, 0), 1)
        guard throttle.shouldReport(fraction: clamped) else { return }
        await handler(clamped, text)
    }
}

public protocol ScanTask: Sendable {
    var weight: Double { get }
    var label: String { get }
    func run(sink: ProgressSink) async throws -> [ScannedItem]
}

public final class CompoundScanTask: ScanTask, @unchecked Sendable {
    private let tasks: [any ScanTask]
    private let minimumDuration: TimeInterval
    public let weight: Double
    public let label: String

    public init(tasks: [any ScanTask], minimumDuration: TimeInterval = 0) {
        self.tasks = tasks
        self.minimumDuration = minimumDuration
        self.weight = 1
        self.label = "Smart Scan"
    }

    public func run(sink: ProgressSink) async throws -> [ScannedItem] {
        let startedAt = Date()
        let totalWeight = max(tasks.map(\.weight).reduce(0, +), 0.0001)
        let taskList = tasks

        final class ProgressAggregator: @unchecked Sendable {
            private var lock = os_unfair_lock_s()
            private var fractions: [Double]
            private let weights: [Double]
            private let totalWeight: Double

            init(weights: [Double], totalWeight: Double) {
                self.weights = weights
                self.fractions = [Double](repeating: 0, count: weights.count)
                self.totalWeight = totalWeight
            }

            func update(index: Int, fraction: Double) -> Double {
                os_unfair_lock_lock(&lock)
                fractions[index] = min(max(fraction, 0), 1)
                var weighted = 0.0
                for i in weights.indices {
                    weighted += fractions[i] * weights[i]
                }
                os_unfair_lock_unlock(&lock)
                return weighted / totalWeight
            }
        }

        let aggregator = ProgressAggregator(weights: taskList.map(\.weight), totalWeight: totalWeight)
        await sink.report(0.02, "Scanning \(label)…")

        let orderedResults = try await withThrowingTaskGroup(of: (Int, [ScannedItem]).self) { group in
            for (index, task) in taskList.enumerated() {
                group.addTask {
                    try Task.checkCancellation()
                    let subSink = ProgressSink(minInterval: 0.05) { fraction, text in
                        let combined = aggregator.update(index: index, fraction: fraction)
                        await sink.report(combined, text)
                    }
                    let items = try await task.run(sink: subSink)
                    _ = aggregator.update(index: index, fraction: 1.0)
                    return (index, items)
                }
            }

            var buckets = [[ScannedItem]](repeating: [], count: taskList.count)
            for try await (index, items) in group {
                buckets[index] = items
            }
            return buckets.flatMap { $0 }
        }

        if minimumDuration > 0 {
            let elapsed = Date().timeIntervalSince(startedAt)
            if elapsed < minimumDuration {
                let floorFraction = min(elapsed / minimumDuration, 0.97)
                while Date().timeIntervalSince(startedAt) < minimumDuration {
                    try await Task.sleep(for: .milliseconds(60))
                    let paced = min(Date().timeIntervalSince(startedAt) / minimumDuration, 1)
                    await sink.report(max(floorFraction, paced), "Almost done…")
                }
            }
        }
        await sink.report(1, "Scan complete")
        return orderedResults
    }
}

/// Space a file really takes on disk.
public func onDiskBytes(_ values: URLResourceValues) -> Int64 {
    Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
}

/// Counts each hard-linked file once using lock-protected integer (dev, ino) keys.
public final class HardLinkRegistry: @unchecked Sendable {
    private struct FileKey: Hashable {
        let dev: Int32
        let ino: UInt64
    }

    private var seen = Set<FileKey>()
    private var lock = os_unfair_lock_s()

    public init() {}

    @inline(__always)
    public func isFirstSighting(dev: Int32, ino: UInt64) -> Bool {
        let key = FileKey(dev: dev, ino: ino)
        os_unfair_lock_lock(&lock)
        let inserted = seen.insert(key).inserted
        os_unfair_lock_unlock(&lock)
        return inserted
    }

    public func isFirstSighting(_ url: URL, _ values: URLResourceValues) -> Bool {
        guard let links = values.linkCount, links > 1 else { return true }
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return true }
        return isFirstSighting(dev: Int32(info.st_dev), ino: info.st_ino)
    }

    public static let keys: Set<URLResourceKey> = [.linkCountKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
}

/// Device a path lives on (`st_dev`), used to stay on one disk like `du -x`.
public func deviceID(_ url: URL) -> dev_t? {
    var info = stat()
    return lstat(url.path, &info) == 0 ? info.st_dev : nil
}

/// Lightweight directory entry returned by kernel `getattrlistbulk`.
public struct BulkDirEntry: Sendable {
    public enum Kind: UInt32, Sendable {
        case regularFile = 1
        case directory = 2
        case symlink = 5
        case other = 0
    }

    public let name: String
    public let kind: Kind
    public let dev: Int32
    public let ino: UInt64
    public let mtimeSec: Int64
    public let linkCount: UInt32
    public let onDiskBytes: Int64
    public let logicalBytes: Int64

    public var modified: Date? {
        mtimeSec > 0 ? Date(timeIntervalSince1970: TimeInterval(mtimeSec)) : nil
    }
}

private let cHardLinkTrampoline: CMMHardLinkCheckFn = { ctx, dev, ino in
    guard let ctx else { return true }
    let registry = Unmanaged<HardLinkRegistry>.fromOpaque(ctx).takeUnretainedValue()
    return registry.isFirstSighting(dev: dev, ino: ino)
}

private let cCancelTrampoline: CMMCancelCheckFn = { _ in
    Task.isCancelled
}

public enum DirectoryWalker {
    /// Fast kernel-batched (`getattrlistbulk`) size & latest-mtime summary of a file or directory tree.
    public static func attributes(of url: URL, links: HardLinkRegistry? = nil) -> FileAttributes? {
        let path = url.path
        let registry = links ?? HardLinkRegistry()
        let result = registry.withOpaquePointer { regPtr in
            path.withCString { cPath in
                CMMSumTree(cPath, regPtr, cHardLinkTrampoline, nil, cCancelTrampoline)
            }
        }
        guard result.exists == 1 else { return nil }
        let modified: Date? = result.hasMtime == 1 ? Date(timeIntervalSince1970: TimeInterval(result.latestMtimeSec)) : nil
        return FileAttributes(
            url: url,
            name: url.lastPathComponent,
            isDirectory: result.isDirectory == 1,
            size: result.totalBytes,
            modified: modified
        )
    }

    /// Reads all direct entries of a directory in batched `getattrlistbulk` syscalls without following symlinks.
    public static func readDirectory(atPath path: String) -> [BulkDirEntry]? {
        final class Collector {
            var entries: [BulkDirEntry] = []
        }
        let collector = Collector()
        let ptr = Unmanaged.passUnretained(collector).toOpaque()
        let rc = path.withCString { cPath in
            CMMReadDirBulk(cPath, ptr) { ctx, rawPtr in
                guard let ctx, let rawPtr else { return }
                let raw = rawPtr.pointee
                let box = Unmanaged<Collector>.fromOpaque(ctx).takeUnretainedValue()
                let name = String(cString: raw.name)
                let kind: BulkDirEntry.Kind
                switch Int(raw.objType) {
                case Int(CMM_OBJ_REG): kind = .regularFile
                case Int(CMM_OBJ_DIR): kind = .directory
                case Int(CMM_OBJ_LNK): kind = .symlink
                default: kind = .other
                }
                box.entries.append(BulkDirEntry(
                    name: name,
                    kind: kind,
                    dev: raw.dev,
                    ino: raw.ino,
                    mtimeSec: raw.mtimeSec,
                    linkCount: raw.linkCount,
                    onDiskBytes: raw.onDiskBytes,
                    logicalBytes: raw.logicalBytes
                ))
            }
        }
        return rc >= 0 ? collector.entries : nil
    }

    @discardableResult
    /// Walks every regular file in a tree on one volume (`du -x`) via `getattrlistbulk`, counting hard links once.
    public static func walk(_ root: URL, links shared: HardLinkRegistry? = nil, visit: (FileAttributes) -> Void) -> Int {
        let rootPath = root.path
        var rootStat = stat()
        guard lstat(rootPath, &rootStat) == 0, (rootStat.st_mode & S_IFMT) == S_IFDIR else { return 0 }
        let rootDev = Int32(rootStat.st_dev)
        let links = shared ?? HardLinkRegistry()

        var stack: [String] = [rootPath]
        var visited = 0
        var dirsChecked = 0

        while let dirPath = stack.popLast() {
            if (dirsChecked & 31) == 0, Task.isCancelled { break }
            dirsChecked += 1
            guard let entries = readDirectory(atPath: dirPath) else { continue }
            let prefix = dirPath.hasSuffix("/") ? dirPath : dirPath + "/"

            for entry in entries {
                switch entry.kind {
                case .symlink, .other:
                    continue
                case .directory:
                    guard entry.dev == rootDev else { continue }
                    stack.append(prefix + entry.name)
                case .regularFile:
                    let fullPath = prefix + entry.name
                    let first = entry.linkCount > 1 ? links.isFirstSighting(dev: entry.dev, ino: entry.ino) : true
                    let attributes = FileAttributes(
                        url: URL(fileURLWithPath: fullPath, isDirectory: false),
                        name: entry.name,
                        isDirectory: false,
                        size: first ? entry.onDiskBytes : 0,
                        modified: entry.modified
                    )
                    visit(attributes)
                    visited += 1
                }
            }
        }
        return visited
    }
}

private extension HardLinkRegistry {
    func withOpaquePointer<R>(_ body: (UnsafeMutableRawPointer) -> R) -> R {
        withExtendedLifetime(self) {
            body(Unmanaged.passUnretained(self).toOpaque())
        }
    }
}
