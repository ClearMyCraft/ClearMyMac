import Foundation
import CryptoKit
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
        var candidates: [ClutterFile] = []
        let roots = Self.searchRoots
        let steps = roots.count + 2
        let cutoff = Date().addingTimeInterval(-Double(oldFileAgeDays) * 86400)

        for (index, rawRoot) in roots.enumerated() {
            let root = URL(fileURLWithPath: NSString(string: rawRoot).expandingTildeInPath)
            await sink.report(Double(index) / Double(steps), "Scanning \(root.lastPathComponent)…")
            DirectoryWalker.walk(root) { attributes in
                let isOld = attributes.modified.map { $0 < cutoff } ?? false
                guard attributes.isDirectory == false,
                      attributes.size >= 1_000_000 || isOld else { return }
                candidates.append(ClutterFile(
                    url: attributes.url,
                    name: attributes.name,
                    bytes: attributes.size,
                    modified: attributes.modified
                ))
            }
        }

        let duplicatesBase = Double(steps - 2) / Double(steps)
        let duplicatesSpan = Double(steps - 1) / Double(steps) - duplicatesBase
        let duplicates = await findDuplicates(
            in: candidates,
            sink: ProgressSink { fraction, text in
                await sink.report(duplicatesBase + fraction * duplicatesSpan, text)
            }
        )

        await sink.report(Double(steps - 1) / Double(steps), "Sorting results…")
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
        var groupsBySize: [Int64: [ClutterFile]] = [:]
        for file in files where file.bytes >= duplicateMinBytes {
            groupsBySize[file.bytes, default: []].append(file)
        }

        var hashedGroups: [(ClutterFile, String)] = []
        var hashed = 0
        let candidateFiles = groupsBySize.values
            .filter { $0.count > 1 }
            .flatMap { $0 }
            .sorted { $0.bytes > $1.bytes }
        let totalCandidateBytes = max(candidateFiles.map(\.bytes).reduce(0, +), 1)

        for file in candidateFiles {
            guard hashed < hashBudgetBytes else { break }
            let fraction = Double(hashed) / Double(totalCandidateBytes)
            await sink.report(fraction, "Hashing \(file.name)…")
            guard let digest = Self.contentHash(of: file.url) else { continue }
            hashed += Int(file.bytes)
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

    static func contentHash(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try? handle.read(upToCount: 1 << 20)
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
