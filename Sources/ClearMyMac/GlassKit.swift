import AppKit
import SwiftUI

// MARK: - Palette

extension Theme {
    static let glowBlue = Color(red: 0.32, green: 0.54, blue: 0.98)
    static let glowPurple = Color(red: 0.52, green: 0.44, blue: 0.96)
    static let glowPink = Color(red: 0.90, green: 0.38, blue: 0.56)
    static let glowCyan = Color(red: 0.24, green: 0.76, blue: 0.92)

    static let angular = AngularGradient(
        colors: [glowBlue, glowPurple, glowCyan, glowBlue],
        center: .center
    )

    static let glassStroke = LinearGradient(
        colors: [.white.opacity(0.11), .white.opacity(0.07)],
        startPoint: .top,
        endPoint: .bottom
    )

    /// Crisp high-contrast white headers (no candy tinting).
    static let textGradient = LinearGradient(
        colors: [Color.white.opacity(0.97), Color.white.opacity(0.93)],
        startPoint: .top,
        endPoint: .bottom
    )
}

extension Section {
    /// Clean single-family gradient for section badges and primary actions.
    var gradient: LinearGradient {
        let c = glow
        return LinearGradient(
            colors: [c, c.opacity(0.82)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var glow: Color {
        switch self {
        case .smartCare: return Color(red: 0.34, green: 0.52, blue: 0.98)
        case .aiTools: return Color(red: 0.54, green: 0.44, blue: 0.96)
        case .applications: return Color(red: 0.22, green: 0.62, blue: 0.96)
        case .spaceLens: return Color(red: 0.32, green: 0.58, blue: 0.94)
        case .myClutter: return Color(red: 0.82, green: 0.46, blue: 0.34)
        case .cloudCleanup: return Color(red: 0.26, green: 0.68, blue: 0.88)
        case .performance: return Color(red: 0.90, green: 0.54, blue: 0.24)
        case .protection: return Color(red: 0.20, green: 0.72, blue: 0.54)
        case .assistant: return Color(red: 0.46, green: 0.52, blue: 0.94)
        }
    }
}

// MARK: - Surface & Glass Modifiers

extension View {
    /// Subtle translucent pill/bar background without heavy per-control backdrop passes.
    @ViewBuilder
    func liquidGlass<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        self.background {
            shape.fill(Color.white.opacity(0.045))
        }
    }

    /// Clean, zero-offscreen-shadow native card surface for 120 Hz list scrolling.
    func glassCard(cornerRadius: CGFloat = 12, glow: Color? = nil) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius, glowOverride: glow))
    }

    /// Crisp bottom/top action bar with a 1px hairline border.
    func glassBar() -> some View {
        background {
            ZStack(alignment: .top) {
                Rectangle().fill(Color(red: 0.058, green: 0.062, blue: 0.084).opacity(0.96))
                GlowDivider()
            }
        }
    }

    /// Lets the window be dragged by non-interactive background areas.
    func draggableWindowBackground() -> some View {
        background(WindowDragEnabler())
    }

    /// Subtle, fast appearance without bounce or blur.
    func entrance(delay: Double = 0) -> some View {
        self
    }

    func shimmering(active: Bool = true, duration: Double = 2.8) -> some View {
        self
    }
}

struct GlassCard: ViewModifier {
    let cornerRadius: CGFloat
    let glowOverride: Color?
    @State private var hover = false

    func body(content: Content) -> some View {
        let r = min(cornerRadius, 12)
        let shape = RoundedRectangle(cornerRadius: r, style: .continuous)
        content
            .foregroundStyle(Theme.textPrimary)
            .background {
                shape.fill(hover ? Theme.cardHoverBg : Theme.cardBg)
            }
            .overlay {
                shape
                    .strokeBorder(Color.white.opacity(hover ? 0.13 : 0.075), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .onHover { hover = $0 }
    }
}

struct Clock<Content: View>: View {
    var fps: Double = 24
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.motionActive) private var motionActive

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / fps, paused: !motionActive)) { timeline in
            content(timeline.date.timeIntervalSinceReferenceDate)
        }
    }
}

