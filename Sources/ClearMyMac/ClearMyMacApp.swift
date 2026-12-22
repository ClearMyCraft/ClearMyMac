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
enum ClearMyMacEntry {
    static func main() {
        if CommandLine.arguments.contains("--cli") {
            Task {
                let code = await CLIRunner.run(arguments: Array(CommandLine.arguments.dropFirst()))
                Foundation.exit(code)
            }
            dispatchMain()
        } else {
            ClearMyMacApp.main()
        }
    }
}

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
    @StateObject private var router = AppRouter.shared
    @StateObject private var network = NetworkInfo()
    @ObservedObject private var ignoreStore = IgnoreStore.shared
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some Scene {
        Window("ClearMyMac", id: "main") {
            RootView(section: $router.section)
                .environment(\.locale, localizer.locale)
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
                    TrashSentinel.shared.startIfEnabled()
                    let finder = FinderIntegrationManager.shared
                    finder.onOpenFolderInSpaceLens = { url in
                        lens.rootKind = .custom(url)
                        lens.scan()
                        router.section = .spaceLens
                    }
                    finder.onOpenAppInUninstaller = { url in
                        if uninstaller.inspectDroppedApps([url]) {
                            router.section = .applications
                        }
                    }
                    finder.registerNSServicesProvider()
                    finder.handleLaunchArguments()
                    if DemoMode.isEnabled {
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(300))
                            DemoMode.arrangeWindows(menuBarPanel: MenuBarPanel()
                                .environment(\.locale, localizer.locale)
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
        .commands {
            CommandMenu(localizer.tr("Tools")) {
                Button(localizer.tr("Scan Current Tool")) {
                    triggerScan(for: router.section)
                }
                .keyboardShortcut("r", modifiers: [.command])

                Divider()

                ForEach(Section.allCases) { sec in
                    Button(sec.localizedTitle) {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                            router.section = sec
                        }
                    }
                    .keyboardShortcut(sec.shortcutKey, modifiers: [.command])
                }
            }
        }

        Settings {
            SettingsView()
                .environment(\.locale, localizer.locale)
        }

        MenuBarExtra {
            MenuBarPanel()
                .environment(\.locale, localizer.locale)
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

/// Continuous liquid-glass scene: the drifting aurora fills the window and
/// the sidebar floats directly over it with smooth transitions between tools.
struct RootView: View {
    @Binding var section: Section
    @State private var motionActive = true
    @State private var isDropTargeted = false
    @AppStorage("sidebarCollapsed") private var sidebarCollapsed = false
    @State private var sidebarHint: SidebarHint?
    @State private var showHistorySheet = false
    @State private var showSystemDataSheet = false
    @Environment(\.openSettings) private var openSettings
    @EnvironmentObject private var busyObserver: BusyStateObserver
    @EnvironmentObject private var uninstaller: UninstallerEngine
    @EnvironmentObject private var lens: SpaceLensEngine
    @EnvironmentObject private var ignoreStore: IgnoreStore
    @ObservedObject private var trashSentinel = TrashSentinel.shared
    @ObservedObject private var scheduleManager = ScheduleManager.shared
    @ObservedObject private var localizer = AppLocalizer.shared
    @EnvironmentObject private var statusMonitor: SystemStatusMonitor

    private var busySection: Section? { busyObserver.busySection }

    var body: some View {
        ZStack {
            AuroraBackground(palette: section.palette)

            LinearGradient(
                colors: [Color.black.opacity(0.24), Color.black.opacity(0.08), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: sidebarCollapsed ? 200 : 400)
            .frame(maxWidth: .infinity, alignment: .leading)
            .allowsHitTesting(false)

            HStack(spacing: 0) {
                SidebarView(
                    selection: $section,
                    collapsed: sidebarCollapsed,
                    hint: $sidebarHint,
                    busySection: busySection,
                    excludedCount: ignoreStore.excludedPaths.count,
                    onOpenSettings: { openSettings() }
                )
                .frame(width: sidebarCollapsed ? 82 : 250)
                .frame(maxHeight: .infinity)

                VStack(spacing: 0) {
                    header
                    sentinelAndStorageBanners
                    ZStack {
                        content
                            .id(section)
                            .transition(.opacity.combined(with: .scale(scale: 0.988)))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(.spring(response: 0.28, dampingFraction: 0.88), value: section)
                }
                .frame(minWidth: 0, maxWidth: .infinity)
                .clipped()
            }

            if isDropTargeted {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.62))
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Section.applications.glow, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                        .padding(16)
                    VStack(spacing: 12) {
                        OverviewIconTile(icon: "shippingbox.and.arrow.backward.fill", tint: OverviewTint.ocean)
                        Text(localizer.tr("Drop Application to Inspect & Uninstall"))
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(localizer.tr("Reveals the .app bundle alongside all ~/Library caches, preferences, and containers"))
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(28)
                    .glassCard(cornerRadius: 22, glow: Section.applications.glow)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .coordinateSpace(.named(SidebarHint.space))
        .overlay(alignment: .topLeading) { hintBubble }
        .ignoresSafeArea()
        .animation(.spring(response: 0.30, dampingFraction: 0.88), value: sidebarCollapsed)
        .animation(.easeOut(duration: 0.16), value: isDropTargeted)
        .environment(\.activeSection, section)
        .environment(\.motionActive, motionActive)
        .environment(\.locale, localizer.locale)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedProviders(providers)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didDeminiaturizeNotification)) { _ in updateMotion() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)) { _ in updateMotion() }
        .task { updateMotion() }
        .sheet(isPresented: $showHistorySheet) {
            CleanupHistorySheetView()
                .environment(\.locale, localizer.locale)
        }
        .sheet(isPresented: $showSystemDataSheet) {
            SystemDataExplainerSheetView()
                .environment(\.locale, localizer.locale)
        }
        .draggableWindowBackground()
    }

    @ViewBuilder
    private var sentinelAndStorageBanners: some View {
        if let detected = trashSentinel.latestDetection {
            HStack(spacing: 12) {
                Image(systemName: "trash.slash.fill")
                    .foregroundStyle(Theme.glowCyan)
                Text("\(detected.appName).app moved to Trash — \(detected.leftovers.count) ~/Library leftover\(detected.leftovers.count == 1 ? "" : "s") (\(Theme.byteString(detected.totalLeftoverBytes))) found.")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Button(localizer.tr("Inspect Leftovers")) {
                    trashSentinel.dismissAlert()
                    uninstaller.startScan()
                    section = .applications
                }
                .buttonStyle(.glow)
                .controlSize(.small)
                Button {
                    trashSentinel.dismissAlert()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassCard(cornerRadius: 10, glow: Theme.glowCyan)
            .padding(.horizontal, 22)
            .padding(.bottom, 6)
        } else if !DemoMode.isEnabled,
                  scheduleManager.lowStorageAlertEnabled,
                  statusMonitor.reading.diskFree > 0,
                  statusMonitor.reading.diskFree < Int64(scheduleManager.lowStorageThresholdGB) * 1_073_741_824 {
            HStack(spacing: 10) {
                Image(systemName: "internaldrive.trianglebadge.exclamationmark")
                    .foregroundStyle(.orange)
                Text("Low free disk space (\(Theme.byteString(statusMonitor.reading.diskFree)) < \(scheduleManager.lowStorageThresholdGB) GB threshold).")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Button(localizer.tr("Explain System Data")) { showSystemDataSheet = true }
                    .buttonStyle(.glassPill)
                    .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .glassCard(cornerRadius: 10, glow: .orange)
            .padding(.horizontal, 22)
            .padding(.bottom, 6)
        }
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
                guard let url else { return }
                Task { @MainActor in
                    if url.pathExtension.lowercased() == "app" {
                        if uninstaller.inspectDroppedApps([url]) {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                section = .applications
                            }
                        }
                    } else if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                        lens.rootKind = .custom(url)
                        lens.scan()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            section = .spaceLens
                        }
                    }
                }
            }
        }
        return handled
    }

    private func updateMotion() {
        let window = NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true } ?? NSApp.mainWindow
        let visible = window.map { $0.occlusionState.contains(.visible) && !$0.isMiniaturized } ?? true
        // Reduce Motion stops every looping effect (aurora drift, hero bob, halo spin, busy dots).
        motionActive = NSApp.isActive && visible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                sidebarCollapsed.toggle()
                sidebarHint = nil
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.glassPill)
            .keyboardShortcut("s", modifiers: [.command, .control])
            .help(localizer.tr("Show or hide the sidebar (⌃⌘S)"))

            HStack(spacing: 10) {
                Image(systemName: section.icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(section.gradient)
                    .shadow(color: section.glow.opacity(0.55), radius: 5)
                Text(section.localizedTitle)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(Theme.textGradient)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .layoutPriority(2)

            Spacer(minLength: 8)

            Button {
                showSystemDataSheet = true
            } label: {
                Label(localizer.t("top.systemData"), systemImage: "internaldrive.fill")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(.glassPill)
            .fixedSize()
            .help(localizer.tr("Plain-language breakdown of macOS System Data & known storage bugs"))

            Button {
                showHistorySheet = true
            } label: {
                Label(localizer.t("top.history"), systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(.glassPill)
            .fixedSize()
            .help(localizer.tr("Cleanup history, 1-click Trash restore & storage growth trends"))

            SoundToggle()

            SystemStatusBar(compact: true)
                .foregroundStyle(.white)
                .padding(.vertical, 9)
                .padding(.horizontal, 8)
                .liquidGlass(Capsule())
                .overlay(Capsule().strokeBorder(Theme.glassStroke, lineWidth: 0.8).allowsHitTesting(false))
                .shadow(color: .black.opacity(0.18), radius: 7, y: 3)
        }
        .padding(.leading, 18)
        .padding(.trailing, 18)
        .padding(.top, 34)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var hintBubble: some View {
        if sidebarCollapsed, let hint = sidebarHint {
            Text(hint.section.localizedTitle)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(
                    Capsule().fill(LinearGradient(
                        colors: [hint.section.glow.opacity(0.92), hint.section.glow.opacity(0.65)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ))
                )
                .overlay(Capsule().strokeBorder(.white.opacity(0.32), lineWidth: 0.8))
                .shadow(color: hint.section.glow.opacity(0.50), radius: 8)
                .shadow(color: .black.opacity(0.28), radius: 5, y: 2)
                .fixedSize()
                .offset(x: hint.frame.maxX + 18, y: hint.frame.midY - 14)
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
