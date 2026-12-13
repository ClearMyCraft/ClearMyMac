import AppKit
import SwiftUI

struct HeroFeature: Identifiable {
    let icon: String
    let title: String
    var id: String { title }
}

/// Section intro: a floating 3D-tilted glass centerpiece on the
/// left, a crisp SF Pro title + animated feature rows on the right, and a glowing round
/// Scan orb anchored at the bottom center.
struct SectionHero<Accessory: View>: View {
    let section: Section
    let title: String
    let subtitle: String
    let features: [HeroFeature]
    let satellites: [String]
    let actionTitle: String
    let action: () -> Void
    let accessory: Accessory
    @Environment(\.motionActive) private var motionActive
    @ObservedObject private var localizer = AppLocalizer.shared

    init(
        section: Section,
        title: String,
        subtitle: String,
        features: [HeroFeature],
        satellites: [String] = [],
        actionTitle: String = "Scan",
        action: @escaping () -> Void,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.section = section
        self.title = title
        self.subtitle = subtitle
        self.features = features
        self.satellites = satellites.isEmpty ? Array(features.map(\.icon).prefix(4)) : satellites
        self.actionTitle = actionTitle
        self.action = action
        self.accessory = accessory()
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            HStack(alignment: .center, spacing: 36) {
                Isolated {
                    HeroIllustration(section: section, satellites: satellites)
                        .environment(\.motionActive, motionActive)
                }
                .frame(width: 300, height: 300)
                .entrance()

                VStack(alignment: .leading, spacing: 0) {
                    Text(localizer.tr(title))
                        .font(.system(size: 42, weight: .semibold))
                        .foregroundStyle(Theme.textGradient)
                        .shadow(color: section.glow.opacity(0.35), radius: 16)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .entrance(delay: 0.06)

                    Text(localizer.tr(subtitle))
                        .font(.system(size: 15.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                        .entrance(delay: 0.11)

                    VStack(alignment: .leading, spacing: 13) {
                        ForEach(Array(features.enumerated()), id: \.element.id) { index, feature in
                            FeatureRow(feature: feature, section: section)
                                .entrance(delay: 0.16 + Double(index) * 0.05)
                        }
                    }
                    .padding(.top, 24)

                    accessory
                        .padding(.top, 20)
                        .entrance(delay: 0.32)
                }
                .frame(maxWidth: 400, alignment: .leading)
            }
            .padding(.horizontal, 30)

            Spacer(minLength: 8)
            Isolated(interactive: true) {
                HeroScanButton(title: actionTitle, section: section, action: action)
                    .environment(\.motionActive, motionActive)
            }
            .frame(width: 170, height: 150)
            .padding(.bottom, 18)
            .entrance(delay: 0.22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension SectionHero where Accessory == EmptyView {
    init(
        section: Section,
        title: String,
        subtitle: String,
        features: [HeroFeature],
        satellites: [String] = [],
        actionTitle: String = "Scan",
        action: @escaping () -> Void
    ) {
        self.init(
            section: section,
            title: title,
            subtitle: subtitle,
            features: features,
            satellites: satellites,
            actionTitle: actionTitle,
            action: action,
            accessory: { EmptyView() }
        )
    }
}

private struct FeatureRow: View {
    let feature: HeroFeature
    let section: Section
    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(section.gradient)
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: .center))
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(.white.opacity(0.32), lineWidth: 0.8)
                Image(systemName: feature.icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)
            .shadow(color: section.glow.opacity(hover ? 0.75 : 0.40), radius: hover ? 11 : 6)
            .scaleEffect(hover ? 1.07 : 1)

            Text(localizer.tr(feature.title))
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
        }
        .offset(x: hover ? 3 : 0)
        .animation(.spring(response: 0.28, dampingFraction: 0.70), value: hover)
        .onHover { hover = $0 }
    }
}

// MARK: - 3D Glass Centerpiece Illustration (WindowServer CoreAnimation — 0% app CPU)

struct HeroIllustration: View {
    let section: Section
    let satellites: [String]
    var sway = false
    @Environment(\.motionActive) private var motionActive

