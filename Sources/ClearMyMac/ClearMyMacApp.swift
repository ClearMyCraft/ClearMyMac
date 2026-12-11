import AppKit
import Combine
import SwiftUI

/// Tracks ONLY which section (if any) is actively scanning or cleaning, deduplicating
/// phase updates so high-frequency progress/selection mutations inside individual engines
/// never force `RootView`, `SidebarView`, or `AuroraBackground` to re-evaluate.
@MainActor
final class BusyStateObserver: ObservableObject {
    @Published private(set) var busySection: Section? = nil
    private var cancellables = Set<AnyCancellable>()
    private var bound = false

    func bind(
        scan: ScanEngine,
        uninstaller: UninstallerEngine,
        performance: PerformanceEngine,
        protection: ProtectionEngine,
        clutter: ClutterEngine,
        lens: SpaceLensEngine,
        cloud: CloudCleanupEngine,
        aiTools: AIToolsEngine
    ) {
        guard !bound else { return }
        bound = true

        let compute: () -> Section? = { [weak scan, weak uninstaller, weak performance, weak protection, weak clutter, weak lens, weak cloud, weak aiTools] in
            if scan?.isBusy == true { return .smartCare }
            if uninstaller?.isBusy == true { return .applications }
            if performance?.isBusy == true { return .performance }
            if protection?.isBusy == true { return .protection }
            if clutter?.isBusy == true { return .myClutter }
            if lens?.isBusy == true { return .spaceLens }
            if cloud?.isBusy == true { return .cloudCleanup }
            if aiTools?.isBusy == true { return .aiTools }
            return nil
        }

        Publishers.Merge8(
            scan.$phase.map { _ in () },
            uninstaller.$phase.map { _ in () },
            performance.$phase.map { _ in () },
            protection.$phase.map { _ in () },
            clutter.$phase.map { _ in () },
            lens.$phase.map { _ in () },
            cloud.$phase.map { _ in () },
            aiTools.$phase.map { _ in () }
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            guard let self else { return }
            let next = compute()
            if self.busySection != next {
                self.busySection = next
            }
        }
        .store(in: &cancellables)
    }
}

@main
struct ClearMyMacApp: App {
    @StateObject private var engine = ScanEngine()
    @StateObject private var lens = SpaceLensEngine()
    @StateObject private var uninstaller = UninstallerEngine()
    @StateObject private var performance = PerformanceEngine()
    @StateObject private var protection = ProtectionEngine()
    @StateObject private var clutter = ClutterEngine()
    @StateObject private var cloud = CloudCleanupEngine()
    @StateObject private var aiTools = AIToolsEngine()
    @StateObject private var busyObserver = BusyStateObserver()
    @StateObject private var statusMonitor = SystemStatusMonitor()
    @StateObject private var router = AppRouter()
    @StateObject private var network = NetworkInfo()

    var body: some Scene {
        Window("ClearMyMac", id: "main") {
            RootView(section: $router.section)
                .environmentObject(engine)
                .environmentObject(lens)
                .environmentObject(uninstaller)
                .environmentObject(performance)
                .environmentObject(protection)
                .environmentObject(clutter)
                .environmentObject(cloud)
                .environmentObject(aiTools)
                .environmentObject(busyObserver)
                .environmentObject(statusMonitor)
                .buttonStyle(.glassPill)
                .preferredColorScheme(.dark)
                .tint(Theme.glowPurple)
                .frame(minWidth: 1020, minHeight: 660)
                .onAppear {
                    busyObserver.bind(
                        scan: engine,
                        uninstaller: uninstaller,
                        performance: performance,
                        protection: protection,
                        clutter: clutter,
                        lens: lens,
                        cloud: cloud,
                        aiTools: aiTools
                    )
                    statusMonitor.start()
                    if DemoMode.isEnabled {
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(300))
                            DemoMode.arrangeWindows(menuBarPanel: MenuBarPanel()
                                .environmentObject(statusMonitor)
                                .environmentObject(network)
                                .environmentObject(router)
                                .environmentObject(engine))
                        }
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(DemoMode.isEnabled ? DemoMode.windowSize : CGSize(width: 1200, height: 780))

        MenuBarExtra {
            MenuBarPanel()
                .environmentObject(statusMonitor)
                .environmentObject(network)
                .environmentObject(router)
                .environmentObject(engine)
        } label: {
            MenuBarLabel()
                .environmentObject(statusMonitor)
        }
        .menuBarExtraStyle(.window)
    }
}

/// One continuous glass scene: the aurora fills the whole window and the
/// sidebar floats on it as a glass panel instead of a separate column.
struct RootView: View {
    @Binding var section: Section
    @State private var motionActive = true
    @AppStorage("sidebarCollapsed") private var sidebarCollapsed = false
    @State private var sidebarHint: SidebarHint?
    @EnvironmentObject private var busyObserver: BusyStateObserver