private struct MotionActiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var motionActive: Bool {
        get { self[MotionActiveKey.self] }
        set { self[MotionActiveKey.self] = newValue }
    }
}

struct GlowDivider: View {
    var body: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 1)
    }
}

struct HoverHighlight: View {
    let active: Bool
    var cornerRadius: CGFloat = 7

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(active ? Color.white.opacity(0.055) : Color.clear)
    }
}

// MARK: - Button Styles (Native macOS Geometry)

extension ButtonStyle where Self == GlowButtonStyle {
    static var glow: GlowButtonStyle { GlowButtonStyle() }
}

extension ButtonStyle where Self == GlassButtonStyle {
    static var glassPill: GlassButtonStyle { GlassButtonStyle() }
}

/// Crisp native primary button (rounded-8 rect, clean fill, subtle top specular hairline, no neon glow).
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
    private var large: Bool { controlSize == .large || controlSize == .extraLarge }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: large ? 8 : 6, style: .continuous)
        configuration.label
            .font(.system(size: large ? 13 : 12, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, large ? 14 : 10)
            .padding(.vertical, large ? 7 : 4)
            .background {
                shape
                    .fill(section.glow)
                    .brightness(configuration.isPressed ? -0.06 : (hover && isEnabled ? 0.06 : 0))
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.28), .white.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.42)
            .onHover { hover = $0 }
    }
}

/// Subtle native secondary button.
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
        let shape = RoundedRectangle(cornerRadius: large ? 8 : 6, style: .continuous)
        configuration.label
            .font(.system(size: large ? 13 : 12, weight: .medium))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .padding(.horizontal, large ? 12 : 9)
            .padding(.vertical, large ? 7 : 4)
            .background {
                shape.fill(Color.white.opacity(configuration.isPressed ? 0.04 : (hover ? 0.10 : 0.06)))
            }
            .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.42)
            .onHover { hover = $0 }
    }
}

// MARK: - Section Palettes

struct RGB: Equatable {
    var r: Double, g: Double, b: Double

    var color: Color { Color(red: r, green: g, blue: b) }

    func mix(_ other: RGB, _ t: Double) -> RGB {
        RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    func scaled(_ k: Double) -> RGB { RGB(r: r * k, g: g * k, b: b * k) }
    func plus(_ o: RGB) -> RGB { RGB(r: r + o.r, g: g + o.g, b: b + o.b) }
}

struct AuroraPalette: Equatable {
    var primary: RGB
    var secondary: RGB
    var accent: RGB

    var colors: [Color] { [primary.color, secondary.color, accent.color] }
}

extension Section {
    var palette: AuroraPalette {
        switch self {
        case .smartCare:
            return AuroraPalette(primary: RGB(r: 0.34, g: 0.52, b: 0.98), secondary: RGB(r: 0.46, g: 0.44, b: 0.96), accent: RGB(r: 0.30, g: 0.68, b: 0.96))
        case .aiTools:
            return AuroraPalette(primary: RGB(r: 0.54, g: 0.44, b: 0.96), secondary: RGB(r: 0.40, g: 0.50, b: 0.96), accent: RGB(r: 0.30, g: 0.72, b: 0.94))
        case .applications:
            return AuroraPalette(primary: RGB(r: 0.22, g: 0.62, b: 0.96), secondary: RGB(r: 0.24, g: 0.48, b: 0.92), accent: RGB(r: 0.24, g: 0.78, b: 0.86))
        case .spaceLens:
            return AuroraPalette(primary: RGB(r: 0.32, g: 0.58, b: 0.94), secondary: RGB(r: 0.24, g: 0.72, b: 0.92), accent: RGB(r: 0.52, g: 0.48, b: 0.94))
        case .myClutter:
            return AuroraPalette(primary: RGB(r: 0.82, g: 0.46, b: 0.34), secondary: RGB(r: 0.72, g: 0.38, b: 0.48), accent: RGB(r: 0.90, g: 0.62, b: 0.34))
        case .cloudCleanup:
            return AuroraPalette(primary: RGB(r: 0.26, g: 0.68, b: 0.88), secondary: RGB(r: 0.28, g: 0.50, b: 0.90), accent: RGB(r: 0.46, g: 0.76, b: 0.96))
        case .performance:
            return AuroraPalette(primary: RGB(r: 0.90, g: 0.54, b: 0.24), secondary: RGB(r: 0.84, g: 0.36, b: 0.34), accent: RGB(r: 0.94, g: 0.70, b: 0.30))
        case .protection:
            return AuroraPalette(primary: RGB(r: 0.20, g: 0.72, b: 0.54), secondary: RGB(r: 0.16, g: 0.58, b: 0.66), accent: RGB(r: 0.36, g: 0.82, b: 0.58))
        case .assistant:
            return AuroraPalette(primary: RGB(r: 0.46, g: 0.52, b: 0.94), secondary: RGB(r: 0.36, g: 0.46, b: 0.88), accent: RGB(r: 0.40, g: 0.66, b: 0.94))
        }
    }

