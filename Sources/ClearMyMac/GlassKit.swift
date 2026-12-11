import AppKit
import SwiftUI

// MARK: - Palette

extension Theme {
    static let glowBlue = Color(red: 0.30, green: 0.58, blue: 1.00)
    static let glowPurple = Color(red: 0.66, green: 0.40, blue: 1.00)
    static let glowPink = Color(red: 1.00, green: 0.36, blue: 0.62)
    static let glowCyan = Color(red: 0.25, green: 0.86, blue: 1.00)

    static let angular = AngularGradient(
        colors: [glowBlue, glowPurple, glowPink, glowCyan, glowBlue],
        center: .center
    )

    static let glassStroke = LinearGradient(
        colors: [.white.opacity(0.50), .white.opacity(0.10), .white.opacity(0.03), .white.opacity(0.22)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let textGradient = LinearGradient(
        colors: [.white, Color(red: 0.80, green: 0.84, blue: 1.0), Color(red: 0.90, green: 0.78, blue: 1.0)],
        startPoint: .leading,
        endPoint: .trailing
    )
}

extension Section {
    /// Per-section accent used for sidebar tiles.
    var gradient: LinearGradient {
        let colors: [Color]
        switch self {
        case .smartCare: colors = [Theme.glowBlue, Theme.glowPurple]
        case .applications: colors = [Color(red: 0.20, green: 0.80, blue: 0.95), Color(red: 0.20, green: 0.50, blue: 1.0)]
        case .performance: colors = [Color(red: 1.0, green: 0.62, blue: 0.20), Color(red: 1.0, green: 0.32, blue: 0.40)]
        case .protection: colors = [Color(red: 0.25, green: 0.90, blue: 0.60), Color(red: 0.10, green: 0.60, blue: 0.75)]
        case .myClutter: colors = [Color(red: 1.0, green: 0.45, blue: 0.70), Color(red: 0.70, green: 0.35, blue: 1.0)]
        case .spaceLens: colors = [Color(red: 0.45, green: 0.45, blue: 1.0), Color(red: 0.25, green: 0.85, blue: 1.0)]
        case .cloudCleanup: colors = [Color(red: 0.45, green: 0.80, blue: 1.0), Color(red: 0.35, green: 0.50, blue: 0.95)]
        case .aiTools: colors = [Color(red: 0.62, green: 0.38, blue: 1.0), Color(red: 1.0, green: 0.36, blue: 0.68)]
        case .assistant: colors = [Color(red: 1.0, green: 0.50, blue: 0.45), Color(red: 0.95, green: 0.30, blue: 0.75)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var glow: Color {
        switch self {
        case .smartCare: return Theme.glowPurple
        case .applications: return Color(red: 0.20, green: 0.65, blue: 1.0)
        case .performance: return Color(red: 1.0, green: 0.48, blue: 0.30)
        case .protection: return Color(red: 0.20, green: 0.85, blue: 0.65)
        case .myClutter: return Theme.glowPink
        case .spaceLens: return Color(red: 0.35, green: 0.65, blue: 1.0)
        case .cloudCleanup: return Color(red: 0.40, green: 0.70, blue: 1.0)
        case .aiTools: return Color(red: 0.72, green: 0.42, blue: 1.0)
        case .assistant: return Color(red: 1.0, green: 0.40, blue: 0.60)
        }
    }
}

// MARK: - Liquid glass with a material fallback

extension View {
    /// Real Liquid Glass on macOS 26+, a frosted material on older systems.
    @ViewBuilder
    func liquidGlass<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            self.glassEffect(Self.makeGlass(tint: tint, interactive: interactive), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

    @available(macOS 26.0, *)
    private static func makeGlass(tint: Color?, interactive: Bool) -> Glass {
        var glass = Glass.regular
        if let tint { glass = glass.tint(tint) }
        if interactive { glass = glass.interactive() }
        return glass
    }

    /// Frosted card with a gradient rim, depth shadow and a spotlight that follows the cursor.
    func glassCard(cornerRadius: CGFloat = 16, glow: Color? = nil) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius, glowOverride: glow))
    }

    /// Translucent strip for footers and toolbars inside a section (kept free of live CABackdropLayer blur).
    func glassBar() -> some View {
        background {
            ZStack(alignment: .top) {
                Rectangle().fill(Color.black.opacity(0.28))
                Rectangle().fill(LinearGradient(
                    colors: [Color.white.opacity(0.08), Color.white.opacity(0.03)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                GlowDivider()
            }
        }
    }

    /// Lets the window be dragged by any non-interactive area (no title bar anymore).
    func draggableWindowBackground() -> some View {
        background(WindowDragEnabler())
    }

    /// Fades + lifts the view in when it appears.
    func entrance(delay: Double = 0) -> some View {
        modifier(EntranceModifier(delay: delay))
    }

    func shimmering(active: Bool = true, duration: Double = 2.8) -> some View {
        modifier(Shimmer(active: active, duration: duration))
    }
}

struct GlassCard: ViewModifier {
    let cornerRadius: CGFloat
    let glowOverride: Color?
    @Environment(\.activeSection) private var activeSection
    private var glow: Color { glowOverride ?? activeSection.glow }
    @State private var hover = false

    // Cards fill scrolling lists, so they are kept cheap on purpose: no live
    // glass or blur per row, no shadow that re-renders on hover, and hover is
    // enter/exit only (no per-mouse-move state). Heavier versions made the
    // window lag so far behind the mouse that hover and clicks felt dead.
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .foregroundStyle(.white)
            .background {
                ZStack {
                    shape.fill(LinearGradient(
                        colors: [Color.white.opacity(0.12), Color.white.opacity(0.05)],
                        startPoint: .top, endPoint: .bottom
                    ))
                    shape.fill(LinearGradient(
                        colors: [glow.opacity(0.30), glow.opacity(0.08), .clear],
                        startPoint: .leading, endPoint: .trailing
                    ))
                    .opacity(hover ? 1 : 0)
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.22), radius: 6, y: 3)
            }
            .overlay {
                shape
                    .strokeBorder(hover ? AnyShapeStyle(glow.opacity(0.65)) : AnyShapeStyle(Theme.glassStroke), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.15), value: hover)
            .onHover { hover = $0 }
    }
}

struct EntranceModifier: ViewModifier {
    let delay: Double
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 10)
            .onAppear {
                let cappedDelay = min(delay, 0.12)
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86).delay(cappedDelay)) {
                    shown = true
                }
            }
    }
}

