import AppKit
import SwiftUI

enum OverviewTint {
    static let violet = [Color(red: 0.44, green: 0.48, blue: 0.96), Color(red: 0.56, green: 0.44, blue: 0.94)]
    static let ocean = [Color(red: 0.24, green: 0.62, blue: 0.96), Color(red: 0.24, green: 0.76, blue: 0.86)]
    static let sunset = [Color(red: 0.90, green: 0.54, blue: 0.24), Color(red: 0.86, green: 0.38, blue: 0.42)]
    static let mint = [Color(red: 0.22, green: 0.72, blue: 0.54), Color(red: 0.20, green: 0.62, blue: 0.76)]
    static let gold = [Color(red: 0.88, green: 0.66, blue: 0.26), Color(red: 0.86, green: 0.48, blue: 0.24)]
    static let rose = [Color(red: 0.84, green: 0.40, blue: 0.54), Color(red: 0.60, green: 0.42, blue: 0.92)]

    static let all = [violet, ocean, sunset, mint, gold, rose]
}

/// Crisp native summary header at the top of each post-scan overview.
struct OverviewHeadline<Actions: View>: View {
    let value: String
    let label: String
    let subtitle: String
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(value)
                        .font(.system(size: 32, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    Text(label)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                actions
            }
            .controlSize(.large)
        }
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
    }
}

struct OverviewPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                content
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 24)
        }
    }
}

struct OverviewRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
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

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                OverviewIconTile(icon: icon, tint: tint)
            }
            visual
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Spacer()
                actions
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: .infinity, alignment: .topLeading)
        .glassCard(cornerRadius: 12, glow: tint[0])
    }
}

struct OverviewIconTile: View {
    let icon: String
    let tint: [Color]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(tint[0].opacity(0.16))
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(tint[0].opacity(0.30), lineWidth: 1)
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint[0])
        }
        .frame(width: 34, height: 34)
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

/// Top entries preview using zero-GeometryReader fixed proportional bars for fast layout.
struct OverviewEntries: View {
    let entries: [OverviewEntry]
    let tint: [Color]
    var barWidth: CGFloat = 56

    var body: some View {
        VStack(spacing: 7) {
            ForEach(entries) { entry in
                HStack(spacing: 9) {
                    switch entry.icon {
                    case .file(let path):
                        Image(nsImage: FileIcon.image(forPath: path))
                            .resizable()
                            .frame(width: 18, height: 18)
                    case .symbol(let name):
                        Image(systemName: name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(tint[0])
                            .frame(width: 18, height: 18)
                    }
                    Text(entry.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let fraction = entry.fraction {
                        let clamped = CGFloat(min(max(fraction, 0.08), 1.0))
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.06))
                            Capsule()
                                .fill(tint[0].opacity(0.85))
                                .frame(width: barWidth * clamped)
                        }
                        .frame(width: barWidth, height: 5)
                    }
                    Text(entry.value)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .padding(.top, 2)
    }
}

struct OverviewBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 14, height: 18)
        }
        .help("Back to overview")
        .padding(.trailing, 4)
    }
}

struct OverviewBreadcrumb: View {
    let parent: String
    let current: String

    var body: some View {
        HStack(spacing: 5) {
            Text(parent)
                .foregroundStyle(Theme.textTertiary)
            Image(systemName: "chevron.right")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
            Text(current)
                .foregroundStyle(Theme.textSecondary)
        }
        .font(.system(size: 11.5, weight: .medium))
        .padding(.bottom, 2)
    }
}

func overviewNameList(_ names: [String], limit: Int = 5) -> String {
    let shown = names.prefix(limit).joined(separator: ", ")
    return names.count > limit ? "\(shown) and \(names.count - limit) more" : shown
}
