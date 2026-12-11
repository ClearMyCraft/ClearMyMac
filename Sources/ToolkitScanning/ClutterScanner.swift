import CryptoKit
import Darwin
import Foundation
import ScanningCore

public struct ClutterFile: Identifiable, Hashable, Sendable {
    public let url: URL
    public let name: String
    public let bytes: Int64
    public let modified: Date?

    public init(url: URL, name: String, bytes: Int64, modified: Date?) {
        self.url = url
        self.name = name
        self.bytes = bytes
        self.modified = modified
    }

    public var id: String { url.path }
    public var ageDays: Int? {
        modified.map { Int(Date().timeIntervalSince($0) / 86400) }
    }
}

public struct DuplicateGroup: Identifiable, Hashable, Sendable {
    public let files: [ClutterFile]
    public let contentHash: String

    public init(files: [ClutterFile], contentHash: String) {
        self.files = files
        self.contentHash = contentHash
    }

    public var id: String { contentHash }
    public var fileBytes: Int64 { files.first?.bytes ?? 0 }
    public var wastedBytes: Int64 { fileBytes * Int64(files.count - 1) }
    public func keep(_ file: ClutterFile) -> [ClutterFile] {
        files.filter { $0.id != file.id }
    }
}

public struct ClutterScanResults: Sendable {
    public let largeFiles: [ClutterFile]
    public let oldFiles: [ClutterFile]
    public let duplicates: [DuplicateGroup]

    public init(largeFiles: [ClutterFile], oldFiles: [ClutterFile], duplicates: [DuplicateGroup]) {
        self.largeFiles = largeFiles
        self.oldFiles = oldFiles
        self.duplicates = duplicates
    }

    public var totalBytes: Int64 {
        max(largeFiles.map(\.bytes).reduce(0, +), oldFiles.map(\.bytes).reduce(0, +))
            + duplicates.map(\.wastedBytes).reduce(0, +)
    }
}

public struct ClutterScanner: Sendable {
    public let largeFileBytes: Int64
    public let oldFileAgeDays: Int
    public let duplicateMinBytes: Int64
    public let hashBudgetBytes: Int64
    public let maxFilesPerFileList: Int

    public init(
        largeFileBytes: Int64 = 100_000_000,
        oldFileAgeDays: Int = 365,
        duplicateMinBytes: Int64 = 1_000_000,
        hashBudgetBytes: Int64 = 2_000_000_000,
        maxFilesPerFileList: Int = 400
    ) {
        self.largeFileBytes = largeFileBytes
        self.oldFileAgeDays = oldFileAgeDays
        self.duplicateMinBytes = duplicateMinBytes
        self.hashBudgetBytes = hashBudgetBytes
        self.maxFilesPerFileList = maxFilesPerFileList
    }

    static let searchRoots = [
        "~/Downloads",
        "~/Documents",
        "~/Desktop",
        "~/Movies",
        "~/Music",
        "~/Pictures",
    ]

    public func scan(sink: ProgressSink) async -> ClutterScanResults {
        let roots = Self.searchRoots
        let cutoff = Date().addingTimeInterval(-Double(oldFileAgeDays) * 86400)
        let links = HardLinkRegistry()
        let minDuplicate = duplicateMinBytes

        await sink.report(0.05, "Scanning user folders…")

        // Walk all 6 roots concurrently via getattrlistbulk
        let candidates = await withTaskGroup(of: (String, [ClutterFile]).self) { group in
            for rawRoot in roots {
                let root = URL(fileURLWithPath: NSString(string: rawRoot).expandingTildeInPath)
                group.addTask {
                    var found: [ClutterFile] = []
                    DirectoryWalker.walk(root, links: links) { attributes in
                        let isOld = attributes.modified.map { $0 < cutoff } ?? false
                        guard !attributes.isDirectory,
                              attributes.size >= minDuplicate || isOld else { return }
                        found.append(ClutterFile(
                            url: attributes.url,
                            name: attributes.name,
                            bytes: attributes.size,
                            modified: attributes.modified
                        ))
                    }
                    return (root.lastPathComponent, found)
                }
            }

            var all: [ClutterFile] = []
            var finished = 0
            for await (folderName, batch) in group {
                finished += 1
                all.append(contentsOf: batch)
                await sink.report(Double(finished) / Double(roots.count + 2), "Scanned \(folderName)…")
            }
            return all
        }

        if Task.isCancelled {
            return ClutterScanResults(largeFiles: [], oldFiles: [], duplicates: [])
        }

        let duplicatesBase = Double(roots.count) / Double(roots.count + 2)
        let duplicatesSpan = 1.0 / Double(roots.count + 2)
        let duplicates = await findDuplicates(
            in: candidates,
            sink: ProgressSink(minInterval: 0) { fraction, text in
                await sink.report(duplicatesBase + fraction * duplicatesSpan, text)
            }
        )

        await sink.report(0.95, "Sorting results…")
        let large = Array(candidates
            .filter { $0.bytes >= largeFileBytes }
            .sorted { $0.bytes > $1.bytes }
            .prefix(maxFilesPerFileList))
        let old = Array(candidates
            .filter { file in
                guard let modified = file.modified else { return false }
                return modified < cutoff
            }
            .sorted { $0.bytes > $1.bytes }
            .prefix(maxFilesPerFileList))

        await sink.report(1, "Scan complete")
        return ClutterScanResults(largeFiles: large, oldFiles: old, duplicates: duplicates)
    }