/// Seconds since a fixed epoch, for clock-driven looping effects.
/// Looping effects read time instead of using repeatForever animations, so they
/// can never leak into layout (which made views slide in over and over).
struct Clock<Content: View>: View {
    var fps: Double = 30
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.motionActive) private var motionActive

    var body: some View {
        // Paused while the app is in the background or the window is hidden.
        TimelineView(.animation(minimumInterval: 1.0 / fps, paused: !motionActive)) { timeline in
            content(timeline.date.timeIntervalSinceReferenceDate)
        }
    }
}

struct Shimmer: ViewModifier {
    let active: Bool
    let duration: Double

    func body(content: Content) -> some View {
        content
    }
}

/// A one-shot shine sweep. Runs a clock only while the sweep is visible,
/// so idle shiny things cost nothing.
@Observable
final class SweepTrigger {
    static let length = 1.0
    private(set) var start: Double?

    @MainActor
    func fire() {
        guard start == nil else { return }
        let now = Date().timeIntervalSinceReferenceDate
        start = now
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.length + 0.05))
            if self.start == now { self.start = nil }
        }
    }

    func phase(_ t: Double, from start: Double, length: Double) -> CGFloat {
        let x = min(max((t - start) / length, 0), 1)
        let eased = x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2
        return CGFloat(-1 + 2.2 * eased)
    }
}

private struct MotionActiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False while the app is inactive or its window is hidden; looping effects pause.
    var motionActive: Bool {
        get { self[MotionActiveKey.self] }
        set { self[MotionActiveKey.self] = newValue }
    }
}

