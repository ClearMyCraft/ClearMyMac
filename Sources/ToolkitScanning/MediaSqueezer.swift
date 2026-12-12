import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import ScanningCore
import CleaningCore

public enum SqueezableMediaKind: String, Sendable, Codable, Hashable {
    case image = "Unoptimized Image"
    case video = "High-Bitrate Video (HEVC)"
}

public struct SqueezableMediaItem: Identifiable, Sendable, Hashable {
    public let id: String
    public let url: URL
    public let kind: SqueezableMediaKind
    public let originalBytes: Int64
    public let estimatedSavedBytes: Int64
    public let dimensionsDescription: String

    public init(
        url: URL,
        kind: SqueezableMediaKind,
        originalBytes: Int64,
        estimatedSavedBytes: Int64,
        dimensionsDescription: String
    ) {
        self.id = url.path
        self.url = url
        self.kind = kind
        self.originalBytes = originalBytes
        self.estimatedSavedBytes = estimatedSavedBytes
        self.dimensionsDescription = dimensionsDescription
    }

    public var name: String { url.lastPathComponent }

    public var safetyReason: String {
        switch kind {
        case .image:
            return "Compresses image on-device via Apple ImageIO and moves the untouched original to macOS Trash first for 1-click restore."
        case .video:
            return "Transcodes high-bitrate video on-device to hardware HEVC and moves the original to macOS Trash first."
        }
    }
}

public struct MediaSqueezeOutcome: Sendable {
    public let url: URL
    public let trashedOriginalURL: URL?
    public let originalBytes: Int64
    public let compressedBytes: Int64
    public var savedBytes: Int64 { max(0, originalBytes - compressedBytes) }
}

/// 100% offline image and video compressor with macOS Trash backup of untouched originals.
public struct MediaSqueezer: Sendable {
    public var minimumImageBytes: Int64
    public var minimumVideoBytes: Int64

    public init(
        minimumImageBytes: Int64 = 2_500_000,
        minimumVideoBytes: Int64 = 25_000_000
    ) {
        self.minimumImageBytes = minimumImageBytes
        self.minimumVideoBytes = minimumVideoBytes
    }

    public static func defaultSearchFolders(
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [URL] {
        ["Pictures", "Movies", "Downloads", "Desktop"].map {
            home.appendingPathComponent($0, isDirectory: true)
        }
    }

    public func scan(
        folders: [URL] = Self.defaultSearchFolders(),
        maxItems: Int = 250,
        sink: ProgressSink? = nil
    ) async -> [SqueezableMediaItem] {
        await sink?.report(0.10, "Scanning local media folders for squeezable images & videos…")
        let candidates = Self.collectCandidates(
            in: folders,
            minImageBytes: minimumImageBytes,
            minVideoBytes: minimumVideoBytes,
            maxItems: maxItems
        )
        await sink?.report(1.0, "Media scan complete")
        return candidates.sorted { $0.estimatedSavedBytes > $1.estimatedSavedBytes }
    }

    private static func collectCandidates(
        in folders: [URL],
        minImageBytes: Int64,
        minVideoBytes: Int64,
        maxItems: Int
    ) -> [SqueezableMediaItem] {
        let fm = FileManager.default
        let imageExts: Set<String> = ["png", "tiff", "tif", "bmp", "jpg", "jpeg"]
        let videoExts: Set<String> = ["mov", "mp4", "m4v"]
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]

        var items: [SqueezableMediaItem] = []
        var seen = Set<String>()

        for root in folders {
            guard fm.fileExists(atPath: root.path),
                  let enumerator = fm.enumerator(
                    at: root,
                    includingPropertiesForKeys: keys,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                  ) else { continue }

            while let next = enumerator.nextObject() as? URL {
                if items.count >= maxItems { break }
                if next.lastPathComponent.contains(".photoslibrary") {
                    enumerator.skipDescendants()
                    continue
                }
                guard let vals = try? next.resourceValues(forKeys: Set(keys)),
                      vals.isRegularFile == true,
                      vals.isSymbolicLink != true,
                      let size = vals.fileSize.map(Int64.init) else { continue }

                let ext = next.pathExtension.lowercased()
                let canonical = next.standardizedFileURL.path
                if imageExts.contains(ext), size >= minImageBytes {
                    guard seen.insert(canonical).inserted else { continue }
                    let ratio: Double = (ext == "bmp" || ext == "tiff" || ext == "tif") ? 0.65 : (ext == "png" ? 0.45 : 0.35)
                    let dims = imageDimensionsLabel(at: next) ?? ext.uppercased()
                    items.append(
                        SqueezableMediaItem(
                            url: next,
                            kind: .image,
                            originalBytes: size,
                            estimatedSavedBytes: Int64(Double(size) * ratio),
                            dimensionsDescription: dims
                        )
                    )
                } else if videoExts.contains(ext), size >= minVideoBytes {
                    guard seen.insert(canonical).inserted else { continue }
                    items.append(
                        SqueezableMediaItem(
                            url: next,
                            kind: .video,
                            originalBytes: size,
                            estimatedSavedBytes: Int64(Double(size) * 0.48),
                            dimensionsDescription: "\(ext.uppercased()) → HEVC"
                        )
                    )
                }
            }
        }
        return items
    }

