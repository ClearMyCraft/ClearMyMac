import Foundation

public struct ProgressSink: Sendable {
    public typealias Handler = @Sendable (Double, String) async -> Void

    private let handler: Handler

    public init(handler: @escaping Handler) {
        self.handler = handler
    }

    public func report(_ fraction: Double, _ text: String) async {
        await handler(min(max(fraction, 0), 1), text)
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
        var all: [ScannedItem] = []
        var completed: Double = 0

        for task in tasks {
            try Task.checkCancellation()
            let base = completed / totalWeight
            let span = task.weight / totalWeight
            await sink.report(base, "Scanning \(task.label)…")
            let items = try await task.run(sink: ProgressSink { [base, span] fraction, text in
                await sink.report(base + span * fraction, text)
            })
            all.append(contentsOf: items)
            completed += task.weight
        }

        let elapsed = Date().timeIntervalSince(startedAt)
        if elapsed < minimumDuration {
            let floorFraction = min(elapsed / minimumDuration, 0.97)
            while Date().timeIntervalSince(startedAt) < minimumDuration {
                try await Task.sleep(for: .milliseconds(60))
                let paced = min(Date().timeIntervalSince(startedAt) / minimumDuration, 1)
                await sink.report(max(floorFraction, paced), "Almost done…")
            }
        }
        await sink.report(1, "Scan complete")
        return all
    }
}

/// Space a file really takes on disk. The nominal size (`fileSize`) can be far
/// larger: Docker's sparse VM disk reports ~1 TB while using ~90 GB, and
/// online-only iCloud files report their full size while using nothing.
public func onDiskBytes(_ values: URLResourceValues) -> Int64 {
    Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
}

/// Counts each hard-linked file once (macOS, Xcode and simulators share
/// files this way; each link would otherwise add the same bytes again).
public final class HardLinkRegistry: @unchecked Sendable {
    private var seen = Set<String>()
    private let lock = NSLock()

    public init() {}

    /// True the first time a given file is seen; plain files (one link) are always new.
    public func isFirstSighting(_ url: URL, _ values: URLResourceValues) -> Bool {
        guard let links = values.linkCount, links > 1 else { return true }
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return true }
        let key = "\(info.st_dev):\(info.st_ino)"
        lock.lock(); defer { lock.unlock() }
        return seen.insert(key).inserted
    }

    public static let keys: Set<URLResourceKey> = [.linkCountKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
}

/// Device a path lives on (`st_dev`), used to stay on one disk like `du -x`.
public func deviceID(_ url: URL) -> dev_t? {
    var info = stat()
    return lstat(url.path, &info) == 0 ? info.st_dev : nil
}

public enum DirectoryWalker {
    public static func attributes(of url: URL, links: HardLinkRegistry? = nil) -> FileAttributes? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return nil }
        if isDir.boolValue {
            var size: Int64 = 0
            var modified: Date?
            walk(url, links: links) { attributes in
                size += attributes.size
                if let m = attributes.modified, modified == nil || m > modified! {
                    modified = m
                }
            }
            return FileAttributes(url: url, name: url.lastPathComponent, isDirectory: true, size: size, modified: modified)
        }
        let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey, .contentModificationDateKey])
        let bytes = values.map(onDiskBytes) ?? 0
        return FileAttributes(url: url, name: url.lastPathComponent, isDirectory: false, size: bytes, modified: values?.contentModificationDate)
    }

    @discardableResult
    /// Sums a tree without leaving its volume (like `du -x`), counting hard links once.
    public static func walk(_ root: URL, links shared: HardLinkRegistry? = nil, visit: (FileAttributes) -> Void) -> Int {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey,
            .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey, .contentModificationDateKey, .linkCountKey,
        ]
        let links = shared ?? HardLinkRegistry()
        let rootDevice = deviceID(root)
        var stack: [URL] = [root]
        var visited = 0
        while let dir = stack.popLast() {
            let contents: [URL]
            do {
                contents = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [URLResourceKey](keys), options: [])
            } catch {
                continue
            }
            for item in contents {
                let values: URLResourceValues
                do {
                    values = try item.resourceValues(forKeys: keys)
                } catch {
                    continue
                }
                if values.isSymbolicLink == true { continue }
                if values.isDirectory == true {
                    if let rootDevice, let device = deviceID(item), device != rootDevice { continue }
                    stack.append(item)
                } else if values.isRegularFile == true {
                    let attributes = FileAttributes(
                        url: item,
                        name: item.lastPathComponent,
                        isDirectory: false,
                        size: links.isFirstSighting(item, values) ? onDiskBytes(values) : 0,
                        modified: values.contentModificationDate
                    )
                    visit(attributes)
                    visited += 1
                }
            }
        }
        return visited
    }
}