    var body: some View {
        HeroIllustrationRepresentable(section: section, satellites: satellites, sway: sway, motionActive: motionActive)
            .frame(width: 300, height: 300)
            .allowsHitTesting(false)
    }
}

@MainActor
private enum HeroAssetCache {
    static var blooms: [Section: CGImage] = [:]
    static var floorShadow: CGImage?
    static var orbitsBehind: [Section: CGImage] = [:]
    static var orbitsFront: [Section: CGImage] = [:]
    static var slabs: [Section: CGImage] = [:]
    static var chips: [String: CGImage] = [:]
    static var scanGlows: [Section: CGImage] = [:]
    static var scanRings: [Section: CGImage] = [:]

    private static func rasterize<V: View>(_ view: V) -> CGImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        return renderer.cgImage
    }

    static func bloom(for section: Section) -> CGImage? {
        if let hit = blooms[section] { return hit }
        let view = Circle()
            .fill(RadialGradient(
                colors: [section.glow.opacity(0.48), section.glow.opacity(0.10), .clear],
                center: .center, startRadius: 0, endRadius: 170
            ))
            .frame(width: 340, height: 340)
        let img = rasterize(view)
        blooms[section] = img
        return img
    }

    static func shadow() -> CGImage? {
        if let hit = floorShadow { return hit }
        let view = Ellipse()
            .fill(Color.black.opacity(0.48))
            .frame(width: 168, height: 26)
            .blur(radius: 12)
            .frame(width: 220, height: 74)
        let img = rasterize(view)
        floorShadow = img
        return img
    }

    static func orbit(for section: Section, behind: Bool) -> CGImage? {
        if behind, let hit = orbitsBehind[section] { return hit }
        if !behind, let hit = orbitsFront[section] { return hit }
        let view = OrbitLights(t: 0.4, color: section.glow, behind: behind)
            .frame(width: 320, height: 300)
        let img = rasterize(view)
        if behind { orbitsBehind[section] = img } else { orbitsFront[section] = img }
        return img
    }

    static func slab(for section: Section) -> CGImage? {
        if let hit = slabs[section] { return hit }
        let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)
        let view = ZStack {
            shape.fill(section.gradient)
            shape.fill(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.0)], startPoint: .topLeading, endPoint: .center))
            shape.fill(RadialGradient(colors: [.white.opacity(0.28), .clear], center: UnitPoint(x: 0.25, y: 0.15), startRadius: 0, endRadius: 120))
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 1.4)
            Image(systemName: section.icon)
                .font(.system(size: 76, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.24), radius: 10, y: 7)
                .shadow(color: .white.opacity(0.45), radius: 2)
        }
        .frame(width: 180, height: 160)
        .background {
            shape
                .fill(section.gradient)
                .brightness(-0.34)
                .offset(x: 8, y: 12)
        }
        .shadow(color: section.glow.opacity(0.65), radius: 30)
        .transformEffect(
            CGAffineTransform(translationX: -90, y: -80)
                .concatenating(CGAffineTransform(a: 1, b: 0.08, c: -0.10, d: 0.91, tx: 0, ty: 0))
                .concatenating(CGAffineTransform(translationX: 90, y: 80))
        )
        .frame(width: 280, height: 260)
        let img = rasterize(view)
        slabs[section] = img
        return img
    }

    static func chip(for section: Section, icon: String) -> CGImage? {
        let key = "\(section.rawValue):\(icon)"
        if let hit = chips[key] { return hit }
        let view = SatelliteChip(icon: icon, section: section)
            .frame(width: 92, height: 92)
        let img = rasterize(view)
        chips[key] = img
        return img
    }

    static func scanGlow(for section: Section) -> CGImage? {
        if let hit = scanGlows[section] { return hit }
        let view = Circle()
            .fill(RadialGradient(colors: [section.glow.opacity(0.82), section.glow.opacity(0)], center: .center, startRadius: 28, endRadius: 84))
            .frame(width: 170, height: 170)
        let img = rasterize(view)
        scanGlows[section] = img
        return img
    }

    static func scanRing(for section: Section) -> CGImage? {
        if let hit = scanRings[section] { return hit }
        let view = Circle()
            .strokeBorder(AngularGradient(colors: section.palette.colors + [section.palette.primary.color], center: .center), lineWidth: 4.5)
            .frame(width: 116, height: 116)
        let img = rasterize(view)
        scanRings[section] = img
        return img
    }
}

