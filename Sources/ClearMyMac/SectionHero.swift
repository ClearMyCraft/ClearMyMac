import SwiftUI

struct HeroFeature: Identifiable {
    let icon: String
    let title: String
    var id: String { title }
}

/// Clean, native macOS start screen shared by each tool: refined icon badge,
/// crisp SF Pro typography, structured capability list, optional control accessory,
/// and a standard primary action button.
struct SectionHero<Accessory: View>: View {
    let section: Section
    let title: String
    let subtitle: String
    let features: [HeroFeature]
    let satellites: [String]
    let actionTitle: String
    let action: () -> Void
    let accessory: Accessory

    init(
        section: Section,
        title: String,
        subtitle: String,
        features: [HeroFeature],
        satellites: [String] = [],
        actionTitle: String = "Scan",
        action: @escaping () -> Void,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.section = section
        self.title = title
        self.subtitle = subtitle
        self.features = features
        self.satellites = satellites
        self.actionTitle = actionTitle
        self.action = action
        self.accessory = accessory()
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            VStack(spacing: 22) {
                // Refined tool badge
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(section.glow.opacity(0.14))
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(section.glow.opacity(0.32), lineWidth: 1)
                    Image(systemName: section.icon)
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(section.glow)
                }
                .frame(width: 60, height: 60)

                VStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !features.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(features.enumerated()), id: \.element.id) { index, feature in
                            HStack(spacing: 12) {
                                Image(systemName: feature.icon)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(section.glow)
                                    .frame(width: 20)
                                Text(feature.title)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            if index < features.count - 1 {
                                GlowDivider()
                                    .padding(.leading, 48)
                            }
                        }
                    }
                    .frame(maxWidth: 420)
                    .glassCard(cornerRadius: 10)
                }

                accessory

                HStack(spacing: 10) {
                    Button(action: action) {
                        HStack(spacing: 7) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text(actionTitle)
                        }
                        .padding(.horizontal, 12)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glow)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 32)

            Spacer(minLength: 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension SectionHero where Accessory == EmptyView {
    init(
        section: Section,
        title: String,
        subtitle: String,
        features: [HeroFeature],
        satellites: [String] = [],
        actionTitle: String = "Scan",
        action: @escaping () -> Void
    ) {
        self.init(
            section: section,
            title: title,
            subtitle: subtitle,
            features: features,
            satellites: satellites,
            actionTitle: actionTitle,
            action: action,
            accessory: { EmptyView() }
        )
    }
}

/// Compact tool emblem used by progress screens.
struct HeroIllustration: View {
    let section: Section
    var satellites: [String] = []
    var sway = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(section.glow.opacity(0.14))
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(section.glow.opacity(0.32), lineWidth: 1)
            Image(systemName: section.icon)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(section.glow)
        }
        .frame(width: 60, height: 60)
    }
}

struct HeroScanButton: View {
    let title: String
    let section: Section
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .controlSize(.large)
            .buttonStyle(.glow)
    }
}