struct GlowDivider: View {
    var body: some View {
        Rectangle()
            .fill(LinearGradient(
                colors: [.clear, .white.opacity(0.22), Theme.glowPurple.opacity(0.35), .white.opacity(0.22), .clear],
                startPoint: .leading, endPoint: .trailing
            ))
            .frame(height: 1)
    }
}

struct HoverHighlight: View {
    let active: Bool
    var cornerRadius: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(LinearGradient(
                colors: [Theme.glowBlue.opacity(0.16), Theme.glowPurple.opacity(0.10)],
                startPoint: .leading, endPoint: .trailing
            ))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.10), lineWidth: 1)
            )
            .opacity(active ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: active)
    }
}

// MARK: - Button styles

extension ButtonStyle where Self == GlowButtonStyle {
    static var glow: GlowButtonStyle { GlowButtonStyle() }
}

extension ButtonStyle where Self == GlassButtonStyle {
    static var glassPill: GlassButtonStyle { GlassButtonStyle() }
}

/// Gradient capsule with a glossy top, a sweeping shine and a colored glow.
struct GlowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GlowButtonBody(configuration: configuration)
    }
}

private struct GlowButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.activeSection) private var section
    @State private var hover = false
    @State private var sweep = SweepTrigger()
    private var large: Bool { (controlSize == .large || controlSize == .extraLarge) }

    var body: some View {
        configuration.label
            .font(.system(size: large ? 14 : 12, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, large ? 18 : 12)
            .padding(.vertical, large ? 9 : 5)
            .background {
                ZStack {
                    Capsule().fill(section.buttonGradient)
                    Capsule().fill(LinearGradient(
                        colors: [.white.opacity(0.38), .white.opacity(0.0)],
                        startPoint: .top, endPoint: .center
                    ))
                    if isEnabled, let start = sweep.start {
                        Clock { t in
                            GeometryReader { geo in
                                LinearGradient(colors: [.clear, .white.opacity(0.5), .clear], startPoint: .leading, endPoint: .trailing)
                                    .frame(width: geo.size.width * 0.35)
                                    .offset(x: sweep.phase(t, from: start, length: SweepTrigger.length) * geo.size.width * 1.3)
                                    .blendMode(.plusLighter)
                            }
                        }
                        .clipShape(Capsule())
                    }
                    Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.8)
                }
            }
            .contentShape(Capsule())
            .shadow(color: section.glow.opacity(isEnabled ? (hover ? 0.75 : 0.45) : 0), radius: hover ? 16 : 10, y: 4)
            .scaleEffect(configuration.isPressed ? 0.94 : (hover && isEnabled ? 1.04 : 1))
            .saturation(isEnabled ? 1 : 0.1)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.spring(response: 0.28, dampingFraction: 0.6), value: configuration.isPressed)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hover)
            .onHover {
                hover = $0
                if $0 { sweep.fire() }
            }
    }
}

/// Translucent glass capsule for secondary actions.
struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GlassButtonBody(configuration: configuration)
    }
}

private struct GlassButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @State private var hover = false

    private var large: Bool { (controlSize == .large || controlSize == .extraLarge) }

    var body: some View {
        configuration.label
            .font(.system(size: large ? 13 : 12, weight: .medium, design: .rounded))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, large ? 16 : 10)
            .padding(.vertical, large ? 8 : 4)
            .background {
                Capsule().fill(LinearGradient(
                    colors: [
                        Color.white.opacity(hover ? 0.18 : 0.10),
                        Color.white.opacity(hover ? 0.10 : 0.05),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ))
            }
            .overlay(Capsule().strokeBorder(Theme.glassStroke, lineWidth: 0.8))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: hover)
            .onHover { hover = $0 }
    }
}

// MARK: - Section palettes

struct RGB: Equatable {
    var r: Double, g: Double, b: Double

    var color: Color { Color(red: r, green: g, blue: b) }

