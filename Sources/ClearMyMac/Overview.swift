import AppKit
import SwiftUI

enum OverviewTint {
    static let violet = [Color(red: 0.54, green: 0.44, blue: 0.98), Color(red: 0.88, green: 0.42, blue: 0.80)]
    static let ocean = [Color(red: 0.24, green: 0.64, blue: 0.98), Color(red: 0.26, green: 0.86, blue: 0.86)]
    static let sunset = [Color(red: 0.96, green: 0.58, blue: 0.26), Color(red: 0.94, green: 0.36, blue: 0.46)]
    static let mint = [Color(red: 0.28, green: 0.84, blue: 0.56), Color(red: 0.18, green: 0.68, blue: 0.92)]
    static let gold = [Color(red: 0.96, green: 0.76, blue: 0.28), Color(red: 0.94, green: 0.50, blue: 0.24)]
    static let rose = [Color(red: 0.94, green: 0.40, blue: 0.60), Color(red: 0.66, green: 0.40, blue: 0.96)]

    static let all = [violet, ocean, sunset, mint, gold, rose]
}

/// Centered summary hero at the top of each post-scan overview.
struct OverviewHeadline<Actions: View>: View {
    let value: String
    let label: String
    let subtitle: String
    @ViewBuilder let actions: Actions
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(localizer.tr(value))
                    .font(.system(size: 50, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.accent)
                    .contentTransition(.numericText())
                Text(localizer.tr(label))
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(Theme.textGradient)
            }
            Text(localizer.tr(subtitle))
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                actions
            }
            .controlSize(.large)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }
}

struct OverviewPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                content
            }
            .padding(.horizontal, 28)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
    }
}

struct OverviewRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            content
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct OverviewCard<Visual: View, Actions: View>: View {
    let icon: String
    let tint: [Color]
    let title: String
    let detail: String
    var minHeight: CGFloat = 0
    @ViewBuilder let visual: Visual
    @ViewBuilder let actions: Actions
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(localizer.tr(title))
                        .font(.system(size: 18, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.numericText())
                    Text(localizer.tr(detail))
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                OverviewIconTile(icon: icon, tint: tint)
            }
            visual
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Spacer()
                actions
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .topLeading)
        .glassCard(cornerRadius: 20, glow: tint[0])
    }
}

struct OverviewIconTile: View {
    let icon: String
    let tint: [Color]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(LinearGradient(colors: tint, startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.32), .clear], startPoint: .top, endPoint: .center))
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.20), radius: 2, y: 1)
        }
        .frame(width: 44, height: 44)
        .shadow(color: tint[0].opacity(0.45), radius: 9, y: 3)
    }
}

struct OverviewEntry: Identifiable {
    enum Icon {
        case file(String)
        case symbol(String)
    }

    let id: String
    let icon: Icon
    let name: String
    let value: String
    var fraction: Double?
}

/// Top-items preview inside an `OverviewCard` — uses fast `scaleEffect(x:)` instead of `GeometryReader`.
struct OverviewEntries: View {
    let entries: [OverviewEntry]
    let tint: [Color]
    var barWidth: CGFloat = 64
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 8) {
            ForEach(entries) { entry in
                HStack(spacing: 10) {
                    switch entry.icon {
                    case .file(let path):
                        Image(nsImage: FileIcon.image(forPath: path))
                            .resizable()
                            .frame(width: 22, height: 22)
                    case .symbol(let name):
                        Image(systemName: name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(tint[0])
                            .frame(width: 22, height: 22)
                    }
                    Text(localizer.tr(entry.name))
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let fraction = entry.fraction {
                        let clamped = CGFloat(min(max(fraction, 0.08), 1))
                        Capsule()
                            .fill(Color.white.opacity(0.08))
                            .frame(width: barWidth, height: 6)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(LinearGradient(colors: tint, startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(6, barWidth * clamped), height: 6)
                            }
                    }
                    Text(localizer.tr(entry.value))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .padding(.top, 4)
    }
}

struct OverviewBackButton: View {
    let action: () -> Void
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 13, weight: .bold))
                .frame(width: 14, height: 18)
        }
        .help(localizer.tr("Back to overview"))
        .padding(.trailing, 6)
    }
}

struct OverviewBreadcrumb: View {
    let parent: String
    let current: String
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(spacing: 5) {
            Text(localizer.tr(parent))
                .foregroundStyle(Theme.textTertiary)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
            Text(localizer.tr(current))
                .foregroundStyle(.white)
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.bottom, 2)
    }
}

func overviewNameList(_ names: [String], limit: Int = 5) -> String {
    let shown = names.prefix(limit).joined(separator: ", ")
    return names.count > limit ? "\(shown) and \(names.count - limit) more" : shown
}
