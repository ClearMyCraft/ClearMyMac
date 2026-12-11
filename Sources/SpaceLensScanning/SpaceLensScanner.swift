import Darwin
import Foundation
import ScanningCore

public enum SpaceLensRootKind: Sendable {
    case home
    case volume
    case custom(URL)
}

extension SpaceLensRootKind: Hashable {
    public static func == (lhs: SpaceLensRootKind, rhs: SpaceLensRootKind) -> Bool {
        switch (lhs, rhs) {
        case (.home, .home), (.volume, .volume):
            return true
        case (.custom(let a), .custom(let b)):
            return a.standardizedFileURL == b.standardizedFileURL
        default:
            return false
        }
    }

    public func hash(into hasher: inout Hasher) {
        switch self {
        case .home: hasher.combine(0)
        case .volume: hasher.combine(1)
        case .custom(let url):
            hasher.combine(2)
            hasher.combine(url.standardizedFileURL)
        }
    }
}

public struct SpaceLensScanner: Sendable {
    public let largeFileBytes: Int64
    public let largeFolderBytes: Int64
    public let maxDepth: Int
    public let maxConcurrency: Int

    public init(
        largeFileBytes: Int64 = 100_000_000,
        largeFolderBytes: Int64 = 500_000_000,
        maxDepth: Int = 12,
        maxConcurrency: Int = 10
    ) {
        self.largeFileBytes = largeFileBytes
        self.largeFolderBytes = largeFolderBytes
        self.maxDepth = maxDepth
        self.maxConcurrency = max(1, maxConcurrency)
    }

    private static let volumeRootSkips: Set<String> = [
        "System", "Volumes", "dev", "opt", "home",
        ".Spotlight-V100", ".fseventsd", ".Trashes",
        ".DocumentRevisions-V100", ".PKInstallSandboxManager",
        ".PKInstallSandboxManagerSystemSoftware",
        ".nofollow", ".resolve", ".vol",
    ]

    public func url(for kind: SpaceLensRootKind) -> URL {
        switch kind {
        case .home: return FileManager.default.homeDirectoryForCurrentUser
        case .volume: return URL(fileURLWithPath: "/")
        case .custom(let url): return url
        }
    }

    public func scan(root kind: SpaceLensRootKind, sink: ProgressSink) async throws -> SpaceLensNode {
        let rootURL = url(for: kind)
        let links = HardLinkRegistry()
        let expectedBytes: Int64? = kind == .volume ? Self.volumeUsedBytes() : nil
        let progress = FastScanProgress(expectedBytes: expectedBytes)
        let rootDev: Int32? = rootURL.path == "/" ? nil : deviceID(rootURL).map { Int32($0) }
        let node = try await buildAsync(
            rootURL,
            depth: 0,
            isVolumeRoot: rootURL.path == "/",
            progress: progress,
            links: links,
            device: rootDev,
            sink: sink
        )
        await sink.report(1, "Mapping complete")
        return node
    }