    func mix(_ other: RGB, _ t: Double) -> RGB {
        RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    func scaled(_ k: Double) -> RGB { RGB(r: r * k, g: g * k, b: b * k) }

    func plus(_ o: RGB) -> RGB { RGB(r: r + o.r, g: g + o.g, b: b + o.b) }
}

/// Three key colors the aurora, buttons and glows are built from.
struct AuroraPalette: Equatable {
    var primary: RGB
    var secondary: RGB
    var accent: RGB

    func mix(_ other: AuroraPalette, _ t: Double) -> AuroraPalette {
        AuroraPalette(
            primary: primary.mix(other.primary, t),
            secondary: secondary.mix(other.secondary, t),
            accent: accent.mix(other.accent, t)
        )
    }

    var colors: [Color] { [primary.color, secondary.color, accent.color] }
}

extension Section {
    var palette: AuroraPalette {
        switch self {
        case .smartCare:
            return AuroraPalette(primary: RGB(r: 0.30, g: 0.58, b: 1.0), secondary: RGB(r: 0.66, g: 0.40, b: 1.0), accent: RGB(r: 1.0, g: 0.36, b: 0.62))
        case .applications:
            return AuroraPalette(primary: RGB(r: 0.15, g: 0.75, b: 1.0), secondary: RGB(r: 0.20, g: 0.45, b: 1.0), accent: RGB(r: 0.20, g: 0.95, b: 0.85))
        case .performance:
            return AuroraPalette(primary: RGB(r: 1.0, g: 0.55, b: 0.20), secondary: RGB(r: 1.0, g: 0.28, b: 0.38), accent: RGB(r: 1.0, g: 0.80, b: 0.30))
        case .protection:
            return AuroraPalette(primary: RGB(r: 0.20, g: 0.90, b: 0.60), secondary: RGB(r: 0.10, g: 0.60, b: 0.75), accent: RGB(r: 0.55, g: 1.0, b: 0.45))
        case .myClutter:
            return AuroraPalette(primary: RGB(r: 1.0, g: 0.40, b: 0.72), secondary: RGB(r: 0.70, g: 0.32, b: 1.0), accent: RGB(r: 1.0, g: 0.55, b: 0.45))
        case .spaceLens:
            return AuroraPalette(primary: RGB(r: 0.42, g: 0.42, b: 1.0), secondary: RGB(r: 0.22, g: 0.82, b: 1.0), accent: RGB(r: 0.75, g: 0.45, b: 1.0))
        case .cloudCleanup:
            return AuroraPalette(primary: RGB(r: 0.45, g: 0.78, b: 1.0), secondary: RGB(r: 0.35, g: 0.48, b: 0.95), accent: RGB(r: 0.80, g: 0.70, b: 1.0))
        case .aiTools:
            return AuroraPalette(primary: RGB(r: 0.56, g: 0.36, b: 1.0), secondary: RGB(r: 0.96, g: 0.34, b: 0.70), accent: RGB(r: 0.25, g: 0.86, b: 1.0))
        case .assistant:
            return AuroraPalette(primary: RGB(r: 1.0, g: 0.48, b: 0.42), secondary: RGB(r: 0.95, g: 0.28, b: 0.72), accent: RGB(r: 1.0, g: 0.72, b: 0.40))
        }
    }

    var buttonGradient: LinearGradient {
        LinearGradient(colors: [palette.primary.color, palette.secondary.color], startPoint: .leading, endPoint: .trailing)
    }
}

private struct ActiveSectionKey: EnvironmentKey {
    static let defaultValue: Section = .smartCare
}

extension EnvironmentValues {
    /// The section on screen; buttons, glows and rings take their colors from it.
    var activeSection: Section {
        get { self[ActiveSectionKey.self] }
        set { self[ActiveSectionKey.self] = newValue }
    }
}

// MARK: - Aurora background

/// Drifting aurora behind the whole UI. Built from Core Animation layers so the
/// system's render server animates it: the app does no per-frame work at all.
struct AuroraBackground: NSViewRepresentable {
    var palette: AuroraPalette = Section.smartCare.palette
    @Environment(\.motionActive) private var motionActive