private struct HeroIllustrationRepresentable: NSViewRepresentable {
    let section: Section
    let satellites: [String]
    let sway: Bool
    let motionActive: Bool

    func makeNSView(context: Context) -> HeroIllustrationNSView {
        let view = HeroIllustrationNSView()
        view.configure(section: section, satellites: satellites, sway: sway)
        view.setRunning(motionActive)
        return view
    }

    func updateNSView(_ view: HeroIllustrationNSView, context: Context) {
        view.configure(section: section, satellites: satellites, sway: sway)
        view.setRunning(motionActive)
    }
}

@MainActor
private final class HeroIllustrationNSView: NSView {
    private static let chipSpots: [CGSize] = [
        CGSize(width: -118, height: -92),
        CGSize(width: 122, height: -70),
        CGSize(width: -104, height: 96),
        CGSize(width: 116, height: 102),
    ]

    private let bloomLayer = CALayer()
    private let shadowLayer = CALayer()
    private let orbitBehindLayer = CALayer()
    private let slabLayer = CALayer()
    private let orbitFrontLayer = CALayer()
    private var chipLayers: [CALayer] = []

    private var currentKey = ""

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        guard let root = layer else { return }
        for sub in [bloomLayer, shadowLayer, orbitBehindLayer, slabLayer, orbitFrontLayer] {
            sub.contentsScale = 2.0
            root.addSublayer(sub)
        }
        for _ in 0..<Self.chipSpots.count {
            let chip = CALayer()
            chip.contentsScale = 2.0
            root.addSublayer(chip)
            chipLayers.append(chip)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        positionLayers()
    }

    private func positionLayers() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let cx = bounds.midX, cy = bounds.midY
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bloomLayer.bounds = CGRect(x: 0, y: 0, width: 340, height: 340)
        bloomLayer.position = CGPoint(x: cx, y: cy)

        shadowLayer.bounds = CGRect(x: 0, y: 0, width: 220, height: 74)
        shadowLayer.position = CGPoint(x: cx, y: cy + 122)

        orbitBehindLayer.bounds = CGRect(x: 0, y: 0, width: 320, height: 300)
        orbitBehindLayer.position = CGPoint(x: cx, y: cy)

        slabLayer.bounds = CGRect(x: 0, y: 0, width: 280, height: 260)
        slabLayer.position = CGPoint(x: cx, y: cy)

        orbitFrontLayer.bounds = CGRect(x: 0, y: 0, width: 320, height: 300)
        orbitFrontLayer.position = CGPoint(x: cx, y: cy)

