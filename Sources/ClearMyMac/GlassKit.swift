import AppKit
import SwiftUI

// MARK: - Palette

extension Theme {
    static let glowBlue = Color(red: 0.30, green: 0.58, blue: 1.00)
    static let glowPurple = Color(red: 0.62, green: 0.42, blue: 0.98)
    static let glowPink = Color(red: 0.94, green: 0.38, blue: 0.60)
    static let glowCyan = Color(red: 0.24, green: 0.84, blue: 0.98)

    static let angular = AngularGradient(
        colors: [glowBlue, glowPurple, glowPink, glowCyan, glowBlue],
        center: .center
    )

    static let glassStroke = LinearGradient(
        colors: [.white.opacity(0.42), .white.opacity(0.12), .white.opacity(0.04), .white.opacity(0.20)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Subtle pearlescent white gradient for hero titles.
    static let textGradient = LinearGradient(
        colors: [.white, Color(red: 0.88, green: 0.91, blue: 1.0)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

extension Section {
    /// Rich jewel-tone gradients per tool.
    var gradient: LinearGradient {
        let colors: [Color]
        switch self {
        case .smartCare:
            colors = [Color(red: 0.28, green: 0.58, blue: 1.00), Color(red: 0.58, green: 0.40, blue: 0.98)]
        case .aiTools:
            colors = [Color(red: 0.56, green: 0.40, blue: 0.98), Color(red: 0.88, green: 0.36, blue: 0.66)]
        case .applications:
            colors = [Color(red: 0.18, green: 0.76, blue: 0.96), Color(red: 0.22, green: 0.50, blue: 0.98)]
        case .spaceLens:
            colors = [Color(red: 0.38, green: 0.48, blue: 0.98), Color(red: 0.22, green: 0.82, blue: 0.96)]
        case .myClutter:
            colors = [Color(red: 0.92, green: 0.44, blue: 0.66), Color(red: 0.66, green: 0.38, blue: 0.96)]
        case .cloudCleanup:
            colors = [Color(red: 0.40, green: 0.76, blue: 0.98), Color(red: 0.34, green: 0.50, blue: 0.95)]
        case .performance:
            colors = [Color(red: 0.98, green: 0.58, blue: 0.22), Color(red: 0.94, green: 0.34, blue: 0.42)]
        case .protection:
            colors = [Color(red: 0.22, green: 0.86, blue: 0.60), Color(red: 0.12, green: 0.60, blue: 0.76)]
        case .assistant:
            colors = [Color(red: 0.44, green: 0.54, blue: 0.98), Color(red: 0.72, green: 0.42, blue: 0.96)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var glow: Color {
        switch self {
        case .smartCare: return Color(red: 0.48, green: 0.46, blue: 0.98)
        case .aiTools: return Color(red: 0.68, green: 0.42, blue: 0.98)
        case .applications: return Color(red: 0.20, green: 0.65, blue: 0.98)
        case .spaceLens: return Color(red: 0.32, green: 0.66, blue: 0.98)
        case .myClutter: return Color(red: 0.88, green: 0.42, blue: 0.66)
        case .cloudCleanup: return Color(red: 0.38, green: 0.68, blue: 0.98)
        case .performance: return Color(red: 0.96, green: 0.48, blue: 0.28)
        case .protection: return Color(red: 0.20, green: 0.82, blue: 0.62)
        case .assistant: return Color(red: 0.56, green: 0.48, blue: 0.98)
        }
    }
}

// MARK: - Liquid glass with a material fallback

extension View {
    /// Real Liquid Glass on macOS 26+, frosted ultraThinMaterial on older macOS.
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

    /// Frosted translucent card with a specular rim and subtle section-tinted hover glow.
    /// Avoids `.compositingGroup()` offscreen buffers so 500-row lists scroll at 120 Hz.
    func glassCard(cornerRadius: CGFloat = 16, glow: Color? = nil) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius, glowOverride: glow))
    }

    /// Translucent strip for footers and toolbars inside a section.
    func glassBar() -> some View {
        background {
            ZStack(alignment: .top) {
                Rectangle().fill(Color.black.opacity(0.30))
                Rectangle().fill(LinearGradient(
                    colors: [Color.white.opacity(0.08), Color.white.opacity(0.03)],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                GlowDivider()
            }
        }
    }

    /// Lets the window be dragged by any non-interactive area.
    func draggableWindowBackground() -> some View {
        background(WindowDragEnabler())
    }

    /// Smooth spring fade + gentle lift when views appear.
    func entrance(delay: Double = 0) -> some View {
        modifier(EntranceModifier(delay: delay))
    }

    func shimmering(active: Bool = true, duration: Double = 2.8) -> some View {
        self
    }
}

struct GlassCard: ViewModifier {
    let cornerRadius: CGFloat
    let glowOverride: Color?
    @Environment(\.activeSection) private var activeSection
    private var glow: Color { glowOverride ?? activeSection.glow }
    @State private var hover = false
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .foregroundStyle(.white)
            .background {
                ZStack {
                    shape.fill(LinearGradient(
                        colors: contrast == .increased
                            ? [Color.black.opacity(0.42), Color.black.opacity(0.36)]
                            : [Color.white.opacity(0.115), Color.white.opacity(0.048)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                    if hover {
                        shape.fill(LinearGradient(
                            colors: [glow.opacity(0.22), glow.opacity(0.06), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                    }
                }
            }
            .overlay {
                shape
                    .strokeBorder(
                        contrast == .increased
                            ? AnyShapeStyle(hover ? glow : Color.white.opacity(0.7))
                            : (hover ? AnyShapeStyle(glow.opacity(0.55)) : AnyShapeStyle(Theme.glassStroke)),
                        lineWidth: contrast == .increased ? 1.5 : 1
                    )
                    .allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.16), value: hover)
            .onHover { hover = $0 }
    }
}

struct EntranceModifier: ViewModifier {
    let delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 9)
            .onAppear {
                if DemoMode.snapshotPath != nil || reduceMotion {
                    shown = true
                    return
                }
                let cappedDelay = min(delay, 0.16)
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86).delay(cappedDelay)) {
                    shown = true
                }
            }
    }
}

/// Seconds since a fixed epoch, for clock-driven looping effects.
struct Clock<Content: View>: View {
    var fps: Double = 30
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.motionActive) private var motionActive

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / fps, paused: !motionActive)) { timeline in
            content(timeline.date.timeIntervalSinceReferenceDate)
        }
    }
}

/// A subtle one-shot specular reflection sweep on primary CTA hover.
@Observable
final class SweepTrigger {
    static let length = 0.85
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
                colors: [.clear, .white.opacity(0.20), Theme.glowPurple.opacity(0.30), .white.opacity(0.20), .clear],
                startPoint: .leading,
                endPoint: .trailing
            ))
            .frame(height: 1)
    }
}

