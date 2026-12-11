import SwiftUI

/// The sidebar row under the pointer, in the root view's coordinates.
struct SidebarHint: Equatable {
    static let space = "root"
    let section: Section
    let frame: CGRect
}

struct SidebarView: View {
    @Binding var selection: Section
    /// Icons only; names appear as a floating hint on hover.
    var collapsed = false
    @Binding var hint: SidebarHint?
    /// Section whose task is running right now (shows a busy marker).
    var busySection: Section?
    @Namespace private var selectionNamespace

    /// Main tools on top; the Assistant sits apart at the bottom.
    private let mainSections: [Section] = Section.allCases.filter { $0 != .assistant }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(spacing: 3) {
                ForEach(mainSections) { row($0) }
            }
            .padding(.horizontal, collapsed ? 12 : 14)
            Spacer(minLength: 8)
            row(.assistant)
                .padding(.horizontal, collapsed ? 12 : 14)
            footer
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
    }

    private func row(_ section: Section) -> some View {
        SidebarRow(
            section: section,
            isSelected: section == selection,
            isBusy: section == busySection,
            collapsed: collapsed,
            namespace: selectionNamespace,
            onHover: { frame in
                if let frame {
                    hint = SidebarHint(section: section, frame: frame)
                } else if hint?.section == section {
                    hint = nil
                }
            }
        ) {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                selection = section
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BrandMark()
                .frame(width: 46, height: 46)
                .shadow(color: Theme.glowPurple.opacity(0.45), radius: 8)
            if !collapsed {
                VStack(alignment: .leading, spacing: 0) {
                    Text("ClearMyMac")
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.textGradient)
                    Text("glass edition")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.5))
                }
                .transition(.opacity)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
        .padding(.horizontal, collapsed ? 0 : 24)
        // Room for the window's close/minimize/zoom buttons above.
        .padding(.top, 46)
        .padding(.bottom, 16)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            PulsingDot(color: .green)
            if !collapsed {
                Text("Local only · nothing leaves this Mac")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
                    .transition(.opacity)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
        .padding(.horizontal, collapsed ? 0 : 24)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }
}

private struct SidebarRow: View {
    let section: Section
    let isSelected: Bool
    let isBusy: Bool
    let collapsed: Bool
    let namespace: Namespace.ID
    let onHover: (CGRect?) -> Void
    let action: () -> Void

    @State private var hover = false
    @State private var frame: CGRect = .zero

    /// Solid glyphs read as soft 3D shapes on the dark column.
    private var glyph: String {
        switch section {
        case .smartCare: return "sparkles"
        case .applications: return "shippingbox.fill"
        case .performance: return "bolt.fill"
        case .protection: return "hand.raised.fill"
        case .myClutter: return "folder.fill"
        case .spaceLens: return "magnifyingglass.circle.fill"
        case .cloudCleanup: return "cloud.fill"
        case .aiTools: return "brain.head.profile.fill"
        case .assistant: return "bubble.left.and.bubble.right.fill"
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: glyph)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(isSelected
                        ? AnyShapeStyle(section.gradient)
                        : AnyShapeStyle(LinearGradient(colors: [.white, Color(red: 0.80, green: 0.78, blue: 0.95)], startPoint: .top, endPoint: .bottom)))
                    .shadow(color: isSelected ? section.glow.opacity(0.7) : .black.opacity(0.35), radius: isSelected ? 8 : 3, y: isSelected ? 0 : 2)
                    .frame(width: 30, height: 30)
                    .symbolEffect(.bounce, value: isSelected)
                    .scaleEffect(hover && !isSelected ? 1.08 : 1)
                    .overlay(alignment: .topTrailing) {
                        if collapsed && isBusy {
                            Circle()
                                .fill(section.glow)
                                .frame(width: 8, height: 8)
                                .shadow(color: section.glow, radius: 4)
                                .offset(x: 4, y: -4)
                        }
                    }

                if !collapsed {
                    Text(section.rawValue)
                        .font(.system(size: 16, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.82))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity)
                    Spacer(minLength: 4)
                    if isBusy {
                        BusyDots(color: section.glow)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .padding(.horizontal, collapsed ? 0 : 14)
            .padding(.vertical, 10)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.13), Color.white.opacity(0.06)], startPoint: .top, endPoint: .bottom))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                        .matchedGeometryEffect(id: "selection", in: namespace)
                } else if hover {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.12), value: hover)
        .background {
            if collapsed {
                Color.clear
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SidebarHint.space)) } action: { frame = $0 }
            }
        }
        .onHover { inside in
            hover = inside
            if collapsed {
                onHover(inside ? frame : nil)
            }
        }
        .accessibilityLabel(section.rawValue)
    }
}

struct PulsingDot: View {
    let color: Color
    @Environment(\.motionActive) private var motionActive

    var body: some View {
        Isolated { PulsingDotBody(color: color).environment(\.motionActive, motionActive) }
            .frame(width: 22, height: 22)
    }
}

private struct PulsingDotBody: View {
    let color: Color

    var body: some View {
        Clock(fps: 15) { t in
            let x = (t / 1.6).truncatingRemainder(dividingBy: 1)
            ZStack {
                Circle()
                    .fill(color.opacity(0.4))
                    .frame(width: 10, height: 10)
                    .scaleEffect(1 + 1.2 * x)
                    .opacity(1 - x)
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                    .shadow(color: color, radius: 4)
            }
        }
        .frame(width: 22, height: 22)
    }
}

struct BusyDots: View {
    let color: Color
    @Environment(\.motionActive) private var motionActive

    var body: some View {
        Isolated { BusyDotsBody(color: color).environment(\.motionActive, motionActive) }
            .frame(width: 22, height: 8)
    }
}

private struct BusyDotsBody: View {
    let color: Color

    var body: some View {
        Clock(fps: 15) { t in
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    let v = 0.5 + 0.5 * sin(t * 6 - Double(i) * 0.9)
                    Circle()
                        .fill(color)
                        .frame(width: 4, height: 4)
                        .scaleEffect(0.6 + 0.7 * v)
                        .opacity(0.4 + 0.6 * v)
                }
            }
        }
        .frame(width: 22, height: 8)
    }
}
