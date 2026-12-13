import SwiftUI

struct SystemStatusBar: View {
    @EnvironmentObject private var monitor: SystemStatusMonitor
    @ObservedObject private var localizer = AppLocalizer.shared
    var compact = false
    var minimal = false

    var body: some View {
        HStack(spacing: compact ? 16 : 20) {
            gauge(systemImage: "cpu", value: monitor.reading.cpuPercent, label: localizer.tr("CPU"))
            gauge(systemImage: "memorychip", value: monitor.reading.memoryPercent, label: localizer.tr("Memory"))
            gauge(
                systemImage: "internaldrive",
                value: monitor.reading.diskPercent,
                label: localizer.tr("Disk"),
                detail: localizer.tr("\(Theme.byteString(monitor.reading.diskFree)) free")
            )
        }
        .padding(.horizontal, 10)
        .lineLimit(1)
        .fixedSize()
    }

    private func gauge(systemImage: String, value: Double, label: String, detail: String? = nil) -> some View {
        let color = levelColor(value)
        let width: CGFloat = compact ? 52 : 60
        let height: CGFloat = compact ? 4.5 : 4
        let fraction = CGFloat(min(max(value / 100.0, 0.05), 1.0))

        return HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.system(size: compact ? 13.5 : 12, weight: .medium))
                .foregroundStyle(color)
                .frame(width: compact ? 18 : 15)
                .shadow(color: color.opacity(0.55), radius: 3)
                .help(label)

            if !compact {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }

            if !minimal {
                Capsule()
                    .fill(Color.white.opacity(0.11))
                    .frame(width: width, height: height)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(LinearGradient(colors: [Theme.glowBlue, color], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(3, width * fraction), height: height)
                    }
            }

            Text(String(format: "%.0f%%", value))
                .font(.system(size: compact ? 12 : 11, weight: .semibold))
                .monospacedDigit()
                .frame(width: compact ? 34 : 32, alignment: .leading)

            if let detail, !compact {
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private func levelColor(_ value: Double) -> Color {
        switch value {
        case ..<60: return Theme.glowCyan
        case ..<85: return .orange
        default: return Theme.glowPink
        }
    }
}