struct HoverHighlight: View {
    let active: Bool
    var cornerRadius: CGFloat = 10

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(LinearGradient(
                colors: [Theme.glowBlue.opacity(0.15), Theme.glowPurple.opacity(0.09)],
                startPoint: .leading,
                endPoint: .trailing
            ))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.10), lineWidth: 1)
            )
            .opacity(active ? 1 : 0)
            .animation(.easeOut(duration: 0.14), value: active)
    }
}

// MARK: - Button styles

extension ButtonStyle where Self == GlowButtonStyle {
    static var glow: GlowButtonStyle { GlowButtonStyle() }
}

extension ButtonStyle where Self == GlassButtonStyle {
    static var glassPill: GlassButtonStyle { GlassButtonStyle() }
}

/// Luminous gradient capsule with restrained top rim, subtle hover lift, and soft glow.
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
    private var large: Bool { controlSize == .large || controlSize == .extraLarge }

    var body: some View {
        configuration.label
            .font(.system(size: large ? 13.5 : 12, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, large ? 18 : 13)
            .padding(.vertical, large ? 9 : 5.5)
            .background {
                ZStack {
                    Capsule().fill(section.buttonGradient)
                    Capsule().fill(LinearGradient(
                        colors: [.white.opacity(0.22), .white.opacity(0.0)],
                        startPoint: .top, endPoint: .center
                    ))
                    if isEnabled, let start = sweep.start {
                        Clock { t in
                            GeometryReader { geo in
                                LinearGradient(colors: [.clear, .white.opacity(0.24), .clear], startPoint: .leading, endPoint: .trailing)
                                    .frame(width: geo.size.width * 0.35)
                                    .offset(x: sweep.phase(t, from: start, length: SweepTrigger.length) * geo.size.width * 1.3)
                                    .blendMode(.plusLighter)
                            }
                        }
                        .clipShape(Capsule())
                    }
                    Capsule().strokeBorder(.white.opacity(0.30), lineWidth: 0.8)
                }
            }
            .contentShape(Capsule())
            .shadow(color: section.glow.opacity(isEnabled ? (hover ? 0.55 : 0.32) : 0), radius: hover ? 14 : 8, y: 3)
            .scaleEffect(configuration.isPressed ? 0.96 : (hover && isEnabled ? 1.025 : 1))
            .saturation(isEnabled ? 1 : 0.15)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.spring(response: 0.26, dampingFraction: 0.68), value: configuration.isPressed)
            .animation(.spring(response: 0.28, dampingFraction: 0.74), value: hover)
            .onHover {
                hover = $0
                if $0 { sweep.fire() }
            }
    }
}

