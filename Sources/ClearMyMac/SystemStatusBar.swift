import SwiftUI

struct SystemStatusBar: View {
    @EnvironmentObject private var monitor: SystemStatusMonitor
    var compact = false
    var minimal = false

    var body: some View {
        HStack(spacing: 14) {
            metric(icon: "cpu", text: String(format: "%.0f%%", monitor.reading.cpuPercent), value: monitor.reading.cpuPercent, helpText: "CPU load")
            dividerDot
            metric(icon: "memorychip", text: String(format: "%.0f%%", monitor.reading.memoryPercent), value: monitor.reading.memoryPercent, helpText: "Memory pressure")
            dividerDot
            HStack(spacing: 5) {
                Image(systemName: "internaldrive")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(levelColor(monitor.reading.diskPercent))
                Text("\(Theme.byteString(monitor.reading.diskFree)) free")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
            .help("Available disk storage")
        }
        .lineLimit(1)
        .fixedSize()
    }

    private var dividerDot: some View {
        Circle()
            .fill(Color.white.opacity(0.16))
            .frame(width: 3, height: 3)
    }

    private func metric(icon: String, text: String, value: Double, helpText: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(levelColor(value))
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
        }
        .help(helpText)
    }

    private func levelColor(_ value: Double) -> Color {
        switch value {
        case ..<70: return Theme.textSecondary
        case ..<88: return .orange
        default: return Theme.glowPink
        }
    }
}