    private static func volumeUsedBytes() -> Int64? {
        let values = try? URL(fileURLWithPath: "/").resourceValues(
            forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]
        )
        guard let total = values?.volumeTotalCapacity, let available = values?.volumeAvailableCapacity else {
            return nil
        }
        return max(Int64(total) - Int64(available), 1_000_000_000)
    }

    /// Parallelized across top-level folders (depth < 2), switching to zero-overhead
    /// synchronous kernel-batch traversal at depth >= 2 so millions of files never spawn nested Tasks.
    private func buildAsync(
        _ dir: URL,
        depth: Int,
        isVolumeRoot: Bool,
        progress: FastScanProgress,
        links: HardLinkRegistry,
        device: Int32?,
        sink: ProgressSink
    ) async throws -> SpaceLensNode {
        try Task.checkCancellation()
        let dirPath = dir.path
        let displayName = dir.lastPathComponent.isEmpty ? "/" : dir.lastPathComponent
        let entries = DirectoryWalker.readDirectory(atPath: dirPath) ?? []

        let node = SpaceLensNode(url: dir, name: displayName, isFolder: true)
        var st = stat()
        var ownModified: Date? = lstat(dirPath, &st) == 0 ? Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)) : nil

        var folderEntries: [(url: URL, dev: Int32)] = []
        var files: [(url: URL, name: String, bytes: Int64, modified: Date?)] = []
        var dirFileCount = 0
        var dirFileBytes: Int64 = 0

        for entry in entries {
            if isVolumeRoot && Self.volumeRootSkips.contains(entry.name) { continue }
            switch entry.kind {
            case .symlink, .other:
                continue
            case .directory:
                if let device, entry.dev != device { continue }
                folderEntries.append((dir.appendingPathComponent(entry.name, isDirectory: true), entry.dev))
            case .regularFile:
                let first = entry.linkCount > 1 ? links.isFirstSighting(dev: entry.dev, ino: entry.ino) : true
                let bytes = first ? entry.onDiskBytes : 0
                let mod = entry.modified
                dirFileCount += 1
                dirFileBytes += bytes
                node.addSize(bytes)
                ownModified = laterDate(ownModified, mod)
                files.append((dir.appendingPathComponent(entry.name, isDirectory: false), entry.name, bytes, mod))
            }
        }

        if let snap = progress.record(dirs: 1, files: dirFileCount, bytes: dirFileBytes) {
            await sink.report(snap.fraction, "Mapping \(displayName)… · \(snap.stats)")
        }

        var folderChildren: [SpaceLensNode] = []
        if !folderEntries.isEmpty {
            try Task.checkCancellation()
            let totalFolders = folderEntries.count
            let built = try await withThrowingTaskGroup(of: SpaceLensNode?.self) { group in
                var cursor = 0
                func enqueueNext() {
                    guard cursor < totalFolders else { return }
                    let item = folderEntries[cursor]
                    cursor += 1
                    let childDevice = device ?? item.dev
                    group.addTask {
                        try Task.checkCancellation()
                        if depth + 1 < 2 {
                            return try await self.buildAsync(
                                item.url,
                                depth: depth + 1,
                                isVolumeRoot: false,
                                progress: progress,
                                links: links,
                                device: childDevice,
                                sink: sink
                            )
                        } else {
                            return try await self.buildSubtreeSyncWithProgress(
                                item.url,
                                depth: depth + 1,
                                progress: progress,
                                links: links,
                                device: childDevice,
                                sink: sink
                            )
                        }
                    }
                }

                for _ in 0..<min(maxConcurrency, totalFolders) { enqueueNext() }

                var out: [SpaceLensNode] = []
                out.reserveCapacity(totalFolders)
                while let maybeChild = try await group.next() {
                    if let child = maybeChild { out.append(child) }
                    if !Task.isCancelled { enqueueNext() }
                }
                return out
            }
            folderChildren = built
        }

        return finalize(node: node, ownModified: ownModified, folderChildren: folderChildren, files: &files)
    }

    private func buildSubtreeSyncWithProgress(
        _ dir: URL,
        depth: Int,
        progress: FastScanProgress,
        links: HardLinkRegistry,
        device: Int32,
        sink: ProgressSink
    ) async throws -> SpaceLensNode {
        let node = try buildSync(dir, depth: depth, progress: progress, links: links, device: device)
        if let snap = progress.latestSnapshotIfDue() {
            await sink.report(snap.fraction, "Mapping \(node.name)… · \(snap.stats)")
        }
        return node
    }

    private func buildSync(
        _ dir: URL,
        depth: Int,
        progress: FastScanProgress,
        links: HardLinkRegistry,
        device: Int32
    ) throws -> SpaceLensNode {
        try Task.checkCancellation()
        let dirPath = dir.path
        let displayName = dir.lastPathComponent.isEmpty ? "/" : dir.lastPathComponent
        let entries = DirectoryWalker.readDirectory(atPath: dirPath) ?? []

        let node = SpaceLensNode(url: dir, name: displayName, isFolder: true)
        var ownModified: Date? = nil
        var folderChildren: [SpaceLensNode] = []
        var files: [(url: URL, name: String, bytes: Int64, modified: Date?)] = []
        var dirFileCount = 0
        var dirFileBytes: Int64 = 0

        let prefix = dirPath.hasSuffix("/") ? dirPath : dirPath + "/"

        for entry in entries {
            switch entry.kind {
            case .symlink, .other:
                continue
            case .directory:
                guard entry.dev == device else { continue }
                let childURL = URL(fileURLWithPath: prefix + entry.name, isDirectory: true)
                if depth < maxDepth {
                    let childNode = try buildSync(childURL, depth: depth + 1, progress: progress, links: links, device: device)
                    folderChildren.append(childNode)
                } else if let attrs = DirectoryWalker.attributes(of: childURL, links: links) {
                    let placeholder = SpaceLensNode(url: childURL, name: entry.name, isFolder: true)
                    placeholder.addSize(attrs.size)
                    placeholder.setModified(attrs.modified)
                    placeholder.applyTags(largeFileBytes: largeFileBytes, largeFolderBytes: largeFolderBytes)
                    folderChildren.append(placeholder)
                }
            case .regularFile:
                let first = entry.linkCount > 1 ? links.isFirstSighting(dev: entry.dev, ino: entry.ino) : true
                let bytes = first ? entry.onDiskBytes : 0
                let mod = entry.modified
                dirFileCount += 1
                dirFileBytes += bytes
                node.addSize(bytes)
                ownModified = laterDate(ownModified, mod)
                if files.count < Self.listedFilesPerFolder * 2 || bytes >= largeFileBytes {
                    files.append((URL(fileURLWithPath: prefix + entry.name, isDirectory: false), entry.name, bytes, mod))
                } else {
                    files.append((dir, entry.name, bytes, mod))
                }
            }
        }

        progress.accumulateOnly(dirs: 1, files: dirFileCount, bytes: dirFileBytes)
        return finalize(node: node, ownModified: ownModified, folderChildren: folderChildren, files: &files)
    }

    private func finalize(
        node: SpaceLensNode,
        ownModified: Date?,
        folderChildren: [SpaceLensNode],
        files: inout [(url: URL, name: String, bytes: Int64, modified: Date?)]
    ) -> SpaceLensNode {
        var latest = ownModified
        for child in folderChildren {
            node.absorb(child: child)
            latest = laterDate(latest, child.modified)
        }
        node.setModified(latest)

        files.sort { $0.bytes > $1.bytes }
        var listed: [SpaceLensNode] = []
        var looseCount = 0
        var looseBytes: Int64 = 0
        let parentPath = node.url.path
        let prefix = parentPath.hasSuffix("/") ? parentPath : parentPath + "/"

        for (index, file) in files.enumerated() {
            if index < Self.listedFilesPerFolder || file.bytes >= largeFileBytes {
                let resolvedURL = file.url == node.url ? URL(fileURLWithPath: prefix + file.name, isDirectory: false) : file.url
                let fileNode = SpaceLensNode(url: resolvedURL, name: file.name, isFolder: false)
                fileNode.addSize(file.bytes)
                fileNode.setModified(file.modified)
                fileNode.applyTags(largeFileBytes: largeFileBytes, largeFolderBytes: largeFolderBytes)
                listed.append(fileNode)
            } else {
                looseCount += 1
                looseBytes += file.bytes
            }
        }
        node.setLooseFiles(count: looseCount, bytes: looseBytes)
        node.seal(children: (folderChildren + listed).sorted { $0.size > $1.size })
        node.applyTags(largeFileBytes: largeFileBytes, largeFolderBytes: largeFolderBytes)
        return node
    }

    static let listedFilesPerFolder = 150
}

