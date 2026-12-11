// Builds the app icon and the in-app logo from Resources/LogoSource.png.
// The source has black outside its rounded square, so it is cropped to the
// square and re-clipped with a transparent continuous-corner mask.
//   swiftc -parse-as-library Tools/MakeIcon.swift -o build/makeicon
//   build/makeicon Resources/LogoSource.png build/icon_1024.png build/Logo.png
import AppKit
import SwiftUI

@main
struct MakeIcon {
    @MainActor
    static func main() throws {
        let args = CommandLine.arguments
        let source = args.count > 1 ? args[1] : "Resources/LogoSource.png"
        let iconOut = args.count > 2 ? args[2] : "build/icon_1024.png"
        let logoOut = args.count > 3 ? args[3] : "build/Logo.png"

        guard let full = NSImage(contentsOfFile: source)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw NSError(domain: "MakeIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "can't read \(source)"])
        }
        // The rounded square spans ~1.8%…97.5% of the 1254px source; crop just inside it.
        let side = CGFloat(full.width)
        let inset = side * 0.032
        let crop = CGRect(x: inset, y: inset + side * 0.001, width: side - inset * 2, height: side - inset * 2)
        guard let cropped = full.cropping(to: crop) else { throw NSError(domain: "MakeIcon", code: 2) }
        let art = Image(nsImage: NSImage(cgImage: cropped, size: .zero))

        func squircle(_ size: CGFloat) -> some View {
            art.resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
        }

        // App icon: 824pt artwork on the 1024 macOS grid, with a soft drop shadow.
        let icon = squircle(824)
            .shadow(color: .black.opacity(0.35), radius: 18, y: 12)
            .frame(width: 1024, height: 1024)
        try write(icon, to: iconOut)

        // In-app logo: the shape alone, transparent around it.
        try write(squircle(512).frame(width: 512, height: 512), to: logoOut)
    }

    @MainActor
    static func write(_ view: some View, to path: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else { throw NSError(domain: "MakeIcon", code: 3) }
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try png.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
    }
}
