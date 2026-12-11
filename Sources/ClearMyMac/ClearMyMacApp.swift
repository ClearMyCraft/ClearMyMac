import AppKit
import SwiftUI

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
                .environmentObject(statusMonitor)
                .buttonStyle(.glassPill)
                .preferredColorScheme(.dark)
                .tint(Theme.glowPurple)
                .frame(minWidth: 1020, minHeight: 660)
                .onAppear {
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
    /// Row under the pointer while the sidebar shows icons only, for the floating hint.
    @State private var sidebarHint: SidebarHint?
    @EnvironmentObject private var scan: ScanEngine
    @EnvironmentObject private var lens: SpaceLensEngine
    @EnvironmentObject private var uninstaller: UninstallerEngine
    @EnvironmentObject private var performance: PerformanceEngine
    @EnvironmentObject private var protection: ProtectionEngine
    @EnvironmentObject private var clutter: ClutterEngine
    @EnvironmentObject private var cloud: CloudCleanupEngine
    @EnvironmentObject private var aiTools: AIToolsEngine

    /// The section whose scan or cleanup is running, if any.
    private var busySection: Section? {
        if scan.isBusy { return .smartCare }
        if uninstaller.isBusy { return .applications }
        if performance.isBusy { return .performance }
        if protection.isBusy { return .protection }
        if clutter.isBusy { return .myClutter }
        if lens.isBusy { return .spaceLens }
        if cloud.isBusy { return .cloudCleanup }
        if aiTools.isBusy { return .aiTools }
        return nil
    }

    /// While the open section works, the sidebar steps back to icons so the
    /// task has the stage; it comes back as soon as the work ends.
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
                // Part of the same scene: the items sit straight on the aurora, with
                // only a soft shade (no edge) so the text stays easy to read.
                SidebarView(selection: $section, collapsed: collapsed, hint: $sidebarHint, busySection: busySection)
                    .frame(width: collapsed ? 84 : 264)
                    .frame(maxHeight: .infinity)

                VStack(spacing: 0) {
                    header
                    ZStack {
                        content
                            .id(section)
                            .transition(.asymmetric(
                                // Fade only: a zoom here read as the page changing size.
                                insertion: .opacity,
                                removal: .opacity
                            ))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(.spring(response: 0.5, dampingFraction: 0.86), value: section)
                }
                // Never let a page ask for more width than the window has: an
                // oversized page used to push the sidebar off the left edge.
                .frame(minWidth: 0, maxWidth: .infinity)
                .clipped()
            }
        }
        .coordinateSpace(.named(SidebarHint.space))
        .overlay(alignment: .topLeading) { hintBubble }
        .ignoresSafeArea()
        .animation(.spring(response: 0.42, dampingFraction: 0.85), value: collapsed)
        .environment(\.activeSection, section)
        .environment(\.motionActive, motionActive)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) { _ in updateMotion() }
        .draggableWindowBackground()
        .animation(.easeInOut(duration: 0.4), value: section)
    }

    /// Animate only while someone can see it: app in front and window on screen.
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
            // Fixed text on purpose: a tooltip that changes on click swallows the next click.
            .help("Show or hide the sidebar (⌃⌘S)")
            HStack(spacing: 12) {
                Image(systemName: section.icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(section.gradient)
                    .shadow(color: section.glow.opacity(0.7), radius: 6)
                Text(section.rawValue)
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.textGradient)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .layoutPriority(1)
            Spacer(minLength: 16)
            SoundToggle()
            // Full gauges when there's room; just icons and percentages when tight.
            ViewThatFits(in: .horizontal) {
                SystemStatusBar(compact: true)
                SystemStatusBar(compact: true, minimal: true)
            }
                .foregroundStyle(.white)
                .padding(.vertical, 11)
                .padding(.horizontal, 8)
                .liquidGlass(Capsule())
                .overlay(Capsule().strokeBorder(Theme.glassStroke, lineWidth: 0.8).allowsHitTesting(false))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        }
        .padding(.leading, 18)
        .padding(.trailing, 16)
        .padding(.top, 36)
        .padding(.bottom, 8)
    }

    /// Name of the hovered icon, floating just right of the collapsed sidebar
    /// (drawn here so the sidebar's rounded clip doesn't cut it off).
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
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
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