/// Translucent frosted glass capsule for secondary actions.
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

    private var large: Bool { controlSize == .large || controlSize == .extraLarge }

    var body: some View {
        configuration.label
            .font(.system(size: large ? 13 : 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.94))
            .lineLimit(1)
            .padding(.horizontal, large ? 16 : 11)
            .padding(.vertical, large ? 8 : 5)
            .background {
                Capsule().fill(LinearGradient(
                    colors: [
                        Color.white.opacity(hover ? 0.17 : 0.10),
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
            .animation(.easeOut(duration: 0.14), value: hover)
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
            return AuroraPalette(primary: RGB(r: 0.26, g: 0.54, b: 0.98), secondary: RGB(r: 0.56, g: 0.36, b: 0.96), accent: RGB(r: 0.84, g: 0.34, b: 0.62))
        case .aiTools:
            return AuroraPalette(primary: RGB(r: 0.52, g: 0.36, b: 0.96), secondary: RGB(r: 0.84, g: 0.34, b: 0.66), accent: RGB(r: 0.24, g: 0.78, b: 0.96))
        case .applications:
            return AuroraPalette(primary: RGB(r: 0.15, g: 0.72, b: 0.96), secondary: RGB(r: 0.20, g: 0.44, b: 0.96), accent: RGB(r: 0.20, g: 0.88, b: 0.82))
        case .spaceLens:
            return AuroraPalette(primary: RGB(r: 0.38, g: 0.44, b: 0.96), secondary: RGB(r: 0.20, g: 0.78, b: 0.96), accent: RGB(r: 0.64, g: 0.44, b: 0.96))
        case .myClutter:
            return AuroraPalette(primary: RGB(r: 0.88, g: 0.40, b: 0.66), secondary: RGB(r: 0.62, g: 0.32, b: 0.94), accent: RGB(r: 0.94, g: 0.52, b: 0.44))
        case .cloudCleanup:
            return AuroraPalette(primary: RGB(r: 0.40, g: 0.74, b: 0.98), secondary: RGB(r: 0.32, g: 0.46, b: 0.92), accent: RGB(r: 0.70, g: 0.64, b: 0.98))
        case .performance:
            return AuroraPalette(primary: RGB(r: 0.94, g: 0.52, b: 0.20), secondary: RGB(r: 0.90, g: 0.28, b: 0.38), accent: RGB(r: 0.96, g: 0.74, b: 0.30))
        case .protection:
            return AuroraPalette(primary: RGB(r: 0.18, g: 0.84, b: 0.58), secondary: RGB(r: 0.10, g: 0.56, b: 0.72), accent: RGB(r: 0.46, g: 0.92, b: 0.52))
        case .assistant:
            return AuroraPalette(primary: RGB(r: 0.38, g: 0.48, b: 0.96), secondary: RGB(r: 0.68, g: 0.36, b: 0.92), accent: RGB(r: 0.30, g: 0.78, b: 0.94))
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

// MARK: - Ambient Aurora Backdrop (CoreAnimation / WindowServer — 0% app CPU, zero starfield clutter)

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
    private var palette: AuroraPalette?
    private var builtFor: CGSize = .zero

    /// Smooth, silky ambient orbs (no outer-space starfield dots) animated by WindowServer at 18 Hz.
    private let orbSpecs: [(Int, Double, CGFloat, Double)] = [
        (0, 0.38, 0.96, 54),
        (1, 0.34, 1.06, 66),
        (2, 0.26, 0.84, 46),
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
            orb.locations = [0, 0.46, 1]
            orb.contentsScale = 1.0
            rootLayer.addSublayer(orb)
            orbs.append(orb)
        }

        vignette.type = .radial
        vignette.startPoint = CGPoint(x: 0.5, y: 0.5)
        vignette.endPoint = CGPoint(x: 1.15, y: 1.15)
        vignette.colors = [NSColor.clear.cgColor, NSColor.black.withAlphaComponent(0.42).cgColor]
        vignette.locations = [0.38, 1]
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
        CATransaction.commit()
    }

    private func layoutOrbs() {
        let side = max(bounds.width, bounds.height)
        for (index, orb) in orbs.enumerated() {
            let spec = orbSpecs[index]
            let size = side * spec.2
            orb.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            let phase = Double(index) * 1.9
            let center = CGPoint(
                x: bounds.width * (0.5 + 0.18 * CGFloat(cos(phase))),
                y: bounds.height * (0.5 + 0.16 * CGFloat(sin(phase)))
            )
            let rx = bounds.width * 0.28, ry = bounds.height * 0.26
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
            breathe.fromValue = 0.93
            breathe.toValue = 1.08
            breathe.duration = spec.3 / 4
            breathe.autoreverses = true
            breathe.repeatCount = .infinity
            breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breathe.isRemovedOnCompletion = false
            breathe.preferredFrameRateRange = lowRate
            orb.add(breathe, forKey: "breathe")
        }
    }

    func apply(palette new: AuroraPalette, animated: Bool) {
        guard new != palette else { return }
        palette = new
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.85)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        let dark = RGB(r: 0.032, g: 0.034, b: 0.082)
        base.colors = [
            dark.plus(new.primary.scaled(0.11)).cg,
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
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.60), value: configuration.isPressed)
    }
}

// MARK: - Progress ring

struct GlowRing: View {
    let progress: Double
    var size: CGFloat = 230
    var lineWidth: CGFloat = 15
    @Environment(\.activeSection) private var section

    var body: some View {
        let clamped = max(0.015, min(progress, 1))
        ZStack {
            SpinningDashedOrbit(diameter: size + 46, period: 30)
                .frame(width: size + 50, height: size + 50)

            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: lineWidth)
                .frame(width: size, height: size)
            Circle()
                .stroke(Theme.glassStroke, lineWidth: 0.8)
                .frame(width: size + lineWidth, height: size + lineWidth)
            Circle()
                .stroke(Theme.glassStroke, lineWidth: 0.8)
                .frame(width: size - lineWidth, height: size - lineWidth)

            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    AngularGradient(colors: section.palette.colors + [section.palette.primary.color], center: .center),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .frame(width: size, height: size)
                .rotationEffect(.degrees(-90))
                .blur(radius: 12)
                .opacity(0.8)

            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    AngularGradient(colors: section.palette.colors, center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * clamped)),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .frame(width: size, height: size)
                .rotationEffect(.degrees(-90))

            Circle()
                .fill(.white)
                .frame(width: lineWidth * 0.58, height: lineWidth * 0.58)
                .shadow(color: .white.opacity(0.9), radius: 5)
                .shadow(color: section.palette.accent.color, radius: 10)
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
        ring.strokeColor = NSColor.white.withAlphaComponent(0.22).cgColor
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

// MARK: - Success celebration badge (spring pop + tasteful section-palette sparkle halo)

struct SuccessBadge: View {
    var systemImage: String = "checkmark"
    var size: CGFloat = 136
    @Environment(\.activeSection) private var section
    @State private var pop = false
    @State private var burstStart = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if !reduceMotion {
                SparkleHaloBurst(start: burstStart, palette: section.palette.colors)
                    .frame(width: size * 2.6, height: size * 2.6)
            }
            Circle()
                .fill(section.gradient)
                .frame(width: size, height: size)
                .blur(radius: 30)
                .opacity(0.65)
            Circle()
                .fill(section.gradient)
                .frame(width: size, height: size)
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.42), .clear], center: UnitPoint(x: 0.3, y: 0.2), startRadius: 0, endRadius: size * 0.6))
                .frame(width: size, height: size)
            Circle()
                .strokeBorder(.white.opacity(0.45), lineWidth: 1.4)
                .frame(width: size, height: size)
            Image(systemName: systemImage)
                .font(.system(size: size * (systemImage == "checkmark" ? 0.40 : 0.35), weight: .bold))
                .foregroundStyle(.white)
                .symbolEffect(.bounce, value: pop)
        }
        .frame(width: size * 1.4, height: size * 1.4)
        .scaleEffect(pop ? 1 : 0.35)
        .opacity(pop ? 1 : 0)
        .onAppear {
            burstStart = Date()
            if reduceMotion {
                pop = true
            } else {
                withAnimation(.spring(response: 0.50, dampingFraction: 0.62)) { pop = true }
            }
        }
    }
}

