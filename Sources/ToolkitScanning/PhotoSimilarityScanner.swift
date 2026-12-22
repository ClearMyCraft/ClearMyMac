import CoreGraphics
import Foundation
import ImageIO
import Photos
import ScanningCore

public struct SimilarPhotoMember: Identifiable, Hashable, Sendable {
    public let url: URL
    public let bytes: Int64
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let sharpnessScore: Double
    public let dHash: UInt64
    public let isBestShot: Bool
    public let photoKitAssetID: String?
    /// When the camera took the photo. `nil` when the file does not say; file dates change with every copy.
    public let takenAt: Date?
    public let isFavorite: Bool

    public init(
        url: URL,
        bytes: Int64,
        pixelWidth: Int,
        pixelHeight: Int,
        sharpnessScore: Double,
        dHash: UInt64,
        isBestShot: Bool,
        photoKitAssetID: String? = nil,
        takenAt: Date? = nil,
        isFavorite: Bool = false
    ) {
        self.url = url
        self.bytes = bytes
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.sharpnessScore = sharpnessScore
        self.dHash = dHash
        self.isBestShot = isBestShot
        self.photoKitAssetID = photoKitAssetID
        self.takenAt = takenAt
        self.isFavorite = isFavorite
    }

    public var id: String { photoKitAssetID ?? url.path }
    public var name: String { url.lastPathComponent }
    public var isFromPhotosLibrary: Bool { photoKitAssetID != nil }
}

public struct SimilarPhotoCluster: Identifiable, Hashable, Sendable {
    public let id: String
    public let members: [SimilarPhotoMember]

    public init(id: String = UUID().uuidString, members: [SimilarPhotoMember]) {
        self.id = id
        self.members = members
    }

    public var reclaimableBytes: Int64 {
        members.filter { !$0.isBestShot }.map(\.bytes).reduce(0, +)
    }

    /// Longest gap to the best shot for a photo to count as the same moment.
    public static let sameMomentSeconds: TimeInterval = 10

    /// Photos that may be selected before the person has looked at them: a direct match with the best shot,
    /// taken within seconds of it, and not a favorite. Looking alike is not enough.
    public var preselectedIDs: Set<String> {
        guard let best = members.first(where: { $0.isBestShot }), let bestTakenAt = best.takenAt else { return [] }
        let burst = members.filter { member in
            guard !member.isBestShot, !member.isFavorite, let takenAt = member.takenAt else { return false }
            return abs(takenAt.timeIntervalSince(bestTakenAt)) <= Self.sameMomentSeconds
                && PhotoSimilarityScanner.hammingDistance(member.dHash, best.dHash) <= PhotoSimilarityScanner.maxHammingDistance
        }
        return Set(burst.map(\.id))
    }
}

/// Zero-dependency 64-bit perceptual difference hash (`dHash`) + 2D Laplacian sharpness scorer
/// for finding visually similar burst or near-duplicate photos in ~/Pictures and user folders.
public struct PhotoSimilarityScanner: Sendable {
    public static let maxHammingDistance = 8
    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff"]

    public init() {}