        for (index, chip) in chipLayers.enumerated() {
            let spot = Self.chipSpots[index]
            chip.bounds = CGRect(x: 0, y: 0, width: 92, height: 92)
            chip.position = CGPoint(x: cx + spot.width, y: cy + spot.height)
        }
        CATransaction.commit()
    }

    func configure(section: Section, satellites: [String], sway: Bool) {
        let key = "\(section.rawValue)|\(satellites.joined(separator: ","))|\(sway)"
        guard key != currentKey else { return }
        currentKey = key

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bloomLayer.contents = HeroAssetCache.bloom(for: section)
        shadowLayer.contents = HeroAssetCache.shadow()
        orbitBehindLayer.contents = HeroAssetCache.orbit(for: section, behind: true)
        slabLayer.contents = HeroAssetCache.slab(for: section)
        orbitFrontLayer.contents = HeroAssetCache.orbit(for: section, behind: false)

        for (index, chip) in chipLayers.enumerated() {
            if index < satellites.count {
                chip.isHidden = false
                chip.contents = HeroAssetCache.chip(for: section, icon: satellites[index])
            } else {
                chip.isHidden = true
                chip.contents = nil
            }
        }
        positionLayers()
        installAnimations(sway: sway)
        CATransaction.commit()
    }

    private func installAnimations(sway: Bool) {
        let rate = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)

        func loop(_ keyPath: String, from: Double, to: Double, duration: Double, offset: Double = 0) -> CABasicAnimation {
            let anim = CABasicAnimation(keyPath: keyPath)
            anim.fromValue = from
            anim.toValue = to
            anim.duration = duration
            anim.timeOffset = offset
            anim.autoreverses = true
            anim.repeatCount = .infinity
            anim.timingFunction = ease
            anim.isRemovedOnCompletion = false
            anim.preferredFrameRateRange = rate
            return anim
        }

        bloomLayer.removeAllAnimations()
        bloomLayer.add(loop("transform.scale", from: 0.96, to: 1.04, duration: 3.9), forKey: "scale")

        shadowLayer.removeAllAnimations()
        shadowLayer.add(loop("transform.scale", from: 1.05, to: 0.94, duration: 2.85), forKey: "scale")

        orbitBehindLayer.removeAllAnimations()
        orbitBehindLayer.add(loop("opacity", from: 0.62, to: 1.0, duration: 2.4), forKey: "twinkle")

        orbitFrontLayer.removeAllAnimations()
        orbitFrontLayer.add(loop("opacity", from: 1.0, to: 0.62, duration: 2.4), forKey: "twinkle")

        slabLayer.removeAllAnimations()
        slabLayer.add(loop("transform.translation.y", from: -8, to: 8, duration: 2.85), forKey: "bob")
        slabLayer.add(
            loop("transform.rotation.z", from: sway ? -0.10 : -0.035, to: sway ? 0.10 : 0.035, duration: sway ? 2.1 : 4.6),
            forKey: "tilt"
        )
        if sway {
            slabLayer.add(loop("transform.translation.x", from: -10, to: 10, duration: 4.2), forKey: "sway")
        }

        for (index, chip) in chipLayers.enumerated() {
            chip.removeAllAnimations()
            guard !chip.isHidden else { continue }
            let phase = Double(index) * 0.85
            chip.add(loop("transform.translation.y", from: -6, to: 6, duration: 2.6, offset: phase), forKey: "bobY")
            chip.add(loop("transform.translation.x", from: -3, to: 3, duration: 3.5, offset: phase), forKey: "bobX")
            chip.add(loop("transform.rotation.z", from: -0.07, to: 0.07, duration: 4.4, offset: phase), forKey: "rot")
        }
    }

    func setRunning(_ running: Bool) {
        layer?.setAnimationsRunning(running)
    }
}

private struct SatelliteChip: View {
    let icon: String
    let section: Section

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        Image(systemName: icon)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 50, height: 50)
            .background(shape.fill(section.gradient.opacity(0.52)))
            .background(shape.fill(Color.white.opacity(0.08)))
            .overlay(shape.strokeBorder(Theme.glassStroke, lineWidth: 1))
            .shadow(color: section.glow.opacity(0.50), radius: 12)
            .shadow(color: .black.opacity(0.28), radius: 7, y: 5)
    }
}

