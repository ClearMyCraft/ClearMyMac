import AppKit
import SwiftUI
import ScanningCore
import SpaceLensScanning

struct SpaceLensView: View {
    @EnvironmentObject private var lens: SpaceLensEngine

    private var stageID: String {
        switch lens.phase {
        case .idle: return "idle"
        case .scanning: return "scanning"
        case .cleaning: return "cleaning"
        case .mapped: return "mapped"
        case .cleaned: return "cleaned"
        case .failed: return "failed"
        }
    }

    var body: some View {
        ZStack {
            switch lens.phase {
            case .idle: LensIntroView()
            case .scanning: RingView(progress: lens.progress, subtitle: lens.progressText, onCancel: { lens.cancel() })
            case .cleaning: RingView(progress: lens.progress, subtitle: lens.progressText, onCancel: nil)
            case .mapped: LensMapView()
            case .cleaned(let freed, let failed): LensCleanedView(freed: freed, failed: failed)
            case .failed(let message): LensFailureView(message: message)
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: stageID)
    }
}

struct LensIntroView: View {
    @EnvironmentObject private var lens: SpaceLensEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        SectionHero(
            section: .spaceLens,
            title: "Space Lens",
            subtitle: "See exactly what fills your disk, folder by folder — then dig in and remove in one click.",
            features: [
                HeroFeature(icon: "square.grid.3x3.fill", title: "Folder-by-folder map"),
                HeroFeature(icon: "chart.bar.fill", title: "Size bars at a glance"),
                HeroFeature(icon: "trash.fill", title: "One-click removal"),
            ],
            satellites: ["folder.fill", "chart.pie.fill", "magnifyingglass", "internaldrive.fill"],
            actionTitle: "Map My Space",
            action: { lens.scan() }
        ) {
            Picker("", selection: $lens.rootKind) {
                Text(localizer.tr("Home Folder")).tag(SpaceLensRootKind.home)
                Text(localizer.tr("Macintosh HD")).tag(SpaceLensRootKind.volume)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)
        }
    }
}

struct LensRow: View {
    let node: SpaceLensNode
    let maxBytes: Int64
    let isSelected: Bool
    let onToggle: () -> Void
    let onOpen: () -> Void

    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
                .contentShape(Rectangle())
                .onTapGesture { onToggle() }
            Image(nsImage: FileIcon.image(forPath: node.url.path))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(node.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .layoutPriority(1)
                    LensTagBadges(tags: node.tags)
                        .lineLimit(1)
                }
                let ratio = maxBytes > 0 ? min(max(Double(node.size) / Double(maxBytes), 0.02), 1.0) : 0
                Capsule()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 4)
                    .overlay {
                        Capsule()
                            .fill(Section.spaceLens.glow)
                            .scaleEffect(x: CGFloat(ratio), y: 1, anchor: .leading)
                            .opacity(node.size > 0 ? 1 : 0)
                    }
            }
            Spacer()
            Text(Theme.byteString(node.size))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .frame(width: 90, alignment: .trailing)
            if node.isFolder {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            } else {
                Image(systemName: "doc")
                    .font(.system(size: 11))
                    .foregroundStyle(.clear)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(HoverHighlight(active: hover, cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibleRow(selected: isSelected, toggle: onToggle) { onOpen() }
        .fileContextMenu(url: node.url)
        .opacity(isSelected ? 1 : 0.94)
    }
}

struct LensTagBadges: View {
    let tags: Set<SpaceLensTag>
    @ObservedObject private var localizer = AppLocalizer.shared

    private static let labels: [SpaceLensTag: (String, Color)] = [
        .hot: ("Active", .orange),
        .warm: ("Recent", .yellow),
        .dormant: ("Rarely changed", .gray),
        .churn: ("Cache/Temp", .pink),
        .config: ("App data", .blue),
        .large: ("Large", .purple),
    ]

    var body: some View {
        ForEach(SpaceLensTag.allCases, id: \.self) { tag in
            if tags.contains(tag), let info = Self.labels[tag] {
                Text(localizer.tr(info.0))
                    .font(.system(size: 9, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(info.1.opacity(0.15)))
                    .foregroundStyle(info.1)
            }
        }
    }
}

struct LensCleanedView: View {
    let freed: Int64
    let failed: Int
    @EnvironmentObject private var lens: SpaceLensEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            SuccessBadge()
            VStack(spacing: 8) {
                Text(localizer.tr("\(Theme.byteString(freed)) removed"))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.textGradient)
                if failed > 0 {
                    Text(localizer.tr("\(failed) items"))
                        .font(.system(size: 14))
                        .foregroundStyle(.orange)
                } else {
                    Text(localizer.tr("Your space map has been updated."))
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Button(localizer.tr("Back to Map")) { lens.dismissSummary() }
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LensFailureView: View {
    let message: String
    @EnvironmentObject private var lens: SpaceLensEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 52))
                .foregroundStyle(.orange)
            Text(localizer.tr(message))
                .font(.system(size: 16))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 60)
            Button(localizer.tr("Try Again")) { lens.scan() }
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