    func makeNSView(context: Context) -> AuroraLayerView {
        let view = AuroraLayerView()
        view.apply(palette: palette, animated: false)
        view.setRunning(motionActive)
        return view
    }

    func updateNSView(_ view: AuroraLayerView, context: Context) {
        view.apply(palette: palette, animated: true)
        view.setRunning(motionActive)
    }
}

final class AuroraLayerView: NSView {
    private let base = CAGradientLayer()
    private let vignette = CAGradientLayer()
    private var orbs: [CAGradientLayer] = []
    private var stars: [CALayer] = []
    private var palette: AuroraPalette?
    private var builtFor: CGSize = .zero

    /// (palette slot, peak alpha, size as a fraction of the larger window side, orbit period in seconds)
    /// Kept to 3 smooth low-frequency orbs at 1x layer scale & 20 Hz frame pacing so WindowServer
    /// reserves full GPU bandwidth for 120 Hz ProMotion scrolling and pointer hover.
    private let orbSpecs: [(Int, Double, CGFloat, Double)] = [
        (0, 0.44, 0.95, 52), (1, 0.40, 1.05, 64), (2, 0.32, 0.82, 44),
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        let rootLayer = CALayer()
        rootLayer.masksToBounds = true
        rootLayer.contentsScale = 1.0
        layer = rootLayer

        base.startPoint = CGPoint(x: 0.5, y: 1)
        base.endPoint = CGPoint(x: 0.5, y: 0)
        base.contentsScale = 1.0
        rootLayer.addSublayer(base)

        for _ in orbSpecs {
            let orb = CAGradientLayer()
            orb.type = .radial
            orb.startPoint = CGPoint(x: 0.5, y: 0.5)
            orb.endPoint = CGPoint(x: 1, y: 1)
            orb.locations = [0, 0.45, 1]
            orb.contentsScale = 1.0
            rootLayer.addSublayer(orb)
            orbs.append(orb)
        }

        var generator = SystemRandomNumberGenerator()
        for _ in 0..<28 {
            let star = CALayer()
            let r = CGFloat.random(in: 0.7...1.7, using: &generator)
            star.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)
            star.cornerRadius = r
            star.backgroundColor = NSColor.white.cgColor
            star.opacity = Float.random(in: 0.22...0.68, using: &generator)
            rootLayer.addSublayer(star)
            stars.append(star)
        }

        vignette.type = .radial
        vignette.startPoint = CGPoint(x: 0.5, y: 0.5)
        vignette.endPoint = CGPoint(x: 1.15, y: 1.15)
        vignette.colors = [NSColor.clear.cgColor, NSColor.black.withAlphaComponent(0.45).cgColor]
        vignette.locations = [0.35, 1]
        vignette.contentsScale = 1.0
        rootLayer.addSublayer(vignette)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard bounds.size != builtFor, bounds.width > 0, bounds.height > 0 else { return }
        builtFor = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base.frame = bounds
        vignette.frame = bounds
        layoutOrbs()
        layoutStars()
        CATransaction.commit()
    }