private final class FastScanProgress: @unchecked Sendable {
    struct Snapshot: Sendable {
        let fraction: Double
        let stats: String
    }

    private let expectedBytes: Int64?
    private let byteScale: Int64
    private var lock = os_unfair_lock_s()
    private var dirs = 0
    private var files = 0
    private var bytes: Int64 = 0
    private var lastReportNs: UInt64 = 0
    private let minIntervalNs: UInt64 = 75_000_000 // 75 ms

    init(expectedBytes: Int64?) {
        self.expectedBytes = expectedBytes
        self.byteScale = expectedBytes ?? 15_000_000_000
    }

    func accumulateOnly(dirs d: Int, files f: Int, bytes b: Int64) {
        os_unfair_lock_lock(&lock)
        dirs += d
        files += f
        bytes += b
        os_unfair_lock_unlock(&lock)
    }

    func record(dirs d: Int = 0, files f: Int = 0, bytes b: Int64 = 0) -> Snapshot? {
        accumulateOnly(dirs: d, files: f, bytes: b)
        return latestSnapshotIfDue()
    }

    func latestSnapshotIfDue() -> Snapshot? {
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        os_unfair_lock_lock(&lock)
        guard now &- lastReportNs >= minIntervalNs else {
            os_unfair_lock_unlock(&lock)
            return nil
        }
        lastReportNs = now
        let curDirs = dirs
        let curFiles = files
        let curBytes = bytes
        os_unfair_lock_unlock(&lock)

        let raw: Double
        if let expectedBytes {
            raw = Double(curBytes) / Double(max(expectedBytes, 1))
        } else {
            raw = 1 - 1 / (1 + Double(curBytes) / Double(byteScale))
        }
        let fraction = min(max(raw, 0), 0.97)
        let size = ByteCountFormatter.string(fromByteCount: curBytes, countStyle: .file)
        return Snapshot(fraction: fraction, stats: "\(curDirs) folders · \(curFiles) files · \(size)")
    }
}
