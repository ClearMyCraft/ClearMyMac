import AppKit
import SwiftUI

/// ClearMyMac's mark — "the clarity lens".
///
/// A liquid-glass lens of clean aurora holding one crisp spark, with a few
/// stars around it on a night sky — clarity, in the app's own glass-and-aurora
/// language.
///
/// Self-contained (SwiftUI only) so Tools/MakeIcon.swift can render the app
/// icon from this same file.
struct BrandMark: View {
    /// The monitor mark with no background (Resources/LogoMark.png), so it sits
    /// straight on the aurora; the squared app-icon art is the fallback.
    private static let artwork: NSImage? = ["LogoMark", "Logo"].lazy
        .compactMap { Bundle.main.url(forResource: $0, withExtension: "png") }
        .compactMap(NSImage.init(contentsOf:))
        .first

    var body: some View {
        if let artwork = Self.artwork {
            Image(nsImage: artwork)
                .resizable()
                .interpolation(.high)
                .aspectRatio(1, contentMode: .fit)
        } else {
            drawnMark
        }
    }

    /// Fallback when running outside the app bundle (e.g. `swift run`).
    private var drawnMark: some View {
        Canvas { context, size in
            BrandMarkPainter(side: min(size.width, size.height)).paint(&context)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct BrandMarkPainter {
    let side: CGFloat

    private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * side, y: y * side) }

    // Geometry in unit space.
    private let lensCenter = CGPoint(x: 0.5, y: 0.5)
    private let lensRadius: CGFloat = 0.3
    private func hash(_ i: Int, _ j: Int, _ k: Int) -> CGFloat {
        var h = UInt64(truncatingIfNeeded: i &* 73856093 ^ j &* 19349663 ^ k &* 83492791)
        h ^= h >> 33; h &*= 0xff51afd7ed558ccd; h ^= h >> 33; h &*= 0xc4ceb9fe1a85ec53; h ^= h >> 33
        return CGFloat(h % 10_000) / 10_000
    }

    private func sparkle(center: CGPoint, radius r: CGFloat, waist: CGFloat = 0.2) -> Path {
        Path { path in
            let w = r * waist
            path.move(to: CGPoint(x: center.x, y: center.y - r))
            path.addQuadCurve(to: CGPoint(x: center.x + r, y: center.y), control: CGPoint(x: center.x + w, y: center.y - w))
            path.addQuadCurve(to: CGPoint(x: center.x, y: center.y + r), control: CGPoint(x: center.x + w, y: center.y + w))
            path.addQuadCurve(to: CGPoint(x: center.x - r, y: center.y), control: CGPoint(x: center.x - w, y: center.y + w))
            path.addQuadCurve(to: CGPoint(x: center.x, y: center.y - r), control: CGPoint(x: center.x - w, y: center.y - w))
            path.closeSubpath()
        }
    }

    func paint(_ context: inout GraphicsContext) {
        let full = CGRect(x: 0, y: 0, width: side, height: side)
        let squircle = Path(roundedRect: full, cornerRadius: side * 0.225, style: .continuous)
        context.clip(to: squircle)

        // Night sky base
        context.fill(squircle, with: .linearGradient(
            Gradient(colors: [Color(red: 0.07, green: 0.08, blue: 0.24), Color(red: 0.13, green: 0.06, blue: 0.30), Color(red: 0.05, green: 0.04, blue: 0.14)]),
            startPoint: p(0, 0), endPoint: p(1, 1)))

        // Aurora washes
        func blob(_ c: CGPoint, _ r: CGFloat, _ color: Color, _ alpha: Double) {
            context.fill(Path(ellipseIn: CGRect(x: (c.x - r) * side, y: (c.y - r) * side, width: 2 * r * side, height: 2 * r * side)),
                         with: .radialGradient(Gradient(colors: [color.opacity(alpha), color.opacity(0)]),
                                               center: p(c.x, c.y), startRadius: 0, endRadius: r * side))
        }
        blob(CGPoint(x: 0.15, y: 0.1), 0.6, Color(red: 0.25, green: 0.45, blue: 1.0), 0.55)
        blob(CGPoint(x: 0.95, y: 0.95), 0.6, Color(red: 1.0, green: 0.3, blue: 0.6), 0.40)
        blob(CGPoint(x: 0.9, y: 0.1), 0.45, Color(red: 0.6, green: 0.35, blue: 1.0), 0.45)

        // A few stars around the lens, brighter and bigger close to it.
        let stars: [(CGFloat, CGFloat, CGFloat)] = [
            (0.17, 0.2, 0.035), (0.83, 0.17, 0.028), (0.88, 0.62, 0.04), (0.14, 0.72, 0.03),
            (0.3, 0.88, 0.022), (0.72, 0.88, 0.026), (0.5, 0.09, 0.02), (0.08, 0.46, 0.018), (0.93, 0.36, 0.016),
        ]
        for (x, y, r) in stars {
            let c = p(x, y)
            var glow = context
            glow.addFilter(.blur(radius: r * side * 0.9))
            glow.fill(Path(ellipseIn: CGRect(x: c.x - r * side, y: c.y - r * side, width: 2 * r * side, height: 2 * r * side)),
                      with: .color(Color(red: 0.6, green: 0.9, blue: 1.0).opacity(0.7)))
            context.fill(sparkle(center: c, radius: r * side), with: .color(.white.opacity(0.95)))
        }
        for k in 0..<40 {
            let q = CGPoint(x: 0.05 + 0.9 * hash(k, 7, 1), y: 0.05 + 0.9 * hash(k, 7, 2))
            if hypot(q.x - lensCenter.x, q.y - lensCenter.y) < lensRadius * 1.2 { continue }
            let r = side * (0.003 + 0.004 * hash(k, 7, 3))
            context.fill(Path(ellipseIn: CGRect(x: q.x * side - r, y: q.y * side - r, width: 2 * r, height: 2 * r)),
                         with: .color(.white.opacity(0.3 + 0.4 * hash(k, 7, 4))))
        }

        // The lens
        let lr = lensRadius * side
        let lc = p(lensCenter.x, lensCenter.y)
        let lensRect = CGRect(x: lc.x - lr, y: lc.y - lr, width: 2 * lr, height: 2 * lr)
        let lens = Path(ellipseIn: lensRect)

        var halo = context
        halo.addFilter(.blur(radius: side * 0.06))
        halo.fill(Path(ellipseIn: lensRect.insetBy(dx: -lr * 0.15, dy: -lr * 0.15)),
                  with: .color(Color(red: 0.45, green: 0.6, blue: 1.0).opacity(0.75)))

        context.fill(lens, with: .linearGradient(
            Gradient(colors: [Color(red: 0.35, green: 0.98, blue: 1.0), Color(red: 0.30, green: 0.55, blue: 1.0), Color(red: 0.62, green: 0.32, blue: 1.0), Color(red: 1.0, green: 0.36, blue: 0.66)]),
            startPoint: CGPoint(x: lensRect.minX, y: lensRect.minY), endPoint: CGPoint(x: lensRect.maxX, y: lensRect.maxY)))
        // Depth: darker lower-right inside the glass
        context.fill(lens, with: .radialGradient(
            Gradient(colors: [.clear, .clear, Color(red: 0.1, green: 0.05, blue: 0.3).opacity(0.55)]),
            center: CGPoint(x: lc.x - lr * 0.35, y: lc.y - lr * 0.35), startRadius: 0, endRadius: lr * 1.6))

        // The spark inside
        let sparkCenter = CGPoint(x: lc.x + lr * 0.04, y: lc.y + lr * 0.06)
        var sparkGlow = context
        sparkGlow.addFilter(.blur(radius: side * 0.03))
        sparkGlow.fill(sparkle(center: sparkCenter, radius: lr * 0.62, waist: 0.32), with: .color(.white.opacity(0.9)))
        context.fill(sparkle(center: sparkCenter, radius: lr * 0.56, waist: 0.2), with: .color(.white))
        context.fill(sparkle(center: CGPoint(x: lc.x + lr * 0.5, y: lc.y - lr * 0.45), radius: lr * 0.16), with: .color(.white.opacity(0.95)))

        // Glass: specular sweep top-left, rim light, thin edge
        var spec = context
        spec.clip(to: lens)
        spec.addFilter(.blur(radius: side * 0.008))
        let specRect = CGRect(x: lc.x - lr * 0.78, y: lc.y - lr * 0.9, width: lr * 1.1, height: lr * 0.62)
        spec.fill(Path(ellipseIn: specRect).rotation(.degrees(-28)).path(in: specRect),
                  with: .linearGradient(Gradient(colors: [.white.opacity(0.7), .white.opacity(0)]),
                                        startPoint: CGPoint(x: specRect.minX, y: specRect.minY), endPoint: CGPoint(x: specRect.midX, y: specRect.maxY)))
        context.stroke(Path(ellipseIn: lensRect.insetBy(dx: side * 0.006, dy: side * 0.006)),
                       with: .linearGradient(Gradient(colors: [.white.opacity(0.95), .white.opacity(0.15), .white.opacity(0.6)]),
                                             startPoint: CGPoint(x: lensRect.minX, y: lensRect.minY), endPoint: CGPoint(x: lensRect.maxX, y: lensRect.maxY)),
                       lineWidth: side * 0.012)

        // Caustic: light bending through the bottom-right of the glass
        var caustic = context
        caustic.clip(to: lens)
        caustic.addFilter(.blur(radius: side * 0.012))
        caustic.stroke(Path(ellipseIn: lensRect.insetBy(dx: lr * 0.1, dy: lr * 0.1)).trimmedPath(from: 0.02, to: 0.22),
                       with: .color(Color(red: 1.0, green: 0.85, blue: 0.95).opacity(0.85)),
                       style: StrokeStyle(lineWidth: side * 0.018, lineCap: .round))

        // Squircle edge highlight
        context.stroke(squircle, with: .linearGradient(
            Gradient(colors: [.white.opacity(0.45), .white.opacity(0.05), .white.opacity(0.2)]),
            startPoint: p(0, 0), endPoint: p(1, 1)), lineWidth: side * 0.012)
    }
}
