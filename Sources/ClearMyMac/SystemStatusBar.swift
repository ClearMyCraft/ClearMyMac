import SwiftUI

struct SystemStatusBar: View {
    @EnvironmentObject private var monitor: SystemStatusMonitor
    /// Icons, bars and percentages only — for tight spaces.
    var compact = false
    /// No bars at all — icon and percentage only.
    var minimal = false

    var body: some View {
        HStack(spacing: compact ? 18 : 20) {
            gauge(systemImage: "cpu", value: monitor.reading.cpuPercent, label: "CPU")
            gauge(systemImage: "memorychip", value: monitor.reading.memoryPercent, label: "Memory")
            gauge(
                systemImage: "internaldrive",
                value: monitor.reading.diskPercent,
                label: "Disk",
                detail: "\(Theme.byteString(monitor.reading.diskFree)) free"
            )
        }
        .padding(.horizontal, 12)
        .lineLimit(1)
        .fixedSize()
    }

    private func gauge(systemImage: String, value: Double, label: String, detail: String? = nil) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: compact ? 15 : 12, weight: .medium))
                .foregroundStyle(levelColor(value))
                .frame(width: compact ? 20 : 16)
                .shadow(color: levelColor(value).opacity(0.7), radius: 4)
                .help(label)
            if !compact {
                Text(label)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            if !minimal {
                ProgressBar(value: min(value, 100) / 100, color: levelColor(value))
                    .frame(width: compact ? 60 : 64, height: compact ? 5 : 4)
            }
            Text(String(format: "%.0f%%", value))
                .font(.system(size: compact ? 13 : 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: value))
                .animation(.snappy, value: value)
                .frame(width: compact ? 40 : 34, alignment: .leading)
            if let detail, !compact {
                Text(detail)
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

extension SystemStatusBar {
    fileprivate func levelColor(_ value: Double) -> Color {
        switch value {
        case ..<60: return Theme.glowCyan
        case ..<85: return .orange
        default: return Theme.glowPink
        }
    }
}

private struct ProgressBar: View {
    let value: Double
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.10))
                Capsule()
                    .fill(LinearGradient(colors: [Theme.glowBlue, color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(value * geometry.size.width, value > 0 ? 3 : 0))
                    .shadow(color: color.opacity(0.8), radius: 4)
                    .animation(.spring(response: 0.6, dampingFraction: 0.8), value: value)
            }
        }
    }
}