    public static func hammingDistance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }

    /// The capture time from the photo's EXIF data.
    static func captureDate(ofImageAt url: URL) -> Date? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }

    /// Computes a 64-bit horizontal gradient difference hash from a 9×8 grayscale buffer,
    /// plus a 2D Laplacian variance sharpness score on a 64×64 thumbnail.
    public static func fingerprint(imageAt url: URL) -> (hash: UInt64, sharpness: Double, width: Int, height: Int)? {
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceShouldCache: false,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 96,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let origW = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let origH = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0

        guard let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else {
            return nil
        }
        guard let hash = computeDHash(from: thumb) else { return nil }
        let sharpness = computeLaplacianVariance(from: thumb)
        return (hash, sharpness, max(origW, thumb.width), max(origH, thumb.height))
    }

    public static func computeDHash(from cgImage: CGImage) -> UInt64? {
        let w = 9, h = 8
        var pixels = [UInt8](repeating: 0, count: w * h)
        let gray = CGColorSpaceCreateDeviceGray()
        let ok = pixels.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w,
                      space: gray,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }

        var hash: UInt64 = 0
        var bit = 0
        for row in 0..<h {
            let offset = row * w
            for col in 0..<(w - 1) {
                if pixels[offset + col] > pixels[offset + col + 1] {
                    hash |= (UInt64(1) << UInt64(bit))
                }
                bit += 1
            }
        }
        return hash
    }

    public static func computeLaplacianVariance(from cgImage: CGImage) -> Double {
        let w = 48, h = 48
        var pixels = [UInt8](repeating: 0, count: w * h)
        let gray = CGColorSpaceCreateDeviceGray()
        let ok = pixels.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w,
                      space: gray,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return 0 }

        var sum = 0.0
        var sumSq = 0.0
        var count = 0
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let c = Double(pixels[y * w + x])
                let lap = Double(pixels[(y - 1) * w + x])
                    + Double(pixels[(y + 1) * w + x])
                    + Double(pixels[y * w + (x - 1)])
                    + Double(pixels[y * w + (x + 1)])
                    - 4.0 * c
                sum += lap
                sumSq += lap * lap
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        let mean = sum / Double(count)
        return max(0, (sumSq / Double(count)) - (mean * mean))
    }

    public func scan(
        roots: [URL]? = nil,
        sink: ProgressSink,
        maxImages: Int = 1_200
    ) async -> [SimilarPhotoCluster] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let scanRoots = roots ?? [
            home.appendingPathComponent("Pictures", isDirectory: true),
            home.appendingPathComponent("Desktop", isDirectory: true),
            home.appendingPathComponent("Downloads", isDirectory: true),
        ]

        let candidateFiles = Self.collectImageFiles(roots: scanRoots, maxImages: maxImages)

        guard candidateFiles.count >= 2 else {
            await sink.report(1.0, "Photo similarity scan complete")
            return []
        }

        struct RawEntry {
            let url: URL
            let bytes: Int64
            let width: Int
            let height: Int
            let sharpness: Double
            let hash: UInt64
        }

        var rawEntries: [RawEntry] = []
        let total = candidateFiles.count
        for (index, item) in candidateFiles.enumerated() {
            if Task.isCancelled { break }
            if index % 20 == 0 {
                await sink.report(Double(index) / Double(total), "Analyzing \(item.url.lastPathComponent)…")
            }
            if let fp = Self.fingerprint(imageAt: item.url) {
                rawEntries.append(RawEntry(
                    url: item.url,
                    bytes: item.bytes,
                    width: fp.width,
                    height: fp.height,
                    sharpness: fp.sharpness,
                    hash: fp.hash
                ))
            }
        }

        // Greedy single-linkage clustering within maxHammingDistance
        var visited = [Bool](repeating: false, count: rawEntries.count)
        var clusters: [SimilarPhotoCluster] = []

        for i in rawEntries.indices where !visited[i] {
            var groupIndices = [i]
            visited[i] = true
            for j in (i + 1)..<rawEntries.count where !visited[j] {
                if Self.hammingDistance(rawEntries[i].hash, rawEntries[j].hash) <= Self.maxHammingDistance {
                    visited[j] = true
                    groupIndices.append(j)
                }
            }
            guard groupIndices.count >= 2 else { continue }

            // Best shot = highest resolution * sharpness score
            let sortedIndices = groupIndices.sorted { a, b in
                let pixelsA = Double(max(rawEntries[a].width * rawEntries[a].height, 1))
                let pixelsB = Double(max(rawEntries[b].width * rawEntries[b].height, 1))
                let scoreA = pixelsA * (1.0 + rawEntries[a].sharpness)
                let scoreB = pixelsB * (1.0 + rawEntries[b].sharpness)
                if abs(scoreA - scoreB) > 1e-3 { return scoreA > scoreB }
                return rawEntries[a].bytes > rawEntries[b].bytes
            }

            let bestIdx = sortedIndices[0]
            let members = sortedIndices.map { idx -> SimilarPhotoMember in
                let e = rawEntries[idx]
                return SimilarPhotoMember(
                    url: e.url,
                    bytes: e.bytes,
                    pixelWidth: e.width,
                    pixelHeight: e.height,
                    sharpnessScore: e.sharpness,
                    dHash: e.hash,
                    isBestShot: idx == bestIdx,
                    takenAt: Self.captureDate(ofImageAt: e.url)
                )
            }
            clusters.append(SimilarPhotoCluster(
                id: rawEntries[bestIdx].url.path,
                members: members
            ))
        }

        await sink.report(1.0, "Photo similarity scan complete")
        return clusters.sorted { $0.reclaimableBytes > $1.reclaimableBytes }
    }

    private static func collectImageFiles(roots: [URL], maxImages: Int) -> [(url: URL, bytes: Int64)] {
        var candidateFiles: [(url: URL, bytes: Int64)] = []
        let fm = FileManager.default
        for root in roots {
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .isPackageKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            while let next = enumerator.nextObject() as? URL {
                if candidateFiles.count >= maxImages { break }
                guard imageExtensions.contains(next.pathExtension.lowercased()) else { continue }
                guard let vals = try? next.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                      vals.isRegularFile == true,
                      let size = vals.fileSize,
                      size >= 256 else { continue }
                candidateFiles.append((next, Int64(size)))
            }
        }
        return candidateFiles
    }

    // MARK: - Opt-In Apple Photos Library (PhotoKit) Scanner

    public func scanApplePhotosLibrary(
        sink: ProgressSink,
        maxAssets: Int = 800
    ) async -> [SimilarPhotoCluster] {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            return []
        }

        let fetchOpts = PHFetchOptions()
        fetchOpts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOpts.fetchLimit = maxAssets
        let assetsResult = PHAsset.fetchAssets(with: .image, options: fetchOpts)
        guard assetsResult.count >= 2 else { return [] }

        struct PhotoKitEntry {
            let localID: String
            let filename: String
            let takenAt: Date?
            let isFavorite: Bool
            let bytes: Int64
            let width: Int
            let height: Int
            let sharpness: Double
            let hash: UInt64
        }

        let manager = PHImageManager.default()
        let reqOpts = PHImageRequestOptions()
        reqOpts.isSynchronous = true
        reqOpts.deliveryMode = .fastFormat
        reqOpts.resizeMode = .fast
        reqOpts.isNetworkAccessAllowed = false

        var rawEntries: [PhotoKitEntry] = []
        let total = assetsResult.count

        for idx in 0..<total {
            if Task.isCancelled { break }
            let asset = assetsResult.object(at: idx)
            if idx % 25 == 0 {
                await sink.report(Double(idx) / Double(total), "Analyzing Apple Photos Library (\(idx + 1)/\(total))…")
            }

            let resources = PHAssetResource.assetResources(for: asset)
            let primaryRes = resources.first
            let filename = primaryRes?.originalFilename ?? "Photo_\(idx + 1).HEIC"
            let byteSize = (primaryRes?.value(forKey: "fileSize") as? Int64)
                ?? Int64(max(asset.pixelWidth * asset.pixelHeight / 3, 250_000))

            var cgThumb: CGImage?
            manager.requestImageDataAndOrientation(for: asset, options: reqOpts) { data, _, _, _ in
                guard let data,
                      let src = CGImageSourceCreateWithData(data as CFData, nil) else { return }
                let opts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 96,
                    kCGImageSourceCreateThumbnailWithTransform: true
                ]
                cgThumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
            }

            guard let thumb = cgThumb,
                  let dHash = Self.computeDHash(from: thumb) else { continue }
            let sharpness = Self.computeLaplacianVariance(from: thumb)

            rawEntries.append(PhotoKitEntry(
                localID: asset.localIdentifier,
                filename: filename,
                takenAt: asset.creationDate,
                isFavorite: asset.isFavorite,
                bytes: byteSize,
                width: asset.pixelWidth,
                height: asset.pixelHeight,
                sharpness: sharpness,
                hash: dHash
            ))
        }

        var visited = [Bool](repeating: false, count: rawEntries.count)
        var clusters: [SimilarPhotoCluster] = []

        for i in rawEntries.indices where !visited[i] {
            var group = [i]
            visited[i] = true
            for j in (i + 1)..<rawEntries.count where !visited[j] {
                if Self.hammingDistance(rawEntries[i].hash, rawEntries[j].hash) <= Self.maxHammingDistance {
                    visited[j] = true
                    group.append(j)
                }
            }
            guard group.count >= 2 else { continue }

            let sorted = group.sorted { a, b in
                let scoreA = Double(max(rawEntries[a].width * rawEntries[a].height, 1)) * (1.0 + rawEntries[a].sharpness)
                let scoreB = Double(max(rawEntries[b].width * rawEntries[b].height, 1)) * (1.0 + rawEntries[b].sharpness)
                return scoreA > scoreB
            }
            let best = sorted[0]
            let members = sorted.map { idx -> SimilarPhotoMember in
                let item = rawEntries[idx]
                let pseudoURL = URL(fileURLWithPath: "/PhotosLibrary/\(item.filename)")
                return SimilarPhotoMember(
                    url: pseudoURL,
                    bytes: item.bytes,
                    pixelWidth: item.width,
                    pixelHeight: item.height,
                    sharpnessScore: item.sharpness,
                    dHash: item.hash,
                    isBestShot: idx == best,
                    photoKitAssetID: item.localID,
                    takenAt: item.takenAt,
                    isFavorite: item.isFavorite
                )
            }
            clusters.append(SimilarPhotoCluster(id: "photokit:\(rawEntries[best].localID)", members: members))
        }

        await sink.report(1.0, "Apple Photos Library scan complete")
        return clusters.sorted { $0.reclaimableBytes > $1.reclaimableBytes }
    }

    public static func deletePhotoKitAssets(localIdentifiers: [String]) async throws -> Int {
        guard !localIdentifiers.isEmpty else { return 0 }
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: localIdentifiers, options: nil)
        guard fetched.count > 0 else { return 0 }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(fetched)
        }
        return fetched.count
    }
}
