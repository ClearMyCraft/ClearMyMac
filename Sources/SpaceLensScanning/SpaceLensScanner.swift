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
        case .custom(let url): hasher.combine(2)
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
        maxConcurrency: Int = 8
    ) {
        self.largeFileBytes = largeFileBytes
        self.largeFolderBytes = largeFolderBytes
        self.maxDepth = maxDepth
        self.maxConcurrency = maxConcurrency
    }

    private static let volumeRootSkips: Set<String> = [
        "System", "Volumes", "dev", "opt", "home",
        ".Spotlight-V100", ".fseventsd", ".Trashes",
        ".DocumentRevisions-V100", ".PKInstallSandboxManager",
        ".PKInstallSandboxManagerSystemSoftware",
        // Special paths that resolve back to "/" — following them maps the disk twice.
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
        let progress = ScanProgress(expectedBytes: expectedBytes)
        // At "/" each top-level folder sets its own disk (the system volume and
        // the firmlinked Data volume differ); elsewhere the root's disk is the limit.
        let rootDevice = rootURL.path == "/" ? nil : deviceID(rootURL)
        let node = try await build(
            rootURL, depth: 0,
            isVolumeRoot: rootURL.path == "/",
            progress: progress, links: links, device: rootDevice, sink: sink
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

    private func build(
        _ dir: URL,
        depth: Int,
        isVolumeRoot: Bool,
        progress: ScanProgress,
        links: HardLinkRegistry,
        device: dev_t?,
        sink: ProgressSink
    ) async throws -> SpaceLensNode {
        try Task.checkCancellation()
        let displayName = dir.lastPathComponent.isEmpty ? "/" : dir.lastPathComponent
        if let snap = await progress.record(dirs: 1) {
            await sink.report(snap.fraction, "Mapping \(displayName)… · \(snap.stats)")
        }

        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey,
            .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey, .contentModificationDateKey, .linkCountKey,
        ]
        let entries = (try? fm.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [URLResourceKey](keys), options: []
        )) ?? []

        let node = SpaceLensNode(url: dir, name: displayName, isFolder: true)
        var ownModified = (try? dir.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate

        var folderEntries: [(url: URL, name: String)] = []
        var files: [(url: URL, name: String, bytes: Int64, modified: Date?)] = []
        var dirFileCount = 0
        var dirFileBytes: Int64 = 0

        for entry in entries {
            let name = entry.lastPathComponent
            if isVolumeRoot && Self.volumeRootSkips.contains(name) { continue }
            guard let values = try? entry.resourceValues(forKeys: keys) else { continue }
            if values.isSymbolicLink == true { continue }

            if values.isDirectory == true {
                // Stay on this disk: mounted simulators, disk images and network
                // shares inside the folder are other volumes.
                if let device, let other = deviceID(entry), other != device { continue }
                folderEntries.append((entry, name))
            } else if values.isRegularFile == true {
                // On-disk size, and each hard-linked file only once — so the map
                // can never add up to more than the disk actually holds.
                let bytes = links.isFirstSighting(entry, values) ? onDiskBytes(values) : 0
                dirFileCount += 1
                dirFileBytes += bytes
                node.addSize(bytes)
                ownModified = laterDate(ownModified, values.contentModificationDate)
                files.append((entry, name, bytes, values.contentModificationDate))
            }
        }

        if let snap = await progress.record(files: dirFileCount, bytes: dirFileBytes) {
            await sink.report(snap.fraction, "Mapping \(displayName)… · \(snap.stats)")
        }

        var folderChildren: [SpaceLensNode] = []
        if depth < maxDepth {
            // Rolling window: start the next folder as soon as any one finishes,
            // so a single huge folder doesn't hold up the rest.
            try Task.checkCancellation()
            let built = await withTaskGroup(of: SpaceLensNode?.self) { group in
                var pending = folderEntries[...]
                var out: [SpaceLensNode] = []
                func launch() {
                    guard let entry = pending.popFirst() else { return }
                    let childURL = entry.url
                    let childDevice = device ?? deviceID(childURL)
                    group.addTask {
                        try? await self.build(
                            childURL, depth: depth + 1,
                            isVolumeRoot: false,
                            progress: progress, links: links, device: childDevice, sink: sink
                        )
                    }
                }
                for _ in 0..<maxConcurrency { launch() }
                for await part in group {
                    if let part { out.append(part) }
                    if !Task.isCancelled { launch() }
                }
                return out
            }
            folderChildren.append(contentsOf: built)
        } else {
            for chunk in Self.chunk(folderEntries, maxConcurrency) {
                try Task.checkCancellation()
                let sized = await withTaskGroup(of: SpaceLensNode?.self) { group in
                    for entry in chunk {
                        let childURL = entry.url
                        group.addTask {
                            guard let attributes = DirectoryWalker.attributes(of: childURL, links: links) else { return nil }
                            let placeholder = SpaceLensNode(url: childURL, name: attributes.name, isFolder: true)
                            placeholder.addSize(attributes.size)
                            placeholder.setModified(attributes.modified)
                            return placeholder
                        }
                    }
                    var out: [SpaceLensNode] = []
                    for await part in group {
                        if let part { out.append(part) }
                    }
                    return out
                }
                // Size is added once, by `absorb` below (adding it here too
                // used to count every deep folder twice).
                for placeholder in sized {
                    ownModified = laterDate(ownModified, placeholder.modified)
                    folderChildren.append(placeholder)
                }
            }
        }

        for child in folderChildren {
            node.absorb(child: child)
        }
        node.setModified(ownModified)
        // List the biggest files one by one (and every large file, so the Large
        // Files view misses nothing); fold the long tail into a summary.
        files.sort { $0.bytes > $1.bytes }
        var listed: [SpaceLensNode] = []
        var looseCount = 0
        var looseBytes: Int64 = 0
        for (index, file) in files.enumerated() {
            if index < Self.listedFilesPerFolder || file.bytes >= largeFileBytes {
                let fileNode = SpaceLensNode(url: file.url, name: file.name, isFolder: false)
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

    private static func chunk<T>(_ items: [T], _ size: Int) -> [[T]] {
        guard size > 0 else { return [items] }
        return stride(from: 0, to: items.count, by: size).map {
            Array(items[$0..<Swift.min($0 + size, items.count)])
        }
    }
}

private actor ScanProgress {
    struct Snapshot {
        let fraction: Double
        let stats: String
    }

    private let expectedBytes: Int64?
    private let byteScale: Int64
    private var dirs = 0
    private var files = 0
    private var bytes: Int64 = 0
    private var lastReport = Date.distantPast
    private let minInterval: TimeInterval = 0.08

    init(expectedBytes: Int64?) {
        self.expectedBytes = expectedBytes
        self.byteScale = expectedBytes ?? 15_000_000_000
    }

    func record(dirs: Int = 0, files: Int = 0, bytes: Int64 = 0) -> Snapshot? {
        self.dirs += dirs
        self.files += files
        self.bytes += bytes

        let now = Date()
        guard now.timeIntervalSince(lastReport) >= minInterval else { return nil }
        lastReport = now

        let raw: Double
        if let expectedBytes {
            raw = Double(self.bytes) / Double(max(expectedBytes, 1))
        } else {
            raw = 1 - 1 / (1 + Double(self.bytes) / Double(byteScale))
        }
        let fraction = min(max(raw, 0), 0.97)
        return Snapshot(fraction: fraction, stats: Self.stats(dirs: self.dirs, files: self.files, bytes: self.bytes))
    }

    private static func stats(dirs: Int, files: Int, bytes: Int64) -> String {
        let number = NumberFormatter()
        number.numberStyle = .decimal
        let d = number.string(from: NSNumber(value: dirs)) ?? "\(dirs)"
        let f = number.string(from: NSNumber(value: files)) ?? "\(files)"
        let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        return "\(d) folders · \(f) files · \(size)"
    }
}