    private func layoutOrbs() {
        let side = max(bounds.width, bounds.height)
        for (index, orb) in orbs.enumerated() {
            let spec = orbSpecs[index]
            let size = side * spec.2
            orb.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            // Each orb drifts around its own slow ellipse.
            let phase = Double(index) * 1.9
            let center = CGPoint(
                x: bounds.width * (0.5 + 0.18 * CGFloat(cos(phase))),
                y: bounds.height * (0.5 + 0.16 * CGFloat(sin(phase)))
            )
            let rx = bounds.width * 0.30, ry = bounds.height * 0.28
            let path = CGPath(ellipseIn: CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2), transform: nil)
            orb.position = center
            let lowRate = CAFrameRateRange(minimum: 12, maximum: 24, preferred: 18)
            let drift = CAKeyframeAnimation(keyPath: "position")
            drift.path = path
            drift.duration = spec.3
            drift.calculationMode = .paced
            drift.repeatCount = .infinity
            drift.timeOffset = spec.3 * Double(index) / Double(orbs.count)
            drift.isRemovedOnCompletion = false
            drift.preferredFrameRateRange = lowRate
            orb.add(drift, forKey: "drift")

            let breathe = CABasicAnimation(keyPath: "transform.scale")
            breathe.fromValue = 0.92
            breathe.toValue = 1.10
            breathe.duration = spec.3 / 4
            breathe.autoreverses = true
            breathe.repeatCount = .infinity
            breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breathe.isRemovedOnCompletion = false
            breathe.preferredFrameRateRange = lowRate
            orb.add(breathe, forKey: "breathe")
        }
    }

    private func layoutStars() {
        let starRate = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 12)
        for star in stars {
            star.position = CGPoint(x: .random(in: 0...bounds.width), y: .random(in: 0...bounds.height))
            let twinkle = CABasicAnimation(keyPath: "opacity")
            twinkle.fromValue = 0.14
            twinkle.toValue = Float.random(in: 0.48...0.85)
            twinkle.duration = .random(in: 2.2...5.2)
            twinkle.autoreverses = true
            twinkle.repeatCount = .infinity
            twinkle.timeOffset = .random(in: 0...4)
            twinkle.isRemovedOnCompletion = false
            twinkle.preferredFrameRateRange = starRate
            star.add(twinkle, forKey: "twinkle")
        }
    }

    func apply(palette new: AuroraPalette, animated: Bool) {
        guard new != palette else { return }
        palette = new
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(1.1)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        let dark = RGB(r: 0.025, g: 0.025, b: 0.07)
        base.colors = [
            dark.plus(new.primary.scaled(0.10)).cg,
            dark.plus(new.secondary.scaled(0.16)).cg,
            dark.plus(new.accent.scaled(0.08)).cg,
        ]
        let slots = [
            new.primary, new.secondary, new.accent,
            new.primary.mix(new.accent, 0.5), new.secondary.mix(new.primary, 0.4), new.accent.mix(new.secondary, 0.5),
        ]
        for (index, orb) in orbs.enumerated() {
            let spec = orbSpecs[index]
            let color = slots[spec.0]
            orb.colors = [color.cg(alpha: spec.1), color.cg(alpha: spec.1 * 0.35), color.cg(alpha: 0)]
        }
        CATransaction.commit()
    }

    /// Pauses every layer animation in place (and resumes where it stopped).
    func setRunning(_ running: Bool) {
        layer?.setAnimationsRunning(running)
    }
}

extension CALayer {
    func setAnimationsRunning(_ running: Bool) {
        if running, speed == 0 {
            let paused = timeOffset
            speed = 1
            timeOffset = 0
            beginTime = 0
            beginTime = convertTime(CACurrentMediaTime(), from: nil) - paused
        } else if !running, speed != 0 {
            let now = convertTime(CACurrentMediaTime(), from: nil)
            speed = 0
            timeOffset = now
        }
    }
}

private extension RGB {
    var cg: CGColor { cg(alpha: 1) }
    func cg(alpha: Double) -> CGColor {
        CGColor(srgbRed: min(r, 1), green: min(g, 1), blue: min(b, 1), alpha: alpha)
    }
}

// MARK: - Press feedback

struct OrbPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

// MARK: - Progress ring

struct GlowRing: View {
    let progress: Double
    var size: CGFloat = 230
    var lineWidth: CGFloat = 16
    @Environment(\.activeSection) private var section

