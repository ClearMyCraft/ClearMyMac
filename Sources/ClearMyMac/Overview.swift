import AppKit
import SwiftUI

// Shared pieces for the "brief first, details second" screens every section
// shows after a scan: a headline, a grid of cards, and a back button on the
// detail list that returns to the brief.

/// Gradient pairs for overview card icon tiles.
enum OverviewTint {
    static let violet = [Color(red: 0.55, green: 0.45, blue: 1.0), Color(red: 0.95, green: 0.45, blue: 0.85)]
    static let ocean = [Color(red: 0.25, green: 0.65, blue: 1.0), Color(red: 0.30, green: 0.90, blue: 0.85)]
    static let sunset = [Color(red: 1.0, green: 0.62, blue: 0.30), Color(red: 1.0, green: 0.38, blue: 0.50)]
    static let mint = [Color(red: 0.35, green: 0.85, blue: 0.55), Color(red: 0.20, green: 0.70, blue: 0.95)]
    static let gold = [Color(red: 1.0, green: 0.80, blue: 0.30), Color(red: 1.0, green: 0.52, blue: 0.25)]
    static let rose = [Color(red: 1.0, green: 0.42, blue: 0.62), Color(red: 0.70, green: 0.40, blue: 1.0)]

    static let all = [violet, ocean, sunset, mint, gold, rose]
}

/// Big number + label, a one-line summary, and the section's main actions.
struct OverviewHeadline<Actions: View>: View {
    let value: String
    let label: String
    let subtitle: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(value)
                    .font(.system(size: 54, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.accent)
                    .contentTransition(.numericText())
                Text(label)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textGradient)
            }
            Text(subtitle)
                .font(.system(size: 14, design: .rounded))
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

/// Scrollable page holding a headline and rows of cards.
struct OverviewPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                content
            }
            .padding(.horizontal, 28)
            .padding(.top, 18)
            .padding(.bottom, 24)
        }
    }
}

/// A row of cards that all share the tallest card's height.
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.numericText())
                    Text(detail)
                        .font(.system(size: 13, design: .rounded))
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
        .glassCard(cornerRadius: 22, glow: tint[0])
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
                .fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center))
            Image(systemName: icon)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
        }
        .frame(width: 46, height: 46)
        .shadow(color: tint[0].opacity(0.55), radius: 10, y: 4)
    }
}

/// One line inside a card's preview list.
struct OverviewEntry: Identifiable {
    enum Icon {
        case file(String)
        case symbol(String)
    }

    let id: String
    let icon: Icon
    let name: String
    let value: String
    /// 0…1 — draws a bar when set.
    var fraction: Double?
}

/// Up to a few top items with optional bars, shown inside a card.
struct OverviewEntries: View {
    let entries: [OverviewEntry]
    let tint: [Color]
    /// Width of the size bar; the name takes whatever is left.
    var barWidth: CGFloat = 64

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
                    Text(entry.name)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let fraction = entry.fraction {
                        GeometryReader { geo in
                            Capsule()
                                .fill(LinearGradient(colors: tint, startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(8, geo.size.width * CGFloat(min(max(fraction, 0), 1))))
                                .frame(maxHeight: .infinity)
                        }
                        .frame(width: barWidth, height: 7)
                    }
                    Text(entry.value)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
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

/// Chevron that takes a detail list back to its section's brief.
struct OverviewBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 13, weight: .bold))
                .frame(width: 14, height: 18)
        }
        .help("Back to overview")
        .padding(.trailing, 6)
    }
}

/// "Section › Category" line above a focused list, so it's always clear
/// which part of the scan the list (and its delete button) covers.
struct OverviewBreadcrumb: View {
    let parent: String
    let current: String

    var body: some View {
        HStack(spacing: 5) {
            Text(parent)
                .foregroundStyle(Theme.textTertiary)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
            Text(current)
                .foregroundStyle(.white)
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .padding(.bottom, 2)
    }
}

/// "a, b, c and 4 more" for confirmation messages.
func overviewNameList(_ names: [String], limit: Int = 5) -> String {
    let shown = names.prefix(limit).joined(separator: ", ")
    return names.count > limit ? "\(shown) and \(names.count - limit) more" : shown
}