    var buttonGradient: LinearGradient {
        LinearGradient(colors: [glow, glow.opacity(0.88)], startPoint: .top, endPoint: .bottom)
    }
}

private struct ActiveSectionKey: EnvironmentKey {
    static let defaultValue: Section = .smartCare
}

extension EnvironmentValues {
    var activeSection: Section {
        get { self[ActiveSectionKey.self] }
        set { self[ActiveSectionKey.self] = newValue }
    }
}

// MARK: - Calm Static Window Backdrop (0% GPU Animation Overhead, Zero Star Dust)

struct AuroraBackground: View {
    var palette: AuroraPalette = Section.smartCare.palette

    var body: some View {
        ZStack {
            Theme.windowBg
            RadialGradient(
                colors: [palette.primary.color.opacity(0.085), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 560
            )
        }
        .allowsHitTesting(false)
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

// MARK: - Press Feedback

struct OrbPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.86 : 1)
    }
}

// MARK: - Progress Ring

struct GlowRing: View {
    let progress: Double
    var size: CGFloat = 140
    var lineWidth: CGFloat = 10
    @Environment(\.activeSection) private var section

    var body: some View {
        let clamped = max(0.02, min(progress, 1))
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: lineWidth)
                .frame(width: size, height: size)

            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    section.glow,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .frame(width: size, height: size)
                .rotationEffect(.degrees(-90))
        }
        .animation(.easeOut(duration: 0.16), value: progress)
    }
}

// MARK: - Completion Badge (Restrained Native Checkmark, Zero Confetti)

struct SuccessBadge: View {
    var systemImage: String = "checkmark"
    var size: CGFloat = 72
    @Environment(\.activeSection) private var section

    var body: some View {
        ZStack {
            Circle()
                .fill(section.glow.opacity(0.14))
                .frame(width: size, height: size)
            Circle()
                .strokeBorder(section.glow.opacity(0.38), lineWidth: 1.5)
                .frame(width: size, height: size)
            Image(systemName: systemImage)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(section.glow)
        }
    }
}

// MARK: - Window Background Drag Enabler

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

// MARK: - Render Container

struct Isolated<Content: View>: View {
    var interactive = true
    let content: Content

    init(interactive: Bool = false, @ViewBuilder _ content: () -> Content) {
        self.interactive = interactive
        self.content = content()
    }

    var body: some View {
        content.allowsHitTesting(interactive)
    }
}

// MARK: - Native Checkboxes

struct GlassCheck: View {
    var isOn: Bool
    var size: CGFloat = 16
    var rounded = false
    @Environment(\.activeSection) private var section

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: rounded ? size / 2 : 4.5, style: .continuous)
    }

    var body: some View {
        ZStack {
            shape
                .fill(isOn ? section.glow : Color.white.opacity(0.05))
            shape
                .strokeBorder(isOn ? section.glow : Color.white.opacity(0.28), lineWidth: 1)
            if isOn {
                Image(systemName: "checkmark")
                    .font(.system(size: max(9, size * 0.62), weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: max(16, min(size, 18)), height: max(16, min(size, 18)))
    }
}

struct GlassCheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 7) {
                GlassCheck(isOn: configuration.isOn, size: 15, rounded: false)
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
