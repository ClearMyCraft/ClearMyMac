import SwiftUI

struct SidebarHint: Equatable {
    static let space = "root"
    let section: Section
    let frame: CGRect
}

extension Section {
    var shortcutKey: KeyEquivalent {
        switch self {
        case .smartCare: return "1"
        case .aiTools: return "2"
        case .applications: return "3"
        case .spaceLens: return "4"
        case .myClutter: return "5"
        case .cloudCleanup: return "6"
        case .performance: return "7"
        case .protection: return "8"
        case .assistant: return "9"
        }
    }
}

struct SidebarView: View {
    @Binding var selection: Section
    var collapsed = false
    @Binding var hint: SidebarHint?
    var busySection: Section?
    var excludedCount: Int = 0
    var onOpenSettings: (() -> Void)? = nil
    @ObservedObject private var localizer = AppLocalizer.shared
    @Namespace private var selectionNamespace

    private let mainSections: [Section] = Section.allCases.filter { $0 != .assistant }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(spacing: 3) {
                ForEach(mainSections) { row($0) }
            }
            .padding(.horizontal, collapsed ? 12 : 14)

            Spacer(minLength: 8)

            VStack(spacing: 4) {
                row(.assistant)
                settingsButton
            }
            .padding(.horizontal, collapsed ? 12 : 14)
            .padding(.bottom, 14)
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
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                selection = section
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BrandMark()
                .frame(width: 42, height: 42)
                .shadow(color: Theme.glowPurple.opacity(0.40), radius: 8)
            if !collapsed {
                Text("ClearMyMac")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.textGradient)
                    .transition(.opacity)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
        .padding(.horizontal, collapsed ? 0 : 22)
        .padding(.top, 44)
        .padding(.bottom, 16)
    }

    private var settingsButton: some View {
        Button {
            onOpenSettings?()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.74))
                    .frame(width: 28, height: 26)
                if !collapsed {
                    Text(localizer.t("nav.settings"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.78))
                    Spacer(minLength: 4)
                    if excludedCount > 0 {
                        Text("\(excludedCount)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .padding(.horizontal, collapsed ? 0 : 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(localizer.tr("Settings & Exclusions (⌘,)"))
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
    @ObservedObject private var localizer = AppLocalizer.shared

    private var glyph: String {
        switch section {
        case .smartCare: return "sparkles"
        case .aiTools: return "brain.head.profile.fill"
        case .applications: return "shippingbox.fill"
        case .spaceLens: return "magnifyingglass.circle.fill"
        case .myClutter: return "folder.fill"
        case .cloudCleanup: return "cloud.fill"
        case .performance: return "bolt.fill"
        case .protection: return "hand.raised.fill"
        case .assistant: return "sparkles.rectangle.stack.fill"
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: glyph)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(
                        isSelected
                            ? AnyShapeStyle(section.gradient)
                            : AnyShapeStyle(LinearGradient(
                                colors: [.white.opacity(0.92), Color(red: 0.80, green: 0.82, blue: 0.96).opacity(0.84)],
                                startPoint: .top,
                                endPoint: .bottom
                            ))
                    )
                    .shadow(color: isSelected ? section.glow.opacity(0.65) : .black.opacity(0.30), radius: isSelected ? 7 : 2, y: isSelected ? 0 : 1)
                    .frame(width: 28, height: 28)
                    .symbolEffect(.bounce, value: isSelected)
                    .scaleEffect(hover && !isSelected ? 1.07 : 1)
                    .overlay(alignment: .topTrailing) {
                        if collapsed && isBusy {
                            Circle()
                                .fill(section.glow)
                                .frame(width: 7, height: 7)
                                .shadow(color: section.glow, radius: 4)
                                .offset(x: 4, y: -3)
                        }
                    }

                if !collapsed {
                    Text(section.localizedTitle)
                        .font(.system(size: 14.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.80))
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
            .padding(.vertical, 9)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(
                            colors: [Color.white.opacity(0.14), Color.white.opacity(0.06)],
                            startPoint: .top,
                            endPoint: .bottom
                        ))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.22), radius: 7, y: 3)
                        .matchedGeometryEffect(id: "selection", in: namespace)
                } else if hover {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.055))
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
        .accessibilityLabel(section.localizedTitle)
    }
}

struct PulsingDot: View {
    let color: Color

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.22))
                .frame(width: 14, height: 14)
            Circle()
                .fill(color)
                .frame(width: 7.5, height: 7.5)
                .shadow(color: color.opacity(0.75), radius: 4)
        }
        .frame(width: 20, height: 20)
    }
}

struct BusyDots: View {
    let color: Color

    var body: some View {
        Clock(fps: 12) { t in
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
