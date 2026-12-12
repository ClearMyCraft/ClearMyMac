import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// Tracks ONLY which section (if any) is actively scanning or cleaning, deduplicating
/// phase updates so high-frequency progress/selection mutations inside individual engines
/// never force `RootView` or `SidebarView` to re-evaluate.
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
            if aiTools?.isBusy == true { return .aiTools }
            if uninstaller?.isBusy == true { return .applications }
            if lens?.isBusy == true { return .spaceLens }
            if clutter?.isBusy == true { return .myClutter }
            if cloud?.isBusy == true { return .cloudCleanup }
            if performance?.isBusy == true { return .performance }
            if protection?.isBusy == true { return .protection }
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
    @ObservedObject private var ignoreStore = IgnoreStore.shared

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
                .environmentObject(ignoreStore)
                .buttonStyle(.glassPill)
                .preferredColorScheme(.dark)
                .tint(Theme.brandAccent)
                .frame(minWidth: 1000, minHeight: 640)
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
        .defaultSize(DemoMode.isEnabled ? DemoMode.windowSize : CGSize(width: 1180, height: 760))
        .commands {
            CommandMenu("Tools") {
                Button("Scan Current Tool") {
                    triggerScan(for: router.section)
                }
                .keyboardShortcut("r", modifiers: [.command])

                Divider()

                ForEach(Section.allCases) { sec in
                    Button(sec.rawValue) {
                        router.section = sec
                    }
                    .keyboardShortcut(sec.shortcutKey, modifiers: [.command])
                }
            }
        }

        Settings {
            SettingsView()
        }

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

    private func triggerScan(for section: Section) {
        switch section {
        case .smartCare: engine.startScan()
        case .aiTools: aiTools.startScan()
        case .applications: uninstaller.startScan()
        case .spaceLens: lens.scan()
        case .myClutter: clutter.startScan()
        case .cloudCleanup: cloud.startScan()
        case .performance: performance.startScan()
        case .protection: protection.startScan()
        case .assistant: engine.startScan(); router.section = .smartCare
        }
    }
}

struct RootView: View {
    @Binding var section: Section
    @State private var motionActive = true
    @State private var isDropTargeted = false
    @AppStorage("sidebarCollapsed") private var sidebarCollapsed = false
    @State private var sidebarHint: SidebarHint?
    @Environment(\.openSettings) private var openSettings
    @EnvironmentObject private var busyObserver: BusyStateObserver
    @EnvironmentObject private var uninstaller: UninstallerEngine
    @EnvironmentObject private var ignoreStore: IgnoreStore

    private var busySection: Section? { busyObserver.busySection }

    var body: some View {
        ZStack {
            AuroraBackground(palette: section.palette)

            HStack(spacing: 0) {
                SidebarView(
                    selection: $section,
                    collapsed: sidebarCollapsed,
                    hint: $sidebarHint,
                    busySection: busySection,
                    excludedCount: ignoreStore.excludedPaths.count,
                    onOpenSettings: { openSettings() }
                )
                .frame(width: sidebarCollapsed ? 68 : 216)
                .frame(maxHeight: .infinity)

                VStack(spacing: 0) {
                    header
                    GlowDivider()
                    ZStack {
                        content
                            .id(section)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(minWidth: 0, maxWidth: .infinity)
                .clipped()
            }

            if isDropTargeted {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.65))
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Section.applications.glow, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                        .padding(14)
                    VStack(spacing: 10) {
                        Image(systemName: "shippingbox.and.arrow.backward.fill")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(Section.applications.glow)
                        Text("Drop Application to Inspect & Uninstall")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Finds the .app bundle alongside all ~/Library caches, preferences, and containers")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .coordinateSpace(.named(SidebarHint.space))
        .overlay(alignment: .topLeading) { hintBubble }
        .ignoresSafeArea()
        .environment(\.activeSection, section)
        .environment(\.motionActive, motionActive)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) { _ in updateMotion() }
        .draggableWindowBackground()
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        guard !DemoMode.isEnabled else { return false }
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            handled = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let u = item as? URL {
                    url = u
                } else {
                    url = nil
                }
                guard let url, url.pathExtension.lowercased() == "app" else { return }
                Task { @MainActor in
                    if uninstaller.inspectDroppedApps([url]) {
                        section = .applications
                    }
                }
            }
        }
        return handled
    }

    private func updateMotion() {
        let window = NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true } ?? NSApp.mainWindow
        let visible = window.map { $0.occlusionState.contains(.visible) && !$0.isMiniaturized } ?? true
        motionActive = NSApp.isActive && visible
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                sidebarCollapsed.toggle()
                sidebarHint = nil
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("s", modifiers: [.command, .control])
            .help("Toggle Sidebar (⌃⌘S)")

            HStack(spacing: 8) {
                Image(systemName: section.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(section.glow)
                Text(section.rawValue)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }

            Spacer(minLength: 16)

            SystemStatusBar(compact: true)
                .padding(.vertical, 5)
                .padding(.horizontal, 10)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                )
        }
        .padding(.horizontal, 18)
        .padding(.top, 32)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var hintBubble: some View {
        if sidebarCollapsed, let hint = sidebarHint {
            Text(hint.section.rawValue)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(red: 0.12, green: 0.13, blue: 0.17))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                )
                .fixedSize()
                .offset(x: hint.frame.maxX + 14, y: hint.frame.midY - 13)
                .allowsHitTesting(false)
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