    func findDuplicates(in files: [ClutterFile], sink: ProgressSink) async -> [DuplicateGroup] {
        // Stage 1: Group by exact byte size
        var groupsBySize: [Int64: [ClutterFile]] = [:]
        for file in files where file.bytes >= duplicateMinBytes {
            groupsBySize[file.bytes, default: []].append(file)
        }

        // Stage 2: Fast 32 KB edge fingerprint (first 16 KB + last 16 KB) eliminates non-identical same-size files in microseconds
        var edgeBuckets: [String: [ClutterFile]] = [:]
        for (size, sameSizeFiles) in groupsBySize where sameSizeFiles.count > 1 {
            if Task.isCancelled { return [] }
            for file in sameSizeFiles {
                guard let edge = Self.edgeFingerprint(of: file.url, fileBytes: size) else { continue }
                edgeBuckets["\(size):\(edge)", default: []].append(file)
            }
        }

        let candidateFiles = edgeBuckets.values
            .filter { $0.count > 1 }
            .flatMap { $0 }
            .sorted { $0.bytes > $1.bytes }

        guard !candidateFiles.isEmpty else { return [] }
        let totalCandidateBytes = max(candidateFiles.map(\.bytes).reduce(0, +), 1)

        // Stage 3: Full SHA-256 verification only on files matching both exact size and 32 KB edge fingerprint
        var hashedGroups: [(ClutterFile, String)] = []
        var hashed: Int64 = 0

        for file in candidateFiles {
            if Task.isCancelled || hashed >= hashBudgetBytes { break }
            let fraction = Double(hashed) / Double(totalCandidateBytes)
            await sink.report(fraction, "Verifying \(file.name)…")
            guard let digest = Self.contentHash(of: file.url) else { continue }
            hashed += file.bytes
            hashedGroups.append((file, digest))
        }

        var byHash: [String: [ClutterFile]] = [:]
        for (file, hash) in hashedGroups {
            byHash[hash, default: []].append(file)
        }
        return byHash
            .filter { $0.value.count > 1 }
            .map { DuplicateGroup(files: $0.value.sorted { $0.url.path < $1.url.path }, contentHash: $0.key) }
            .sorted { $0.wastedBytes > $1.wastedBytes }
    }

    private static func edgeFingerprint(of url: URL, fileBytes: Int64) -> UInt64? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        let sampleSize = 16 * 1024
        var buf = [UInt8](repeating: 0, count: sampleSize)
        let n1 = buf.withUnsafeMutableBytes { raw in
            pread(fd, raw.baseAddress, sampleSize, 0)
        }
        guard n1 > 0 else { return nil }

        // FNV-1a 64-bit over head + tail sample
        var hash: UInt64 = 14_695_981_039_346_656_037
        for i in 0..<n1 {
            hash ^= UInt64(buf[i])
            hash &*= 1_099_511_628_211
        }
        if fileBytes > Int64(sampleSize) {
            let tailOffset = off_t(max(0, fileBytes - Int64(sampleSize)))
            let n2 = buf.withUnsafeMutableBytes { raw in
                pread(fd, raw.baseAddress, sampleSize, tailOffset)
            }
            if n2 > 0 {
                for i in 0..<n2 {
                    hash ^= UInt64(buf[i])
                    hash &*= 1_099_511_628_211
                }
            }
        }
        return hash
    }

    static func contentHash(of url: URL) -> String? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var hasher = SHA256()
        let chunkSize = 1 << 20
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        while !Task.isCancelled {
            let n = buffer.withUnsafeMutableBytes { raw in
                read(fd, raw.baseAddress, chunkSize)
            }
            if n < 0 { return nil }
            if n == 0 { break }
            buffer.withUnsafeBytes { raw in
                hasher.update(bufferPointer: UnsafeRawBufferPointer(start: raw.baseAddress, count: n))
            }
        }
        if Task.isCancelled { return nil }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
