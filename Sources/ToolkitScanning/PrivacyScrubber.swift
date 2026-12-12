import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

public struct ScrubbableMetadataItem: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case image = "Image"
        case pdf = "PDF Document"
    }

    public let url: URL
    public let kind: Kind
    public let bytes: Int64
    public let detectedTags: [String]

    public init(url: URL, kind: Kind, bytes: Int64, detectedTags: [String]) {
        self.url = url
        self.kind = kind
        self.bytes = bytes
        self.detectedTags = detectedTags
    }

    public var id: String { url.path }
    public var hasMetadata: Bool { !detectedTags.isEmpty }
}

public enum PrivacyScrubber {
    public static let supportedImageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "tiff", "tif", "webp"
    ]

    public static let supportedExtensions: Set<String> = supportedImageExtensions.union(["pdf"])

    public static func inspect(_ url: URL) -> ScrubbableMetadataItem? {
        let ext = url.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else { return nil }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let bytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        guard bytes > 0 else { return nil }

        if ext == "pdf" {
            let tags = inspectPDF(at: url)
            return ScrubbableMetadataItem(url: url, kind: .pdf, bytes: bytes, detectedTags: tags)
        } else {
            let tags = inspectImage(at: url)
            return ScrubbableMetadataItem(url: url, kind: .image, bytes: bytes, detectedTags: tags)
        }
    }

    private static func inspectImage(at url: URL) -> [String] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return []
        }

        var tags: [String] = []
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any], !gps.isEmpty {
            if gps[kCGImagePropertyGPSLatitude] != nil || gps[kCGImagePropertyGPSLongitude] != nil {
                tags.append("GPS Coordinates")
            } else {
                tags.append("GPS Telemetry")
            }
        }
        if let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            if tiff[kCGImagePropertyTIFFMake] != nil || tiff[kCGImagePropertyTIFFModel] != nil {
                tags.append("Device Make & Model")
            }
            if tiff[kCGImagePropertyTIFFArtist] != nil || tiff[kCGImagePropertyTIFFCopyright] != nil {
                tags.append("Author / Copyright")
            }
            if tiff[kCGImagePropertyTIFFSoftware] != nil {
                tags.append("Editing Software")
            }
            if tiff[kCGImagePropertyTIFFDateTime] != nil {
                tags.append("Capture Timestamp")
            }
        }
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            if exif[kCGImagePropertyExifBodySerialNumber] != nil || exif[kCGImagePropertyExifLensSerialNumber] != nil || exif[kCGImagePropertyExifLensModel] != nil {
                tags.append("Camera / Lens Serial")
            }
            if exif[kCGImagePropertyExifDateTimeOriginal] != nil && !tags.contains("Capture Timestamp") {
                tags.append("Capture Timestamp")
            }
            if exif[kCGImagePropertyExifUserComment] != nil {
                tags.append("EXIF User Comment")
            }
            if tags.isEmpty && !exif.isEmpty {
                tags.append("EXIF Camera Data")
            }
        }
        if let iptc = props[kCGImagePropertyIPTCDictionary] as? [CFString: Any], !iptc.isEmpty {
            tags.append("IPTC Editorial Metadata")
        }
        if let maker = props[kCGImagePropertyMakerAppleDictionary] as? [CFString: Any], !maker.isEmpty {
            tags.append("Device Maker Notes")
        }
        return tags
    }

    private static func inspectPDF(at url: URL) -> [String] {
        guard let doc = PDFDocument(url: url),
              let attrs = doc.documentAttributes else {
            return []
        }
        let keys: [(AnyHashable, String)] = [
            (PDFDocumentAttribute.authorAttribute, "Author"),
            (PDFDocumentAttribute.creatorAttribute, "Creator App"),
            (PDFDocumentAttribute.producerAttribute, "PDF Producer"),
            (PDFDocumentAttribute.subjectAttribute, "Subject"),
            (PDFDocumentAttribute.keywordsAttribute, "Keywords"),
            (PDFDocumentAttribute.creationDateAttribute, "Creation Timestamp"),
            (PDFDocumentAttribute.modificationDateAttribute, "Modification Timestamp"),
        ]
        var tags: [String] = []
        for (key, label) in keys {
            if let val = attrs[key] {
                if let str = val as? String, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    tags.append(label)
                } else if let arr = val as? [Any], !arr.isEmpty {
                    tags.append(label)
                } else if val is Date {
                    tags.append(label)
                }
            }
        }
        return tags
    }

    /// Writes a scrubbed copy of `inputURL` to `outputURL` (or generates `<name>-clean.<ext>` alongside it).
    /// Returns the clean file URL on success.
    public static func scrubCopy(of inputURL: URL, to explicitOutputURL: URL? = nil) throws -> URL {
        let ext = inputURL.pathExtension.lowercased()
        let outputURL = explicitOutputURL ?? uniqueCleanSiblingURL(for: inputURL)

        if ext == "pdf" {
            try scrubPDF(from: inputURL, to: outputURL)
        } else {
            try scrubImage(from: inputURL, to: outputURL)
        }
        return outputURL
    }

    private static func uniqueCleanSiblingURL(for url: URL) -> URL {
        let dir = url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        let fm = FileManager.default
        var candidate = dir.appendingPathComponent("\(stem)-clean.\(ext)")
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(stem)-clean-\(counter).\(ext)")
            counter += 1
        }
        return candidate
    }

    private static func scrubImage(from inputURL: URL, to outputURL: URL) throws {
        guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, nil),
              let sourceType = CGImageSourceGetType(source) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let count = max(CGImageSourceGetCount(source), 1)
        let outData = NSMutableData()

        // First attempt lossless metadata removal via CGImageDestinationAddImageFromSource
        var losslessSucceeded = false
        if let dest = CGImageDestinationCreateWithData(outData, sourceType, count, nil) {
            let nullVal = kCFNull as Any
            for index in 0..<count {
                let existing = (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]) ?? [:]
                let orientation = existing[kCGImagePropertyOrientation]
                var cleanProps: [CFString: Any] = [
                    kCGImagePropertyGPSDictionary: nullVal,
                    kCGImagePropertyExifDictionary: nullVal,
                    kCGImagePropertyExifAuxDictionary: nullVal,
                    kCGImagePropertyIPTCDictionary: nullVal,
                    kCGImagePropertyMakerAppleDictionary: nullVal,
                    kCGImagePropertyTIFFDictionary: nullVal,
                    kCGImagePropertyPNGDictionary: nullVal,
                ]
                if let orientation {
                    cleanProps[kCGImagePropertyOrientation] = orientation
                }
                CGImageDestinationAddImageFromSource(dest, source, index, cleanProps as CFDictionary)
            }
            losslessSucceeded = CGImageDestinationFinalize(dest)
        }

        // Verify GPS/EXIF are truly gone; otherwise re-encode pixel buffer cleanly
        if losslessSucceeded,
           let checkSrc = CGImageSourceCreateWithData(outData, nil),
           let checkProps = CGImageSourceCopyPropertiesAtIndex(checkSrc, 0, nil) as? [CFString: Any],
           checkProps[kCGImagePropertyGPSDictionary] == nil,
           (checkProps[kCGImagePropertyExifDictionary] as? [CFString: Any])?.isEmpty ?? true {
            try (outData as Data).write(to: outputURL, options: [.atomic])
            return
        }

        // Fallback: pixel-only re-encode preserving orientation and color space
        let fallbackData = NSMutableData()
        let fallbackType = (sourceType as String == UTType.webP.identifier)
            ? (UTType.png.identifier as CFString)
            : sourceType
        guard let dest = CGImageDestinationCreateWithData(fallbackData, fallbackType, count, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for index in 0..<count {
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, index, nil) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let existing = (CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]) ?? [:]
            var minimal: [CFString: Any] = [:]
            if let orientation = existing[kCGImagePropertyOrientation] {
                minimal[kCGImagePropertyOrientation] = orientation
            }
            CGImageDestinationAddImage(dest, cgImage, minimal as CFDictionary)
        }
        guard CGImageDestinationFinalize(dest) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try (fallbackData as Data).write(to: outputURL, options: [.atomic])
    }

    private static func scrubPDF(from inputURL: URL, to outputURL: URL) throws {
        guard let doc = PDFDocument(url: inputURL) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        doc.documentAttributes = [:]
        guard doc.write(to: outputURL) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

public enum ClipboardSanitizer {
    public struct Result: Equatable, Sendable {
        public let original: String
        public let cleaned: String
        public let strippedParameters: [String]

        public var didClean: Bool { cleaned != original && !strippedParameters.isEmpty }
    }

    private static let exactTrackingKeys: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "twclid", "ttclid", "yclid", "wbraid", "gbraid",
        "igshid", "igsh", "mc_eid", "mc_cid", "oly_enc_id", "oly_anon_id", "_hsenc", "_hsmi",
        "mkt_tok", "vero_id", "vero_conv", "spm", "scm", "rb_clickid", "s_kwcid", "_openstat",
        "wickedid", "unicorn_click_id", "trk", "ref_src", "ref_url", "psc", "tag"
    ]

    private static let prefixTrackingKeys: [String] = [
        "utm_", "hsa_", "pf_rd_", "pd_rd_", "matomo_", "pk_", "mtm_"
    ]

    public static func sanitize(_ text: String) -> Result {
        guard !text.isEmpty else {
            return Result(original: text, cleaned: text, strippedParameters: [])
        }

        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return sanitizeSingleURL(text)
        }

        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = detector.matches(in: text, options: [], range: nsRange)
        guard !matches.isEmpty else {
            return sanitizeSingleURL(text)
        }

        var output = text
        var stripped: [String] = []

        for match in matches.reversed() {
            guard let range = Range(match.range, in: output) else { continue }
            let rawToken = String(output[range])
            let single = sanitizeSingleURL(rawToken)
            if single.didClean {
                output.replaceSubrange(range, with: single.cleaned)
                stripped.append(contentsOf: single.strippedParameters)
            }
        }

        let uniqueOrdered = stripped.reversed().reduce(into: [String]()) { acc, key in
            if !acc.contains(key) { acc.append(key) }
        }
        return Result(original: text, cleaned: output, strippedParameters: uniqueOrdered)
    }

    private static func sanitizeSingleURL(_ raw: String) -> Result {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let items = components.queryItems,
              !items.isEmpty else {
            return Result(original: raw, cleaned: raw, strippedParameters: [])
        }

        let host = components.host?.lowercased() ?? ""
        var kept: [URLQueryItem] = []
        var removed: [String] = []

        for item in items {
            let key = item.name.lowercased()
            if isTrackingParameter(key: key, host: host) {
                removed.append(item.name)
            } else {
                kept.append(item)
            }
        }

        guard !removed.isEmpty else {
            return Result(original: raw, cleaned: raw, strippedParameters: [])
        }

        components.queryItems = kept.isEmpty ? nil : kept
        guard let rebuilt = components.string else {
            return Result(original: raw, cleaned: raw, strippedParameters: [])
        }
        return Result(original: raw, cleaned: rebuilt, strippedParameters: removed)
    }

    public static func isTrackingParameter(key: String, host: String = "") -> Bool {
        if exactTrackingKeys.contains(key) { return true }
        if prefixTrackingKeys.contains(where: { key.hasPrefix($0) }) { return true }
        // YouTube / Spotify share identifier `si`
        if key == "si" && (host.contains("youtube.com") || host.contains("youtu.be") || host.contains("spotify.com")) {
            return true
        }
        if key == "feature" && (host.contains("youtube.com") || host.contains("youtu.be")) {
            return true
        }
        if (key == "ref" || key == "ref_") && host.contains("amazon.") {
            return true
        }
        return false
    }
}
