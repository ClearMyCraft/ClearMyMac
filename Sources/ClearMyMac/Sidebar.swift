import SwiftUI

struct SidebarHint: Equatable {
    static let space = "root"
    let section: Section
    let frame: CGRect
}

struct SidebarView: View {
    @Binding var selection: Section
    var collapsed = false
    @Binding var hint: SidebarHint?
    var busySection: Section?
    var excludedCount: Int = 0
    var onOpenSettings: () -> Void = {}

    private let cleanSections: [Section] = [.smartCare, .aiTools, .applications, .myClutter, .cloudCleanup]
    private let inspectSections: [Section] = [.spaceLens, .performance, .protection]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    group(title: "Clean", sections: cleanSections)
                    group(title: "Inspect", sections: inspectSections)
                }
                .padding(.horizontal, collapsed ? 10 : 12)
                .padding(.top, 4)
            }

            Spacer(minLength: 8)
            GlowDivider()
            VStack(spacing: 2) {
                row(.assistant)
                settingsButton
            }
            .padding(.horizontal, collapsed ? 10 : 12)
            .padding(.vertical, 10)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.sidebarBg)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Theme.hairline)
                .frame(width: 1)
        }
        .foregroundStyle(Theme.textPrimary)
    }

    @ViewBuilder
    private func group(title: String, sections: [Section]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if !collapsed {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 3)
            }
            ForEach(sections) { row($0) }
        }
    }

    private func row(_ section: Section) -> some View {
        SidebarRow(
            section: section,
            isSelected: section == selection,
            isBusy: section == busySection,
            collapsed: collapsed,
            onHover: { frame in
                if let frame {
                    hint = SidebarHint(section: section, frame: frame)
                } else if hint?.section == section {
                    hint = nil
                }
            }
        ) {
            selection = section
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            BrandMark()
                .frame(width: 28, height: 28)
            if !collapsed {
                Text("ClearMyMac")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
        .padding(.horizontal, collapsed ? 0 : 18)
        .padding(.top, 40)
        .padding(.bottom, 14)
    }

    private var settingsButton: some View {
        Button(action: onOpenSettings) {
            HStack(spacing: 10) {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 20, height: 20)
                if !collapsed {
                    Text("Settings")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 4)
                    if excludedCount > 0 {
                        Text("\(excludedCount) ignored")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.06)))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .padding(.horizontal, collapsed ? 0 : 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Settings & Exclusions (⌘,)")
    }
}

private struct SidebarRow: View {
    let section: Section
    let isSelected: Bool
    let isBusy: Bool
    let collapsed: Bool
    let onHover: (CGRect?) -> Void
    let action: () -> Void

    @State private var hover = false
    @State private var frame: CGRect = .zero

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: section.icon)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? section.glow : Theme.textSecondary)
                    .frame(width: 20, height: 20)
                    .overlay(alignment: .topTrailing) {
                        if collapsed && isBusy {
                            Circle()
                                .fill(section.glow)
                                .frame(width: 6, height: 6)
                                .offset(x: 3, y: -2)
                        }
                    }

                if !collapsed {
                    Text(section.rawValue)
                        .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? Color.white : Theme.textPrimary.opacity(0.84))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if isBusy {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .padding(.horizontal, collapsed ? 0 : 10)
            .padding(.vertical, 6)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(0.095))
                } else if hover {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(0.045))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
    }
}

struct BusyDots: View {
    let color: Color

    var body: some View {
        ProgressView()
            .controlSize(.mini)
    }
}
