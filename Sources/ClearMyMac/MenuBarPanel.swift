import AppKit
import SwiftUI

/// Shared navigation so the menu bar panel can open the main window on a section.
@MainActor
final class AppRouter: ObservableObject {
    @Published var section: Section = DemoMode.initialSection ?? .smartCare
}

struct MenuBarLabel: View {
    @EnvironmentObject private var monitor: SystemStatusMonitor

    /// The app's monitor-and-squeegee mark, as a template image so macOS tints
    /// it for light and dark menu bars.
    private static let icon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()

    var body: some View {
        Group {
            if let icon = Self.icon {
                Image(nsImage: icon)
            } else {
                Image(systemName: "sparkles")
            }
        }
        .onAppear { monitor.start() }
    }
}

struct MenuBarPanel: View {
    @EnvironmentObject private var monitor: SystemStatusMonitor
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var network: NetworkInfo
    @Environment(\.openWindow) private var openWindow

    private var r: SystemStatusMonitor.Reading { monitor.reading }

    var body: some View {
        VStack(spacing: 10) {
            healthCard
            Button {
                open(.smartCare) { engine.startScan() }
            } label: {
                Label(engine.isBusy ? "Smart Care is running…" : "Run Smart Care", systemImage: "sparkles")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glow)
            .controlSize(.large)
            .disabled(engine.isBusy)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                diskTile
                memoryTile
                batteryTile
                cpuTile
                networkTile
                uptimeTile
            }

            footer
        }
        .padding(12)
        .frame(width: 380)
        .foregroundStyle(.white)
        .background {
            AuroraBackground(palette: router.section.palette)
        }
        .environment(\.activeSection, router.section)
        .preferredColorScheme(.dark)
        .onAppear {
            monitor.start()
            network.start()
            network.refreshName()
        }
    }

    // MARK: Header

    private var healthCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.1), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: healthFraction)
                    .stroke(
                        AngularGradient(colors: [monitor.health.color.opacity(0.6), monitor.health.color], center: .center),
                        style: StrokeStyle(lineWidth: 6, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: monitor.health.color.opacity(0.8), radius: 6)
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(monitor.health.color)
            }
            .frame(width: 54, height: 54)
            .animation(.spring(response: 0.8, dampingFraction: 0.8), value: healthFraction)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Mac Health:")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                    Text(monitor.health.rawValue)
                        .font(.system(size: 19, weight: .heavy, design: .rounded))
                        .foregroundStyle(monitor.health.color)
                        .shadow(color: monitor.health.color.opacity(0.6), radius: 8)
                        .contentTransition(.opacity)
                }
                Text(DemoMode.computerName)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            PulsingDot(color: monitor.health.color)
        }
        .padding(14)
        .glassCard(cornerRadius: 18, glow: monitor.health.color)
    }

    private var healthFraction: Double {
        switch monitor.health {
        case .excellent: return 1
        case .good: return 0.78
        case .fair: return 0.52
        case .poor: return 0.28
        }
    }

    // MARK: Tiles

    private var diskTile: some View {
        MenuTile(icon: "internaldrive.fill", tint: Theme.glowBlue, title: "Macintosh HD") {
            Text("\(Theme.byteString(r.diskFree)) free")
                .foregroundStyle(r.diskPercent > 90 ? Theme.glowPink : .white.opacity(0.7))
            MiniBar(value: r.diskPercent / 100, color: r.diskPercent > 90 ? Theme.glowPink : Theme.glowBlue)
        } action: {
            ("Free Up", { open(.smartCare) })
        }
    }

    private var memoryTile: some View {
        MenuTile(icon: "memorychip.fill", tint: Theme.glowPurple, title: "Memory", footer: AnyView(memoryFooter)) {
            Text("Used: \(Int(r.memoryPercent)) %  ·  \(Int((Double(r.memoryUsed) / 1_073_741_824).rounded())) of \(Int((Double(r.memoryTotal) / 1_073_741_824).rounded())) GB")
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            MiniBar(value: r.memoryPercent / 100, color: r.memoryPercent > 85 ? .orange : Theme.glowPurple)
        }
    }

    /// Free Up works right here: a progress ring while it runs, then the result.
    @ViewBuilder
    private var memoryFooter: some View {
        switch monitor.memoryAction {
        case .idle:
            Button("Free Up") { monitor.freeUpMemory() }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(LinearGradient(colors: [Theme.glowCyan, Theme.glowBlue], startPoint: .leading, endPoint: .trailing))
        case .freeing(let fraction):
            HStack(spacing: 6) {
                ZStack {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 2.5)
                    Circle()
                        .trim(from: 0, to: max(0.05, fraction))
                        .stroke(Theme.glowCyan, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.3), value: fraction)
                }
                .frame(width: 13, height: 13)
                Text("Freeing…")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
            }
        case .freed(let bytes):
            Label(bytes > 50 << 20 ? "\(Theme.byteString(bytes)) freed" : "Already lean", systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 0.35, green: 0.95, blue: 0.6))
                .transition(.scale.combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var batteryTile: some View {
        if let battery = r.battery {
            MenuTile(icon: batteryIcon(battery), tint: batteryColor(battery), title: "Battery", badge: "\(battery.percent) %", badgeColor: batteryColor(battery)) {
                Text(batteryDetail(battery))
                    .foregroundStyle(.white.opacity(0.7))
                MiniBar(value: Double(battery.percent) / 100, color: batteryColor(battery))
            }
        } else {
            MenuTile(icon: "powerplug.fill", tint: Color(red: 0.35, green: 0.95, blue: 0.7), title: "Power") {
                Text("Power adapter")
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    private var cpuTile: some View {
        MenuTile(icon: "cpu.fill", tint: Color(red: 1.0, green: 0.62, blue: 0.25), title: "CPU", badge: "\(Int(r.cpuPercent)) %", badgeColor: r.cpuPercent > 80 ? Theme.glowPink : Color(red: 1.0, green: 0.75, blue: 0.35)) {
            Sparkline(values: monitor.cpuHistory, color: Color(red: 1.0, green: 0.62, blue: 0.25))
                .frame(height: 22)
        }
    }

    private var networkTile: some View {
        MenuTile(icon: network.icon, tint: Theme.glowCyan, title: network.title, footer: AnyView(speedTestFooter)) {
            if case .done(let down, let up, let ping) = network.speedTest {
                // Test result replaces the live rates until it's dismissed.
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down").foregroundStyle(Theme.glowCyan)
                    Text(mbps(down)).font(.system(size: 13, weight: .bold, design: .rounded))
                }
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up").foregroundStyle(Theme.glowPink)
                    Text(mbps(up)).font(.system(size: 13, weight: .bold, design: .rounded))
                    Text("· \(Int(ping.rounded())) ms").foregroundStyle(.white.opacity(0.6))
                }
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up").foregroundStyle(Theme.glowPink)
                    Text(rate(r.netUp))
                }
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down").foregroundStyle(Theme.glowCyan)
                    Text(rate(r.netDown))
                }
                if network.canAskForName {
                    Button("Show Wi-Fi name") { network.askForName() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.glowCyan.opacity(0.9))
                        .help("macOS shares Wi-Fi names only with apps allowed to use Location")
                }
            }
        }
    }

    @ViewBuilder
    private var speedTestFooter: some View {
        switch network.speedTest {
        case .idle:
            linkButton("Speed Test") { network.runSpeedTest() }
                .disabled(network.kind == .offline)
        case .running(let elapsed):
            HStack(spacing: 6) {
                ZStack {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 2.5)
                    Circle()
                        .trim(from: 0, to: max(0.05, min(elapsed / 13, 0.97)))
                        .stroke(Theme.glowCyan, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.25), value: elapsed)
                }
                .frame(width: 13, height: 13)
                Text("Testing…")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
                linkButton("Stop") { network.stopSpeedTest() }
            }
        case .done:
            linkButton("Test Again") { network.runSpeedTest() }
        case .failed(let message):
            HStack(spacing: 6) {
                Text(message)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                linkButton("Retry") { network.runSpeedTest() }
            }
        }
    }

    private func linkButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(LinearGradient(colors: [Theme.glowCyan, Theme.glowBlue], startPoint: .leading, endPoint: .trailing))
    }

    private func mbps(_ value: Double) -> String {
        value >= 1000 ? String(format: "%.2f Gbps", value / 1000)
            : value >= 100 ? String(format: "%.0f Mbps", value)
            : String(format: "%.1f Mbps", value)
    }

    private var uptimeTile: some View {
        MenuTile(icon: "clock.fill", tint: Color(red: 1.0, green: 0.45, blue: 0.7), title: "Uptime") {
            Text(uptime(r.uptime))
                .foregroundStyle(.white.opacity(0.7))
            if r.uptime > 7 * 86_400 {
                Text("A restart may help")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                open(router.section)
            } label: {
                Label("Open ClearMyMac", systemImage: "macwindow")
                    .frame(maxWidth: .infinity)
            }
            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .help("Quit ClearMyMac")
        }
        .buttonStyle(.glassPill)
    }

    // MARK: Helpers

    private func open(_ section: Section, then: (() -> Void)? = nil) {
        router.section = section
        NSApp.keyWindow?.orderOut(nil) // dismiss the menu bar panel
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        then?()
    }

    private func batteryIcon(_ b: SystemStatusMonitor.Battery) -> String {
        if b.isCharging { return "battery.100percent.bolt" }
        switch b.percent {
        case ..<15: return "battery.0percent"
        case ..<40: return "battery.25percent"
        case ..<65: return "battery.50percent"
        case ..<90: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    private func batteryColor(_ b: SystemStatusMonitor.Battery) -> Color {
        if b.isCharging { return Color(red: 0.35, green: 0.95, blue: 0.6) }
        switch b.percent {
        case ..<15: return Theme.glowPink
        case ..<30: return .orange
        default: return Color(red: 0.35, green: 0.95, blue: 0.6)
        }
    }

    private func batteryDetail(_ b: SystemStatusMonitor.Battery) -> String {
        guard let minutes = b.minutesRemaining else {
            return b.isCharging ? "Charging…" : (b.onACPower ? "On power adapter" : "Estimating…")
        }
        let text = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
        return b.isCharging ? "\(text) until full" : "\(text) remaining"
    }

    private func rate(_ bytesPerSecond: Double) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB]
        return "\(f.string(fromByteCount: Int64(bytesPerSecond)))/s"
    }

    private func uptime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let days = total / 86_400, hours = (total % 86_400) / 3600, minutes = (total % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}

