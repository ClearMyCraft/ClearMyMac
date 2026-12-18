import AppKit
import SwiftUI
import ToolkitScanning

/// Shared navigation so the menu bar panel can open the main window on a section.
@MainActor
final class AppRouter: ObservableObject {
    /// One router for the window, the menu bar panel and Shortcuts (App Intents).
    static let shared = AppRouter()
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
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var clipboardToast: String?

    private var r: SystemStatusMonitor.Reading { monitor.reading }

    var body: some View {
        VStack(spacing: 10) {
            healthCard
            Button {
                open(.smartCare) { engine.startScan() }
            } label: {
                Label(localizer.tr(engine.isBusy ? "Smart Care is running…" : "Run Smart Care"), systemImage: "sparkles")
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
        .frame(width: 372)
        .foregroundStyle(Theme.textPrimary)
        .background(AuroraBackground(palette: router.section.palette))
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
                    .stroke(Color.white.opacity(0.10), lineWidth: 5.5)
                Circle()
                    .trim(from: 0, to: healthFraction)
                    .stroke(
                        AngularGradient(colors: [monitor.health.color.opacity(0.65), monitor.health.color], center: .center),
                        style: StrokeStyle(lineWidth: 5.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: monitor.health.color.opacity(0.65), radius: 5)
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(monitor.health.color)
            }
            .frame(width: 50, height: 50)
            .animation(.spring(response: 0.7, dampingFraction: 0.8), value: healthFraction)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(localizer.tr("Mac Health:"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(localizer.tr(monitor.health.rawValue))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(monitor.health.color)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.80)
                Text(DemoMode.computerName)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            PulsingDot(color: monitor.health.color)
        }
        .padding(14)
        .glassCard(cornerRadius: 16, glow: monitor.health.color)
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
            Text(localizer.tr("\(Theme.byteString(r.diskFree)) free"))
                .foregroundStyle(r.diskPercent > 90 ? Theme.glowPink : .white.opacity(0.7))
            MiniBar(value: r.diskPercent / 100, color: r.diskPercent > 90 ? Theme.glowPink : Theme.glowBlue)
        } action: {
            ("Free Up", { open(.smartCare) })
        }
    }

    private var memoryTile: some View {
        MenuTile(icon: "memorychip.fill", tint: Theme.glowPurple, title: "Memory", footer: AnyView(memoryFooter)) {
            Text(localizer.tr("Used: \(Int(r.memoryPercent)) %  ·  \(Int((Double(r.memoryUsed) / 1_073_741_824).rounded())) of \(Int((Double(r.memoryTotal) / 1_073_741_824).rounded())) GB"))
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
            Button(localizer.tr("Free Up")) { monitor.freeUpMemory() }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.glowCyan)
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
                Text(localizer.tr("Freeing…"))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
            }
        case .freed(let bytes):
            Label(localizer.tr(bytes > 50 << 20 ? "\(Theme.byteString(bytes)) freed" : "Already lean"), systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color(red: 0.35, green: 0.95, blue: 0.6))
                .transition(.scale.combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var batteryTile: some View {
        if let battery = r.battery {
            MenuTile(icon: batteryIcon(battery), tint: batteryColor(battery), title: "Battery", badge: "\(battery.percent) %", badgeColor: batteryColor(battery)) {
                Text(localizer.tr(batteryDetail(battery)))
                    .foregroundStyle(.white.opacity(0.7))
                MiniBar(value: Double(battery.percent) / 100, color: batteryColor(battery))
            }
        } else {
            MenuTile(icon: "powerplug.fill", tint: Color(red: 0.35, green: 0.95, blue: 0.7), title: "Power") {
                Text(localizer.tr("Power adapter"))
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
                    Text(mbps(down)).font(.system(size: 13, weight: .bold))
                }
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up").foregroundStyle(Theme.glowPink)
                    Text(mbps(up)).font(.system(size: 13, weight: .bold))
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
                    Button(localizer.tr("Show Wi-Fi name")) { network.askForName() }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.glowCyan.opacity(0.9))
                        .help(localizer.tr("macOS shares Wi-Fi names only with apps allowed to use Location"))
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
                Text(localizer.tr("Testing…"))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                linkButton("Stop") { network.stopSpeedTest() }
            }
        case .done:
            linkButton("Test Again") { network.runSpeedTest() }
        case .failed(let message):
            HStack(spacing: 6) {
                Text(localizer.tr(message))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                linkButton("Retry") { network.runSpeedTest() }
            }
        }
    }

    private func linkButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(localizer.tr(title), action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(Theme.glowCyan)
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
                Text(localizer.tr("A restart may help"))
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    cleanCopiedLink()
                } label: {
                    Label(localizer.tr(clipboardToast ?? "Clean Copied Link"), systemImage: clipboardToast == nil ? "link" : "checkmark.circle.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .help(localizer.tr("Strip utm_*, fbclid, gclid & tracking tags from clipboard URL"))

                Button {
                    open(.protection)
                } label: {
                    Label(localizer.tr("Scrub EXIF"), systemImage: "location.slash.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .help(localizer.tr("Open Photo & PDF Metadata Scrubber"))
            }
            .buttonStyle(.glassPill)

            HStack(spacing: 10) {
                Button {
                    open(router.section)
                } label: {
                    Label(localizer.tr("Open ClearMyMac"), systemImage: "macwindow")
                        .frame(maxWidth: .infinity)
                }
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .help(localizer.tr("Quit ClearMyMac"))
            }
            .buttonStyle(.glassPill)
        }
    }

    private func cleanCopiedLink() {
        let current = NSPasteboard.general.string(forType: .string) ?? ""
        let res = ClipboardSanitizer.sanitize(current)
        if res.didClean && !DemoMode.isEnabled {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(res.cleaned, forType: .string)
        }
        clipboardToast = res.didClean
            ? "Cleaned \(res.strippedParameters.count) tracker\(res.strippedParameters.count == 1 ? "" : "s")"
            : "Clipboard already clean"
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            clipboardToast = nil
        }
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
    @ObservedObject private var localizer = AppLocalizer.shared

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
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 16)
                Text(localizer.tr(title))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(badgeColor)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                content
            }
            .font(.system(size: 11, weight: .regular))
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
                    Button(localizer.tr(label), action: run)
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.glowCyan)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
        .glassCard(cornerRadius: 15, glow: tint)
    }
}

private struct MiniBar: View {
    let value: Double
    let color: Color

    var body: some View {
        let clamped = min(max(value, 0.03), 1)
        Capsule()
            .fill(Color.white.opacity(0.08))
            .frame(height: 4)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(color)
                    .scaleEffect(x: clamped, y: 1, anchor: .leading)
            }
            .clipShape(Capsule())
    }
}

private struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            guard values.count > 1 else { return }
            let pts = values.enumerated().map { index, v in
                CGPoint(
                    x: size.width * CGFloat(index) / CGFloat(values.count - 1),
                    y: size.height * (1 - CGFloat(min(max(v, 0), 100) / 100))
                )
            }
            var area = Path()
            area.move(to: CGPoint(x: pts[0].x, y: size.height))
            for pt in pts { area.addLine(to: pt) }
            area.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: size.height))
            area.closeSubpath()
            ctx.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [color.opacity(0.24), color.opacity(0)]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )

            var line = Path()
            line.addLines(pts)
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }
}