    var body: some View {
        let clamped = max(0.015, min(progress, 1))
        ZStack {
            // Outer dashed orbit (CoreAnimation GPU rotation — 0% main-thread CPU)
            SpinningDashedOrbit(diameter: size + 46, period: 30)
                .frame(width: size + 50, height: size + 50)

            // Glass track
            Circle()
                .stroke(Color.white.opacity(0.07), lineWidth: lineWidth)
                .frame(width: size, height: size)
            Circle()
                .stroke(Theme.glassStroke, lineWidth: 0.8)
                .frame(width: size + lineWidth, height: size + lineWidth)
            Circle()
                .stroke(Theme.glassStroke, lineWidth: 0.8)
                .frame(width: size - lineWidth, height: size - lineWidth)

            // Glow copy
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(AngularGradient(colors: section.palette.colors + [section.palette.primary.color], center: .center), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .frame(width: size, height: size)
                .rotationEffect(.degrees(-90))
                .blur(radius: 14)
                .opacity(0.9)

            // Main arc
            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    AngularGradient(colors: section.palette.colors, center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * clamped)),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .frame(width: size, height: size)
                .rotationEffect(.degrees(-90))

            // Glowing head
            Circle()
                .fill(.white)
                .frame(width: lineWidth * 0.6, height: lineWidth * 0.6)
                .shadow(color: .white, radius: 6)
                .shadow(color: section.palette.accent.color, radius: 12)
                .offset(y: -size / 2)
                .rotationEffect(.degrees(360 * clamped))
        }
        .animation(.easeInOut(duration: 0.3), value: progress)
    }
}

private struct SpinningDashedOrbit: NSViewRepresentable {
    let diameter: CGFloat
    let period: Double
    @Environment(\.motionActive) private var motionActive

    func makeNSView(context: Context) -> SpinningDashedOrbitNSView {
        SpinningDashedOrbitNSView(diameter: diameter, period: period)
    }

    func updateNSView(_ view: SpinningDashedOrbitNSView, context: Context) {
        view.setRunning(motionActive)
    }
}

final class SpinningDashedOrbitNSView: NSView {
    private let ring = CAShapeLayer()
    private let diameter: CGFloat
    private let period: Double

    init(diameter: CGFloat, period: Double) {
        self.diameter = diameter
        self.period = period
        super.init(frame: .zero)
        wantsLayer = true
        ring.fillColor = nil
        ring.strokeColor = NSColor.white.withAlphaComponent(0.25).cgColor
        ring.lineWidth = 1.2
        ring.lineDashPattern = [2, 7]
        layer?.addSublayer(ring)

        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0.0
        spin.toValue = Double.pi * 2.0
        spin.duration = period
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        spin.preferredFrameRateRange = CAFrameRateRange(minimum: 12, maximum: 24, preferred: 18)
        ring.add(spin, forKey: "spin")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        ring.position = CGPoint(x: bounds.midX, y: bounds.midY)
        ring.path = CGPath(ellipseIn: ring.bounds, transform: nil)
        CATransaction.commit()
    }

    func setRunning(_ running: Bool) {
        layer?.setAnimationsRunning(running)
    }
}

// MARK: - Success burst

struct SuccessBadge: View {
    var systemImage: String = "checkmark"
    var size: CGFloat = 150
    @State private var pop = false
    @State private var burstStart = Date()

    var body: some View {
        ZStack {
            ConfettiBurst(start: burstStart)
                .frame(width: size * 3.2, height: size * 3.2)
            Circle()
                .fill(Theme.angular)
                .frame(width: size, height: size)
                .blur(radius: 36)
                .opacity(0.8)
            Circle()
                .fill(Theme.accent)
                .frame(width: size, height: size)
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.5), .clear], center: UnitPoint(x: 0.3, y: 0.2), startRadius: 0, endRadius: size * 0.6))
                .frame(width: size, height: size)
            Circle()
                .strokeBorder(.white.opacity(0.5), lineWidth: 1.5)
                .frame(width: size, height: size)
            Image(systemName: systemImage)
                .font(.system(size: size * (systemImage == "checkmark" ? 0.42 : 0.36), weight: .heavy))
                .foregroundStyle(.white)
                .symbolEffect(.bounce, value: pop)
        }
        .frame(width: size * 1.4, height: size * 1.4)
        .scaleEffect(pop ? 1 : 0.3)
        .opacity(pop ? 1 : 0)
        .onAppear {
            burstStart = Date()
            withAnimation(.spring(response: 0.55, dampingFraction: 0.55)) { pop = true }
        }
    }
}

