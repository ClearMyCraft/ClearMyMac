import SwiftUI

struct HeroFeature: Identifiable {
    let icon: String
    let title: String
    var id: String { title }
}

/// Intro screen shared by every section: a floating 3D-style illustration on the
/// left, a big title with features on the right and a glowing scan button below.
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

    init(
        section: Section,
        title: String,
        subtitle: String,
        features: [HeroFeature],
        satellites: [String],
        actionTitle: String = "Scan",
        action: @escaping () -> Void,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.section = section
        self.title = title
        self.subtitle = subtitle
        self.features = features
        self.satellites = satellites
        self.actionTitle = actionTitle
        self.action = action
        self.accessory = accessory()
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            HStack(alignment: .center, spacing: 34) {
                Isolated { HeroIllustration(section: section, satellites: satellites).environment(\.motionActive, motionActive) }
                    .frame(width: 300, height: 300)
                    .entrance()

                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textGradient)
                        .shadow(color: section.glow.opacity(0.45), radius: 18)
                        .shimmering(duration: 4)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .entrance(delay: 0.08)
                    Text(subtitle)
                        .font(.system(size: 16, design: .rounded))
                        .foregroundStyle(.white.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                        .entrance(delay: 0.14)
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(features.enumerated()), id: \.element.id) { index, feature in
                            FeatureRow(feature: feature, section: section)
                                .entrance(delay: 0.22 + Double(index) * 0.07)
                        }
                    }
                    .padding(.top, 26)
                    accessory
                        .padding(.top, 22)
                        .entrance(delay: 0.45)
                }
                .frame(maxWidth: 380, alignment: .leading)
            }
            .padding(.horizontal, 30)
            Spacer(minLength: 8)
            Isolated(interactive: true) { HeroScanButton(title: actionTitle, section: section, action: action).environment(\.motionActive, motionActive) }
                .frame(width: 170, height: 150)
                .padding(.bottom, 18)
                .entrance(delay: 0.3)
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
        satellites: [String],
        actionTitle: String = "Scan",
        action: @escaping () -> Void
    ) {
        self.init(
            section: section, title: title, subtitle: subtitle, features: features,
            satellites: satellites, actionTitle: actionTitle, action: action, accessory: { EmptyView() }
        )
    }
}

private struct FeatureRow: View {
    let feature: HeroFeature
    let section: Section
    @State private var hover = false

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(section.gradient)
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.4), .clear], startPoint: .top, endPoint: .center))
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(.white.opacity(0.35), lineWidth: 0.8)
                Image(systemName: feature.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)
            .shadow(color: section.glow.opacity(hover ? 0.9 : 0.5), radius: hover ? 12 : 7)
            .scaleEffect(hover ? 1.1 : 1)
            Text(feature.title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .offset(x: hover ? 4 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.65), value: hover)
        .onHover { hover = $0 }
    }
}

// MARK: - Illustration

/// A floating, slowly tilting glass slab with the section's symbol, a string of
/// orbiting lights and glass chips drifting around it.
struct HeroIllustration: View {
    let section: Section
    let satellites: [String]
    /// Rock the slab side to side (used while a scan is running).
    var sway = false

    private let chipSpots: [CGSize] = [
        CGSize(width: -118, height: -92),
        CGSize(width: 122, height: -70),
        CGSize(width: -104, height: 96),
        CGSize(width: 116, height: 102),
    ]

    var body: some View {
        Clock(fps: 24) { t in
            let bob = sin(t * 1.1)
            ZStack {
                // Backdrop bloom
                Circle()
                    .fill(RadialGradient(
                        colors: [section.glow.opacity(0.55), section.glow.opacity(0.12), .clear],
                        center: .center, startRadius: 0, endRadius: 170
                    ))
                    .frame(width: 340, height: 340)
                    .scaleEffect(1 + 0.04 * sin(t * 0.8))

                // Floor shadow follows the float
                Ellipse()
                    .fill(Color.black.opacity(0.5))
                    .frame(width: 170, height: 26)
                    .blur(radius: 12)
                    .offset(y: 122)
                    .scaleEffect(1 - 0.06 * bob)

                OrbitLights(t: t, color: section.glow, behind: true)

                // Faux-3D tilt with a centered 2D shear + squash: renders reliably
                // everywhere, unlike layer-backed 3D rotation.
                slab
                    .transformEffect(tilt(
                        shearX: -0.10 + 0.07 * sin(t * 0.37),
                        shearY: 0.08 + 0.05 * sin(t * 0.6),
                        squash: 0.9 + 0.03 * sin(t * 0.5),
                        size: CGSize(width: 200, height: 180)
                    ))
                    .frame(width: 200, height: 180)
                    .rotationEffect(.degrees(sway ? 7 * sin(t * 1.5) : 0))
                    .offset(x: sway ? 12 * sin(t * 0.75) : 0, y: -10 * bob)

                OrbitLights(t: t, color: section.glow, behind: false)

                ForEach(Array(satellites.prefix(chipSpots.count).enumerated()), id: \.offset) { index, icon in
                    let phase = Double(index) * 1.7
                    SatelliteChip(icon: icon, section: section)
                        .rotationEffect(.degrees(6 * sin(t * 0.7 + phase)))
                        .offset(
                            x: chipSpots[index].width + 4 * cos(t * 0.9 + phase),
                            y: chipSpots[index].height + 8 * sin(t * 1.2 + phase)
                        )
                }
            }
        }
        .drawingGroup()
    }