// MARK: - Building blocks

private struct MenuTile<Content: View>: View {
    let icon: String
    let tint: Color
    let title: String
    var badge: String? = nil
    var badgeColor: Color = .white
    @ViewBuilder let content: Content
    var action: (() -> (String, () -> Void))? = nil
    /// Custom bottom-right control, used instead of a plain action link.
    var footer: AnyView? = nil

    init(
        icon: String, tint: Color, title: String,
        badge: String? = nil, badgeColor: Color = .white,
        footer: AnyView? = nil,
        @ViewBuilder content: () -> Content,
        action: (() -> (String, () -> Void))? = nil
    ) {
        self.footer = footer
        self.icon = icon
        self.tint = tint
        self.title = title
        self.badge = badge
        self.badgeColor = badgeColor
        self.content = content()
        self.action = action
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                    .shadow(color: tint.opacity(0.8), radius: 5)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(badgeColor)
                        .contentTransition(.numericText())
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                content
            }
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .monospacedDigit()
            Spacer(minLength: 0)
            if let footer {
                HStack {
                    Spacer()
                    footer
                }
                .frame(height: 16)
            } else if let action {
                let (label, run) = action()
                HStack {
                    Spacer()
                    Button(label, action: run)
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(LinearGradient(colors: [Theme.glowCyan, Theme.glowBlue], startPoint: .leading, endPoint: .trailing))
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .glassCard(cornerRadius: 16, glow: tint)
    }
}

private struct MiniBar: View {
    let value: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.6), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(3, geo.size.width * min(max(value, 0), 1)))
                    .shadow(color: color.opacity(0.8), radius: 4)
            }
        }
        .frame(height: 4)
        .animation(.spring(response: 0.6, dampingFraction: 0.8), value: value)
    }
}

private struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let points = values.enumerated().map { index, v in
                CGPoint(
                    x: values.count > 1 ? geo.size.width * CGFloat(index) / CGFloat(values.count - 1) : 0,
                    y: geo.size.height * (1 - CGFloat(min(max(v, 0), 100) / 100))
                )
            }
            ZStack {
                if points.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: points[0].x, y: geo.size.height))
                        points.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: points.last!.x, y: geo.size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    Path { p in p.addLines(points) }
                        .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                        .shadow(color: color.opacity(0.8), radius: 3)
                }
            }
        }
    }
}