    private static func imageDimensionsLabel(at url: URL) -> String? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return "\(w)×\(h) · \(url.pathExtension.uppercased())"
    }

    // MARK: - Trash-First On-Device Compression

    public func squeeze(_ item: SqueezableMediaItem, imageQuality: Double = 0.80) async throws -> MediaSqueezeOutcome {
        switch item.kind {
        case .image:
            return try Self.squeezeImageFile(at: item.url, quality: imageQuality)
        case .video:
            return try await Self.squeezeVideoFileToHEVC(at: item.url)
        }
    }

    public static func squeezeImageFile(at url: URL, quality: Double = 0.80) throws -> MediaSqueezeOutcome {
        let fm = FileManager.default
        let attrs = try fm.attributesOfItem(atPath: url.path)
        let originalBytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0

        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw NSError(domain: "MediaSqueezer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not decode image at \(url.lastPathComponent)."])
        }

        let ext = url.pathExtension.lowercased()
        // Determine output UTType & destination URL (convert huge BMP/TIFF or keep JPEG/HEIC; for PNG without alpha or JPEG compress cleanly)
        let hasAlpha: Bool = {
            let alpha = cgImage.alphaInfo
            return alpha == .first || alpha == .last || alpha == .premultipliedFirst || alpha == .premultipliedLast || alpha == .alphaOnly
        }()

        let targetType: UTType
        let outputURL: URL
        if ext == "jpg" || ext == "jpeg" {
            targetType = .jpeg
            outputURL = url
        } else if !hasAlpha && (ext == "bmp" || ext == "tiff" || ext == "tif" || ext == "png") {
            targetType = .jpeg
            outputURL = url.deletingPathExtension().appendingPathExtension("jpg")
        } else {
            targetType = .png
            outputURL = url
        }

        let tempURL = fm.temporaryDirectory.appendingPathComponent("cmm_squeeze_\(UUID().uuidString).\(outputURL.pathExtension)")
        defer { try? fm.removeItem(at: tempURL) }

        guard let dest = CGImageDestinationCreateWithURL(tempURL as CFURL, targetType.identifier as CFString, 1, nil) else {
            throw NSError(domain: "MediaSqueezer", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not create compressed image destination."])
        }

        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: max(0.35, min(0.95, quality))
        ]
        CGImageDestinationAddImage(dest, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "MediaSqueezer", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed finalizing compressed image."])
        }

        let compressedBytes = ((try? fm.attributesOfItem(atPath: tempURL.path))?[.size] as? NSNumber)?.int64Value ?? originalBytes
        guard compressedBytes > 0 && compressedBytes < originalBytes else {
            throw NSError(domain: "MediaSqueezer", code: 4, userInfo: [NSLocalizedDescriptionKey: "\(url.lastPathComponent) is already optimally compressed."])
        }

        var trashedURL: NSURL?
        try fm.trashItem(at: url, resultingItemURL: &trashedURL)
        try fm.moveItem(at: tempURL, to: outputURL)

        let recordItem = TrashedItemRecord(
            name: url.lastPathComponent,
            originalPath: url.path,
            trashedPath: (trashedURL as URL?)?.path,
            bytes: originalBytes - compressedBytes,
            safetyReason: "Original untouched image moved to macOS Trash before writing compressed \(outputURL.lastPathComponent)."
        )
        CleanupHistoryStore.shared.record(
            section: "Media Squeezer",
            strategy: "Moved Original to Trash",
            records: [recordItem]
        )

        return MediaSqueezeOutcome(
            url: outputURL,
            trashedOriginalURL: trashedURL as URL?,
            originalBytes: originalBytes,
            compressedBytes: compressedBytes
        )
    }

    public static func squeezeVideoFileToHEVC(at url: URL) async throws -> MediaSqueezeOutcome {
        let fm = FileManager.default
        let attrs = try fm.attributesOfItem(atPath: url.path)
        let originalBytes = (attrs[.size] as? NSNumber)?.int64Value ?? 0

        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHEVCHighestQuality) else {
            throw NSError(domain: "MediaSqueezer", code: 10, userInfo: [NSLocalizedDescriptionKey: "Hardware HEVC export session unavailable for \(url.lastPathComponent)."])
        }

        let tempURL = fm.temporaryDirectory.appendingPathComponent("cmm_hevc_\(UUID().uuidString).mp4")
        defer { try? fm.removeItem(at: tempURL) }

        if #available(macOS 15.0, *) {
            try await session.export(to: tempURL, as: .mp4)
        } else {
            session.outputURL = tempURL
            session.outputFileType = .mp4
            session.shouldOptimizeForNetworkUse = true
            let box = UncheckedExportBox(session: session)
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                box.session.exportAsynchronously {
                    if let err = box.session.error {
                        cont.resume(throwing: err)
                    } else if box.session.status == .completed {
                        cont.resume()
                    } else {
                        cont.resume(throwing: NSError(domain: "MediaSqueezer", code: 11, userInfo: [NSLocalizedDescriptionKey: "HEVC export did not complete."]))
                    }
                }
            }
        }

        let compressedBytes = ((try? fm.attributesOfItem(atPath: tempURL.path))?[.size] as? NSNumber)?.int64Value ?? originalBytes
        guard compressedBytes > 0 && compressedBytes < originalBytes else {
            throw NSError(domain: "MediaSqueezer", code: 12, userInfo: [NSLocalizedDescriptionKey: "\(url.lastPathComponent) is already smaller than HEVC re-encode output."])
        }

        let finalURL = url.deletingPathExtension().appendingPathExtension("mp4")
        var trashedURL: NSURL?
        try fm.trashItem(at: url, resultingItemURL: &trashedURL)
        try fm.moveItem(at: tempURL, to: finalURL)

        let recordItem = TrashedItemRecord(
            name: url.lastPathComponent,
            originalPath: url.path,
            trashedPath: (trashedURL as URL?)?.path,
            bytes: originalBytes - compressedBytes,
            safetyReason: "Original video moved to macOS Trash before writing hardware HEVC .mp4."
        )
        CleanupHistoryStore.shared.record(
            section: "Media Squeezer",
            strategy: "Moved Original to Trash",
            records: [recordItem]
        )

        return MediaSqueezeOutcome(
            url: finalURL,
            trashedOriginalURL: trashedURL as URL?,
            originalBytes: originalBytes,
            compressedBytes: compressedBytes
        )
    }
}

private struct UncheckedExportBox: @unchecked Sendable {
    let session: AVAssetExportSession
}