    private func tilt(shearX: Double, shearY: Double, squash: Double, size: CGSize) -> CGAffineTransform {
        let cx = size.width / 2, cy = size.height / 2
        return CGAffineTransform(translationX: -cx, y: -cy)
            .concatenating(CGAffineTransform(a: 1, b: shearY, c: shearX, d: squash, tx: 0, ty: 0))
            .concatenating(CGAffineTransform(translationX: cx, y: cy))
    }

    private var slab: some View {
        let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)
        return ZStack {
            shape.fill(section.gradient)
            shape.fill(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.0)], startPoint: .topLeading, endPoint: .center))
            shape.fill(RadialGradient(colors: [.white.opacity(0.35), .clear], center: UnitPoint(x: 0.25, y: 0.15), startRadius: 0, endRadius: 120))
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.8), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
            Image(systemName: section.icon)
                .font(.system(size: 78, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 10, y: 8)
                .shadow(color: .white.opacity(0.6), radius: 2)
        }
        .frame(width: 180, height: 160)
        // Thickness: a darker copy peeking out underneath.
        .background {
            shape
                .fill(section.gradient)
                .brightness(-0.35)
                .offset(x: 8, y: 12)
        }
        .shadow(color: section.glow.opacity(0.75), radius: 36)
        .frame(width: 200, height: 180)
    }
}

private struct SatelliteChip: View {
    let icon: String
    let section: Section

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        Image(systemName: icon)
            .font(.system(size: 21, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 52, height: 52)
            .background(shape.fill(section.gradient.opacity(0.55)))
            .background(shape.fill(Color.white.opacity(0.08)))
            .overlay(shape.strokeBorder(Theme.glassStroke, lineWidth: 1))
            .shadow(color: section.glow.opacity(0.6), radius: 14)
            .shadow(color: .black.opacity(0.3), radius: 8, y: 6)
    }
}

/// A ring of tiny lights orbiting on a tilted ellipse; drawn in two passes so
/// the far half passes behind the slab and the near half in front of it.
private struct OrbitLights: View {
    let t: Double
    let color: Color
    let behind: Bool

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2 + 6)
            let count = 26
            for i in 0..<count {
                let angle = t * 0.45 + Double(i) / Double(count) * .pi * 2
                let depth = sin(angle) // -1 far … 1 near
                if (depth < 0) != behind { continue }
                let x = center.x + cos(angle) * 150
                let y = center.y + sin(angle) * 46 - cos(angle) * 22
                let r = 1.6 + 1.6 * (depth + 1) / 2
                let twinkle = 0.55 + 0.45 * sin(t * 3 + Double(i))
                var glow = context
                glow.opacity = 0.35 * twinkle
                glow.fill(Path(ellipseIn: CGRect(x: x - r * 3, y: y - r * 3, width: r * 6, height: r * 6)), with: .color(color))
                var dot = context
                dot.opacity = (behind ? 0.55 : 1) * twinkle
                dot.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Scan button

struct HeroScanButton: View {
    let title: String
    let section: Section
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Clock(fps: 24) { t in
            let pulse = 0.5 + 0.5 * sin(t * 2.2)
            Button {
                action()
            } label: {
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [section.glow.opacity(0.9), section.glow.opacity(0)], center: .center, startRadius: 30, endRadius: 85))
                        .frame(width: 170, height: 170)
                        .scaleEffect(0.9 + 0.15 * pulse)
                        .opacity(hover ? 1 : 0.7)
                    Circle()
                        .strokeBorder(AngularGradient(colors: section.palette.colors + [section.palette.primary.color], center: .center), lineWidth: 5)
                        .frame(width: 116, height: 116)
                        .rotationEffect(.degrees(t * 50))
                    Circle()
                        .fill(section.gradient)
                        .frame(width: 106, height: 106)
                    Circle()
                        .fill(RadialGradient(colors: [.white.opacity(0.5), .clear], center: UnitPoint(x: 0.3, y: 0.2), startRadius: 0, endRadius: 70))
                        .frame(width: 106, height: 106)
                    Circle()
                        .strokeBorder(.white.opacity(0.55), lineWidth: 1.2)
                        .frame(width: 106, height: 106)
                    Text(title)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: 84)
                        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                }
                .contentShape(Circle())
            }
            .buttonStyle(OrbPressStyle())
            .scaleEffect(hover ? 1.08 : 1 + 0.015 * pulse)
            .animation(.spring(response: 0.35, dampingFraction: 0.6), value: hover)
            .onHover { hover = $0 }
        }
        .frame(width: 170, height: 150)
    }
}