    private var busySection: Section? { busyObserver.busySection }
    private var collapsed: Bool { sidebarCollapsed || busySection == section }

    var body: some View {
        ZStack {
            AuroraBackground(palette: section.palette)
            LinearGradient(colors: [Color.black.opacity(0.22), Color.black.opacity(0.08), .clear],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: collapsed ? 220 : 420)
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)

            HStack(spacing: 0) {
                SidebarView(selection: $section, collapsed: collapsed, hint: $sidebarHint, busySection: busySection)
                    .frame(width: collapsed ? 84 : 264)
                    .frame(maxHeight: .infinity)

                VStack(spacing: 0) {
                    header
                    ZStack {
                        content
                            .id(section)
                            .transition(.opacity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(.easeOut(duration: 0.16), value: section)
                }
                .frame(minWidth: 0, maxWidth: .infinity)
                .clipped()
            }
        }
        .coordinateSpace(.named(SidebarHint.space))
        .overlay(alignment: .topLeading) { hintBubble }
        .ignoresSafeArea()
        .animation(.spring(response: 0.3, dampingFraction: 0.88), value: collapsed)
        .environment(\.activeSection, section)
        .environment(\.motionActive, motionActive)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) { _ in updateMotion() }
        .draggableWindowBackground()
    }

    private func updateMotion() {
        let window = NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true } ?? NSApp.mainWindow
        let visible = window.map { $0.occlusionState.contains(.visible) && !$0.isMiniaturized } ?? true
        motionActive = NSApp.isActive && visible
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                sidebarCollapsed.toggle()
                sidebarHint = nil
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.glassPill)
            .keyboardShortcut("s", modifiers: [.command, .control])
            .help("Show or hide the sidebar (⌃⌘S)")
            HStack(spacing: 12) {
                Image(systemName: section.icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(section.gradient)
                    .shadow(color: section.glow.opacity(0.65), radius: 5)
                Text(section.rawValue)
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.textGradient)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .layoutPriority(1)
            Spacer(minLength: 16)
            SoundToggle()
            SystemStatusBar(compact: true)
                .foregroundStyle(.white)
                .padding(.vertical, 11)
                .padding(.horizontal, 8)
                .liquidGlass(Capsule())
                .overlay(Capsule().strokeBorder(Theme.glassStroke, lineWidth: 0.8).allowsHitTesting(false))
                .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
        }
        .padding(.leading, 18)
        .padding(.trailing, 16)
        .padding(.top, 36)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var hintBubble: some View {
        if collapsed, let hint = sidebarHint {
            Text(hint.section.rawValue)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(
                    Capsule().fill(LinearGradient(colors: [hint.section.glow.opacity(0.95), hint.section.glow.opacity(0.65)], startPoint: .leading, endPoint: .trailing))
                )
                .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.8))
                .shadow(color: hint.section.glow.opacity(0.6), radius: 10)
                .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
                .fixedSize()
                .offset(x: hint.frame.maxX + 22, y: hint.frame.midY - 15)
                .allowsHitTesting(false)
                .transition(.opacity)
                .id(hint.section)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch section {
        case .smartCare: SmartScanView()
        case .spaceLens: SpaceLensView()
        case .applications: UninstallerView()
        case .performance: PerformanceView()
        case .protection: ProtectionView()
        case .myClutter: MyClutterView()
        case .cloudCleanup: CloudCleanupView()
        case .aiTools: AIToolsView()
        case .assistant: AssistantView(selection: $section)
        }
    }
}