private struct OrbitLights: View {
    let t: Double
    let color: Color
    let behind: Bool

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2 + 6)
            let count = 24
            for i in 0..<count {
                let angle = t * 0.45 + Double(i) / Double(count) * .pi * 2
                let depth = sin(angle)
                if (depth < 0) != behind { continue }
                let x = center.x + cos(angle) * 148
                let y = center.y + sin(angle) * 44 - cos(angle) * 20
                let r = 1.5 + 1.4 * (depth + 1) / 2
                let twinkle = 0.55 + 0.45 * sin(t * 3 + Double(i))
                var glow = context
                glow.opacity = 0.30 * twinkle
                glow.fill(Path(ellipseIn: CGRect(x: x - r * 3, y: y - r * 3, width: r * 6, height: r * 6)), with: .color(color))
                var dot = context
                dot.opacity = (behind ? 0.50 : 0.92) * twinkle
                dot.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Round Bottom Scan Orb

struct HeroScanButton: View {
    let title: String
    let section: Section
    let action: () -> Void
    @State private var hover = false
    @Environment(\.motionActive) private var motionActive
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        Button {
            action()
        } label: {
            ZStack {
                HeroScanHaloRepresentable(section: section, hover: hover, motionActive: motionActive)
                    .frame(width: 170, height: 170)
                    .allowsHitTesting(false)
                Circle()
                    .fill(section.gradient)
                    .frame(width: 104, height: 104)
                Circle()
                    .fill(RadialGradient(colors: [.white.opacity(0.38), .clear], center: UnitPoint(x: 0.3, y: 0.2), startRadius: 0, endRadius: 68))
                    .frame(width: 104, height: 104)
                Circle()
                    .strokeBorder(.white.opacity(0.48), lineWidth: 1.2)
                    .frame(width: 104, height: 104)
                Text(localizer.tr(title))
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: 82)
                    .shadow(color: .black.opacity(0.24), radius: 4, y: 2)
            }
            .contentShape(Circle())
        }
        .buttonStyle(OrbPressStyle())
        .scaleEffect(hover ? 1.06 : 1.0)
        .animation(.spring(response: 0.32, dampingFraction: 0.65), value: hover)
        .onHover { hover = $0 }
        .frame(width: 170, height: 150)
    }
}

private struct HeroScanHaloRepresentable: NSViewRepresentable {
    let section: Section
    let hover: Bool
    let motionActive: Bool

    func makeNSView(context: Context) -> HeroScanHaloNSView {
        let view = HeroScanHaloNSView()
        view.configure(section: section, hover: hover)
        view.setRunning(motionActive)
        return view
    }

    func updateNSView(_ view: HeroScanHaloNSView, context: Context) {
        view.configure(section: section, hover: hover)
        view.setRunning(motionActive)
    }
}

@MainActor
private final class HeroScanHaloNSView: NSView {
    private let glowLayer = CALayer()
    private let ringLayer = CALayer()
    private var currentSection: Section?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        guard let root = layer else { return }
        glowLayer.contentsScale = 2.0
        ringLayer.contentsScale = 2.0
        root.addSublayer(glowLayer)
        root.addSublayer(ringLayer)

        let rate = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)

        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.fromValue = 0.91
        pulse.toValue = 1.04
        pulse.duration = 1.55
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        pulse.isRemovedOnCompletion = false
        pulse.preferredFrameRateRange = rate
        glowLayer.add(pulse, forKey: "pulse")

        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0.0
        spin.toValue = Double.pi * 2.0
        spin.duration = 7.6
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        spin.preferredFrameRateRange = rate
        ringLayer.add(spin, forKey: "spin")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        glowLayer.bounds = CGRect(x: 0, y: 0, width: 170, height: 170)
        glowLayer.position = center
        ringLayer.bounds = CGRect(x: 0, y: 0, width: 116, height: 116)
        ringLayer.position = center
        CATransaction.commit()
    }

    func configure(section: Section, hover: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.18)
        glowLayer.opacity = hover ? 1.0 : 0.72
        if currentSection != section {
            CATransaction.setDisableActions(true)
            currentSection = section
            glowLayer.contents = HeroAssetCache.scanGlow(for: section)
            ringLayer.contents = HeroAssetCache.scanRing(for: section)
        }
        CATransaction.commit()
    }

    func setRunning(_ running: Bool) {
        layer?.setAnimationsRunning(running)
    }
}