private struct SparkleHaloBurst: View {
    let start: Date
    let palette: [Color]
    private let count = 24
    @State private var finished = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: finished)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(start)
            Canvas { context, size in
                guard elapsed < 2.2 else { return }
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let colors = palette + [.white]
                for i in 0..<count {
                    let seed = Double(i) * 5.17
                    let angle = Double(i) / Double(count) * .pi * 2 + sin(seed) * 0.25
                    let speed = 115 + abs(sin(seed * 1.9)) * 95
                    let tt = min(elapsed, 2.2)
                    let decay = 1 - exp(-tt * 3.1)
                    let dist = speed * decay
                    let x = center.x + cos(angle) * dist
                    let y = center.y + sin(angle) * dist
                    let alpha = max(0, 1 - tt / 2.1)
                    let r = 2.0 + abs(sin(seed)) * 2.2
                    var dot = context
                    dot.opacity = alpha * 0.85
                    dot.fill(
                        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                        with: .color(colors[i % colors.count])
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .task(id: start) {
            finished = false
            try? await Task.sleep(for: .seconds(2.25))
            finished = true
        }
    }
}

// MARK: - Window drag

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

struct GlassCheck: View {
    var isOn: Bool
    var size: CGFloat = 20
    var rounded = true
    @Environment(\.activeSection) private var section
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    private var highContrast: Bool { contrast == .increased }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: rounded ? size / 2 : size * 0.28, style: .continuous)
    }

    var body: some View {
        ZStack {
            shape
                .fill(isOn ? AnyShapeStyle(section.buttonGradient) : AnyShapeStyle(Color.white.opacity(0.09)))
            shape
                .strokeBorder(
                    isOn ? Color.white.opacity(highContrast ? 1 : 0.75) : Color.white.opacity(highContrast ? 0.95 : 0.55),
                    lineWidth: isOn ? (highContrast ? 1.6 : 1) : (highContrast ? 2 : 1.4)
                )
            if isOn {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.52, weight: .bold))
                    .foregroundStyle(.white)
                    .transition(.scale(scale: 0.35).combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: isOn ? section.glow.opacity(0.50) : .clear, radius: isOn ? 5 : 0)
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.65), value: isOn)
        // The owning row / toggle announces the checked state; the glyph itself is decorative.
        .accessibilityHidden(true)
    }
}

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
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(Text(verbatim: AppLocalizer.shared.tr(configuration.isOn ? "Selected" : "Not selected")))
    }
}

extension ToggleStyle where Self == GlassCheckboxToggleStyle {
    static var glassCheck: GlassCheckboxToggleStyle { GlassCheckboxToggleStyle() }
}