private struct ConfettiBurst: View {
    let start: Date
    private let count = 90
    @State private var finished = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: finished)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            Canvas { context, size in
                guard elapsed < 3.2 else { return }
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let colors: [Color] = [Theme.glowBlue, Theme.glowPurple, Theme.glowPink, Theme.glowCyan, .white, .yellow]
                for i in 0..<count {
                    let seed = Double(i) * 7.31
                    let angle = Double(i) / Double(count) * .pi * 2 + sin(seed) * 0.4
                    let speed = 160 + abs(sin(seed * 2.3)) * 220
                    let tt = min(elapsed, 3.2)
                    let decay = 1 - exp(-tt * 2.6)
                    let dist = speed * decay
                    let gravity = 60 * tt * tt
                    let x = center.x + cos(angle) * dist
                    let y = center.y + sin(angle) * dist + gravity
                    let alpha = max(0, 1 - tt / 3.0)
                    let w = 3 + abs(sin(seed)) * 5
                    var piece = context
                    piece.opacity = alpha
                    piece.translateBy(x: x, y: y)
                    piece.rotate(by: .radians(tt * (4 + sin(seed) * 6)))
                    piece.fill(
                        Path(roundedRect: CGRect(x: -w / 2, y: -w / 4, width: w, height: w / 2), cornerRadius: 1),
                        with: .color(colors[i % colors.count])
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .task(id: start) {
            finished = false
            try? await Task.sleep(for: .seconds(3.25))
            finished = true
        }
    }
}

/// Drags the window from empty background. It sits behind all content, so it
/// only receives a mouse-down when SwiftUI found nothing in front of it at the
/// moment of the click. (AppKit's `isMovableByWindowBackground` instead relies on
/// draggable regions SwiftUI refreshes lazily, which swallowed clicks on rows
/// until the mouse had moved over them.)
private struct WindowDragEnabler: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragView { WindowDragView() }
    func updateNSView(_ nsView: WindowDragView, context: Context) {}
}

final class WindowDragView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.isMovableByWindowBackground = false
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.performZoom(nil)
        } else {
            window?.performDrag(with: event)
        }
    }
}

// MARK: - Render isolation

/// Lightweight render container. Avoids nested `NSHostingView` instances, which on
/// macOS 15+ / 26 trigger `needsUpdateConstraints` and `CoreAutoLayout` (`NSISEngine`)
/// full-window passes on every `TimelineView` tick.
struct Isolated<Content: View>: View {
    var interactive = true
    let content: Content

    init(interactive: Bool = false, @ViewBuilder _ content: () -> Content) {
        self.interactive = interactive
        self.content = content()
    }

    var body: some View {
        content
            .allowsHitTesting(interactive)
    }
}

// MARK: - Checkboxes

/// High-contrast glass checkbox: a bright outlined ring when off, a glowing
/// section-gradient disc with a bold white check when on.
struct GlassCheck: View {
    var isOn: Bool
    var size: CGFloat = 20
    var rounded = true
    @Environment(\.activeSection) private var section

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: rounded ? size / 2 : size * 0.28, style: .continuous)
    }

    var body: some View {
        ZStack {
            shape
                .fill(isOn ? AnyShapeStyle(section.buttonGradient) : AnyShapeStyle(Color.white.opacity(0.10)))
            shape
                .strokeBorder(isOn ? Color.white.opacity(0.75) : Color.white.opacity(0.70), lineWidth: isOn ? 1 : 1.6)
            if isOn {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.55, weight: .black))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.3), radius: 1, y: 1)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: isOn ? section.glow.opacity(0.7) : .black.opacity(0.25), radius: isOn ? 6 : 2)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: isOn)
    }
}

/// Toggle style that swaps the faint system checkbox for `GlassCheck`.
struct GlassCheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 8) {
                GlassCheck(isOn: configuration.isOn, size: 18, rounded: false)
                configuration.label
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension ToggleStyle where Self == GlassCheckboxToggleStyle {
    static var glassCheck: GlassCheckboxToggleStyle { GlassCheckboxToggleStyle() }
}
