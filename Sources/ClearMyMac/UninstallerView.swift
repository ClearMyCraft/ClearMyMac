import AppKit
import SwiftUI
import ScanningCore
import ToolkitScanning
import UninstallerScanning

struct UninstallerView: View {
    @EnvironmentObject private var engine: UninstallerEngine

    private var stageID: String {
        switch engine.phase {
        case .idle: return "idle"
        case .scanning: return "scanning"
        case .uninstalling: return "uninstalling"
        case .removingLeftovers: return "removing"
        case .browsing: return engine.showOverview ? "overview" : "browser"
        case .done: return "done"
        case .failed: return "failed"
        }
    }

    var body: some View {
        ZStack {
            switch engine.phase {
            case .idle: UninstallIntroView()
            case .scanning: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: { engine.cancel() })
            case .uninstalling(let appName): RingView(progress: engine.progress, subtitle: "Uninstalling \(appName)…", onCancel: nil)
            case .removingLeftovers: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: nil)
            case .browsing:
                if engine.showOverview {
                    AppsOverviewView()
                } else {
                    UninstallBrowserView()
                }
            case .done(let freed, let failed): UninstallCleanedView(freed: freed, failed: failed)
            case .failed(let message): UninstallFailureView(message: message)
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: stageID)
    }
}

struct UninstallIntroView: View {
    @EnvironmentObject private var engine: UninstallerEngine

    var body: some View {
        SectionHero(
            section: .applications,
            title: "Applications",
            subtitle: "Uninstall apps cleanly together with hidden ~/Library preferences, caches, and containers.",
            features: [
                HeroFeature(icon: "xmark.app.fill", title: "Complete app + ~/Library leftover removal"),
                HeroFeature(icon: "square.and.arrow.down.fill", title: "Drag & drop any .app onto this window to inspect instantly"),
                HeroFeature(icon: "archivebox.fill", title: "Orphan leftovers from previously deleted apps"),
                HeroFeature(icon: "externaldrive.fill", title: "Forgotten .dmg & .pkg installers"),
            ],
            satellites: ["shippingbox.fill", "xmark.app.fill", "archivebox.fill", "square.and.arrow.down.fill"],
            action: { engine.startScan() }
        )
    }
}

struct UninstallBrowserView: View {
    @EnvironmentObject private var engine: UninstallerEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var pendingApp: InstalledApplication?
    @State private var confirmBatch = false
    @State private var confirmFiles = false

    var body: some View {
        VStack(spacing: 0) {
            header
            GlowDivider()
            ScrollView {
                LazyVStack(spacing: 8) {
                    switch engine.browserTab {
                    case .applications:
                        appRows
                    case .leftovers:
                        leftoverRows
                    case .installers:
                        installerRows
                    case .updates:
                        updateRows
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
            }
            footer
        }
        .confirmationDialog(
            "Uninstall \(pendingApp?.name ?? "")?",
            isPresented: Binding(
                get: { pendingApp != nil },
                set: { if !$0 { pendingApp = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(
                "Uninstall \(pendingApp?.name ?? "") (\(Theme.byteString(pendingApp.map { engine.planBytes(for: $0) } ?? 0)))",
                role: .destructive
            ) {
                if let app = pendingApp {
                    Task { await engine.uninstall(app) }
                }
                pendingApp = nil
            }
            Button("Cancel", role: .cancel) { pendingApp = nil }
        } message: {
            Text(engine.moveToTrash
                ? "The app and selected related files are moved to the Trash — you can restore them."
                : "The app and selected related files are deleted permanently. This cannot be undone.")
        }
        .confirmationDialog(
            engine.browserTab == .installers
                ? "Remove \(engine.installerSelection.count) installer file\(engine.installerSelection.count == 1 ? "" : "s") (\(Theme.byteString(engine.selectedInstallerBytes)))?"
                : "Remove \(engine.leftoverSelection.count) leftover item\(engine.leftoverSelection.count == 1 ? "" : "s") (\(Theme.byteString(engine.leftoverBytes)))?",
            isPresented: $confirmFiles,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if engine.browserTab == .installers {
                    Task { await engine.removeSelectedInstallers() }
                } else {
                    Task { await engine.removeSelectedLeftovers() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(filesMessage)
        }
        .confirmationDialog(
            "Uninstall \(engine.appSelection.count) app\(engine.appSelection.count == 1 ? "" : "s")?",
            isPresented: $confirmBatch,
            titleVisibility: .visible
        ) {
            Button(
                "Uninstall \(engine.appSelection.count) app\(engine.appSelection.count == 1 ? "" : "s") (\(Theme.byteString(engine.selectedAppsBytes)))",
                role: .destructive
            ) {
                Task { await engine.uninstallSelected() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(batchMessage)
        }
    }

    private var filesMessage: String {
        let names = engine.browserTab == .installers
            ? engine.selectedInstallers.map(\.name)
            : engine.selectedLeftovers.map(\.name)
        let how = engine.moveToTrash
            ? "They're moved to the Trash, so you can still restore them."
            : "They're deleted permanently. This cannot be undone."
        return overviewNameList(names) + "\n\nOnly \(engine.scopeName) is affected. " + how
    }

    private var batchMessage: String {
        let names = engine.selectedApps.prefix(6).map(\.name).joined(separator: ", ")
        let more = engine.appSelection.count > 6 ? " and \(engine.appSelection.count - 6) more" : ""
        let how = engine.moveToTrash
            ? "They're moved to the Trash with their preferences, caches and containers — you can restore them. Running apps are quit first."
            : "They're deleted permanently with their preferences, caches and containers. This cannot be undone. Running apps are quit first."
        return "\(names)\(more).\n\n\(how)"
    }

    @ViewBuilder
    private var appRows: some View {
        ForEach(engine.visibleApps) { app in
            AppRow(
                app: app,
                plan: engine.appPlans[app.id],
                isExpanded: engine.expandedApps.contains(app.id),
                isSelected: engine.appSelection.contains(app.id),
                onToggleSelect: { engine.toggleAppSelection(app) },
                onToggleExpand: { engine.toggleExpand(app) },
                onUninstall: {
                    guard !app.isSystem else { return }
                    engine.loadPlan(for: app)
                    pendingApp = app
                },
                onExclude: { engine.excludeApp(app) }
            )
        }
        if let apps = engine.results?.applications, apps.isEmpty {
            VStack(spacing: 10) {
                Spacer().frame(height: 40)
                Image(systemName: "shippingbox")
                    .font(.system(size: 40))
                    .foregroundStyle(Theme.textTertiary)
                Text(localizer.tr("No removable applications found"))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var leftoverRows: some View {
        let leftovers = engine.visibleLeftovers
        if !leftovers.isEmpty {
            ForEach(leftovers) { leftover in
                LeftoverRow(
                    leftover: leftover,
                    isSelected: engine.leftoverSelection.contains(leftover.id),
                    onToggle: { engine.toggleLeftover(leftover) },
                    onExclude: { engine.excludeLeftover(leftover) }
                )
            }
        } else {
            VStack(spacing: 10) {
                Spacer().frame(height: 40)
                Image(systemName: "sparkles")
                    .font(.system(size: 40))
                    .foregroundStyle(Theme.accent)
                Text(localizer.tr("No leftovers — every app's files are accounted for"))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            OverviewBackButton { engine.backToOverview() }
            VStack(alignment: .leading, spacing: 0) {
            OverviewBreadcrumb(parent: "Applications", current: engine.scopeName)
            if engine.browserTab == .updates {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("\(engine.updateCandidates.filter(\.isUpdateAvailable).count)")
                            .font(.system(size: 26, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                        Text(localizer.tr("updates found · check-only by default"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                        Text(localizer.tr("OFFLINE BY DEFAULT · OPT-IN NETWORK"))
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Theme.glowCyan)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(Theme.glowCyan.opacity(0.14)))
                    }
                }
            } else if engine.browserTab == .installers {
                VStack(alignment: .leading, spacing: 2) {
                        Text(Theme.byteString(engine.installerBytes))
                            .font(.system(size: 26, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                        Text(localizer.tr("in installer files (Downloads and Desktop)"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                } else if engine.browserTab == .applications {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(engine.visibleApps.count)")
                                .font(.system(size: 26, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.textPrimary)
                            Text(localizer.tr(appsCaption))
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        if engine.protectedAppCount > 0 {
                            Text(localizer.tr("\(engine.protectedAppCount) system apps hidden"))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Theme.byteString(engine.allLeftoverBytes))
                            .font(.system(size: 26, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                        Text(localizer.tr("in leftovers from uninstalled apps"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            Spacer()
            if engine.browserTab != .installers && engine.browserTab != .updates {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                    TextField(localizer.tr(engine.browserTab == .applications ? "Filter apps…" : "Filter leftovers…"), text: $engine.searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .frame(width: 150)
                    if !engine.searchText.isEmpty {
                        Button {
                            engine.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            }
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 10) {
                    if engine.browserTab == .updates {
                        Button {
                            Task { await engine.checkAppUpdatesOptIn() }
                        } label: {
                            Label(localizer.tr(engine.isCheckingUpdates ? "Checking…" : "Check Without Installing"), systemImage: "arrow.triangle.2.circlepath")
                                .padding(.horizontal, 6)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glow)
                        .disabled(engine.isCheckingUpdates)
                    } else if engine.browserTab == .installers {
                        Button(localizer.tr(engine.installerSelection.count == engine.installers.count ? "Deselect All" : "Select All")) {
                            engine.selectAllInstallers(engine.installerSelection.count != engine.installers.count)
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                        Button {
                            confirmFiles = true
                        } label: {
                            Text(localizer.tr(engine.installerSelection.isEmpty
                                ? "Remove Selected"
                                : "Remove \(engine.installerSelection.count) (\(Theme.byteString(engine.selectedInstallerBytes)))"))
                                .padding(.horizontal, 6)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glow)
                        .disabled(engine.installerSelection.isEmpty)
                    } else if engine.browserTab == .leftovers {
                        Button(localizer.tr("Select All")) { engine.selectAllLeftovers(true) }
                            .buttonStyle(.link)
                            .font(.caption)
                        Button(localizer.tr("Deselect All")) { engine.selectAllLeftovers(false) }
                            .buttonStyle(.link)
                            .font(.caption)
                        Button {
                            if engine.leftoverSelection.isEmpty {
                                engine.selectAllLeftovers(true)
                            } else {
                                confirmFiles = true
                            }
                        } label: {
                            Text(localizer.tr(engine.leftoverSelection.isEmpty
                                ? "Select Leftovers"
                                : "Remove \(engine.leftoverSelection.count) Selected (\(Theme.byteString(engine.leftoverBytes)))"))
                                .padding(.horizontal, 6)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glow)
                        .disabled(engine.leftoverSelection.isEmpty)
                    } else {
                        Button(localizer.tr(allAppsSelected ? "Deselect All" : "Select All")) {
                            engine.selectAllApps(!allAppsSelected)
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                        Button {
                            confirmBatch = true
                        } label: {
                            Label(
                                localizer.tr(engine.appSelection.isEmpty
                                    ? "Uninstall Selected"
                                    : "Uninstall \(engine.appSelection.count) Apps"),
                                systemImage: "trash"
                            )
                            .padding(.horizontal, 4)
                        }
                        .controlSize(.large)
                        .buttonStyle(.glow)
                        .disabled(engine.appSelection.isEmpty)
                    }
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    private var allAppsSelected: Bool {
        let visible = engine.visibleApps
        return !visible.isEmpty && visible.allSatisfy { engine.appSelection.contains($0.id) }
    }

    private var appsCaption: String {
        let bytes = Theme.byteString(engine.visibleApps.map(\.bytes).reduce(0, +))
        switch engine.appFilter {
        case .all: return "removable apps · \(bytes) total"
        case .unused: return "apps not opened in over 2 months · \(bytes)"
        case .largest: return "apps, largest first · \(bytes)"
        }
    }

    @AppStorage(AppUpdaterScanner.optInDefaultsKey) private var optInUpdaterEnabled = false

    @ViewBuilder
    private var updateRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle(localizer.tr("Allow Opt-In Network Update Checks (Appcast XML Feeds & Homebrew Casks)"), isOn: $optInUpdaterEnabled)
                    .toggleStyle(.glassCheck)
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Button(localizer.tr("Refresh Local App List (Offline)")) {
                    engine.refreshLocalUpdaterInventory()
                }
                .buttonStyle(.glassPill)
                .controlSize(.small)
            }
            Text(localizer.tr(engine.updaterStatusMessage ?? "All other ClearMyMac scanners remain 100% offline. Nothing is ever downloaded or installed automatically."))
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(14)
        .glassCard(cornerRadius: 10, glow: Theme.glowCyan)

        if engine.updateCandidates.isEmpty {
            VStack(spacing: 10) {
                Spacer().frame(height: 30)
                Image(systemName: "arrow.down.app")
                    .font(.system(size: 38))
                    .foregroundStyle(Theme.textTertiary)
                Text(localizer.tr("Click Refresh Local App List (Offline) or Check Without Installing"))
                    .foregroundStyle(Theme.textSecondary)
            }
        }

        ForEach(engine.updateCandidates) { item in
            HStack(spacing: 12) {
                Image(nsImage: FileIcon.image(forPath: item.appURL.path))
                    .resizable()
                    .frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.appName)
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(localizer.tr(item.channel.rawValue))
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.10)))
                            .foregroundStyle(Theme.textSecondary)
                        if item.isUpdateAvailable, let latest = item.availableVersion {
                            Text("\(item.currentVersion) → \(latest)")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Theme.glowCyan.opacity(0.18)))
                                .foregroundStyle(Theme.glowCyan)
                        } else {
                            Text("v\(item.currentVersion)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    if let notes = item.releaseNotesSummary, !notes.isEmpty {
                        Text(localizer.tr(notes))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                    } else {
                        Text(localizer.tr("Why safe: \(item.safetyReason)"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if item.isUpdateAvailable {
                    if item.caskToken != nil {
                        Button(localizer.tr("Upgrade Cask")) {
                            Task { await engine.upgradeBrewCask(item) }
                        }
                        .buttonStyle(.glow)
                        .controlSize(.small)
                        .disabled(engine.isCheckingUpdates)
                    } else if let url = item.downloadOrReleaseURL {
                        Button(localizer.tr("Release Page ↗")) {
                            NSWorkspace.shared.open(url)
                        }
                        .buttonStyle(.glassPill)
                        .controlSize(.small)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .glassCard(cornerRadius: 10)
        }
    }

    @ViewBuilder
    private var installerRows: some View {
        ForEach(engine.installers) { file in
            InstallerRow(
                file: file,
                isSelected: engine.installerSelection.contains(file.id),
                onToggle: { engine.toggleInstaller(file) }
            )
        }
        if engine.installers.isEmpty {
            VStack(spacing: 10) {
                Spacer().frame(height: 40)
                Image(systemName: "shippingbox")
                    .font(.system(size: 40))
                    .foregroundStyle(Theme.textTertiary)
                Text(localizer.tr("No installer files in Downloads or on the Desktop"))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var installedBytes: String {
        Theme.byteString(engine.results?.applications.map(\.bytes).reduce(0, +) ?? 0)
    }

    private var footer: some View {
        HStack {
            Toggle(localizer.tr("Move to Trash (safe removal)"), isOn: $engine.moveToTrash)
                .font(.caption)
                .toggleStyle(.glassCheck)
            Spacer()
            Text(localizer.tr(engine.browserTab == .updates
                ? "Opt-in check-only mode · zero background network activity when closed"
                : engine.browserTab == .installers
                ? "\(engine.installerSelection.count) selected · \(Theme.byteString(engine.selectedInstallerBytes))"
                : engine.browserTab == .applications
                ? (engine.appSelection.isEmpty
                    ? "Tick apps to uninstall several at once · expand one to review its related files"
                    : "\(engine.appSelection.count) selected · \(Theme.byteString(engine.selectedAppsBytes)) including related files")
                : "\(engine.leftoverSelection.count) selected · \(Theme.byteString(engine.leftoverBytes))"))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
        .glassBar()
    }
}

struct AppRow: View {
    let app: InstalledApplication
    let plan: UninstallerEngine.AppPlan?
    let isExpanded: Bool
    let isSelected: Bool
    let onToggleSelect: () -> Void
    let onToggleExpand: () -> Void
    let onUninstall: () -> Void
    var onExclude: (() -> Void)? = nil

    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: onToggleSelect) {
                    GlassCheck(isOn: isSelected, size: 22)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Image(nsImage: FileIcon.image(forPath: app.url.path))
                    .resizable()
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(app.name)
                            .font(.system(size: 14, weight: .medium))
                            .lineLimit(1)
                        if let version = app.version, !version.isEmpty {
                            Text(version)
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                        }
                        if app.isSystem {
                            Text(localizer.tr("System"))
                                .font(.system(size: 9, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.gray.opacity(0.18)))
                                .foregroundStyle(.gray)
                        }
                    }
                    Text(app.url.path)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Text(Theme.byteString(app.bytes))
                    .font(.system(size: 13, weight: .medium))
                    .monospacedDigit()
                Button(localizer.tr("Uninstall")) { onUninstall() }
                    .controlSize(.small)
                    .buttonStyle(.glow)
                    .disabled(app.isSystem)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(HoverHighlight(active: hover || isSelected, cornerRadius: 10))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .accessibleRow(selected: isSelected, toggle: onToggleSelect) { onToggleExpand() }
            .fileContextMenu(url: app.url, onExclude: onExclude)

            if isExpanded {
                GlowDivider().opacity(0.6)
                GroupDetailArea(app: app, plan: plan)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
        }
        .glassCard(cornerRadius: 10)
    }
}

private struct GroupDetailArea: View {
    let app: InstalledApplication
    let plan: UninstallerEngine.AppPlan?
    @EnvironmentObject private var engine: UninstallerEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        if let plan, plan.isReady {
            if plan.plan.groups.isEmpty {
                Text(localizer.tr("No related files outside the bundle — removing the app covers everything."))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                LazyVStack(spacing: 4) {
                    Text(localizer.tr("Files outside the app bundle (matched by bundle id + name)"))
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(plan.plan.groups) { group in
                        RelatedGroupRow(
                            group: group,
                            isSelected: plan.selectedKinds.contains(group.kind.rawValue),
                            onToggle: { selected in
                                engine.setGroupSelected(app, group.kind.rawValue, selected)
                            }
                        )
                    }
                }
            }
        } else {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text(localizer.tr("Searching related files…"))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct RelatedGroupRow: View {
    let group: AppFileGroup
    let isSelected: Bool
    let onToggle: (Bool) -> Void
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        Toggle(isOn: Binding(get: { isSelected }, set: { onToggle($0) })) {
            HStack {
                Image(systemName: folderGlyph)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                Text(localizer.tr(group.kind.rawValue))
                    .font(.system(size: 12, weight: .medium))
                Text("· \(localizer.tr("\(group.items.count) items"))")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(Theme.byteString(group.totalBytes))
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
            }
        }
        .toggleStyle(.glassCheck)
        .font(.system(size: 12))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
    }

    private var folderGlyph: String {
        switch group.kind {
        case .preferences: return "gearshape"
        case .caches: return "arrow.triangle.2.circlepath"
        case .appSupport: return "externaldrive"
        case .savedState: return "clock.arrow.circlepath"
        case .containers: return "shippingbox"
        case .groupContainers: return "square.stack.3d.up"
        case .logs: return "doc.text"
        case .launchAgents, .launchDaemons: return "play.circle"
        case .privacy: return "hand.raised"
        case .userData: return "person.crop.square.filled.and.at.rectangle"
        case .other: return "doc"
        }
    }
}

struct LeftoverRow: View {
    let leftover: Leftover
    let isSelected: Bool
    let onToggle: () -> Void
    var onExclude: (() -> Void)? = nil

    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
                .contentShape(Rectangle())
                .onTapGesture { onToggle() }
            Image(nsImage: FileIcon.image(forPath: leftover.url.path))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(leftover.bundleID)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(leftover.url.path)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(Theme.byteString(leftover.bytes))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(HoverHighlight(active: hover, cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibleRow(selected: isSelected) { onToggle() }
        .fileContextMenu(url: leftover.url, onExclude: onExclude)
        .opacity(isSelected ? 1 : 0.88)
    }
}

struct UninstallCleanedView: View {
    let freed: Int64
    let failed: Int
    @EnvironmentObject private var engine: UninstallerEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            SuccessBadge()
            VStack(spacing: 8) {
                Text(localizer.tr("\(Theme.byteString(freed)) removed"))
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Theme.textGradient)
                if failed > 0 {
                    Text(localizer.tr("\(failed) items"))
                        .font(.system(size: 14))
                        .foregroundStyle(.orange)
                } else {
                    Text(localizer.tr("The app and its traces are gone."))
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Button(localizer.tr("Done")) { engine.dismissSummary() }
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct UninstallFailureView: View {
    let message: String
    @EnvironmentObject private var engine: UninstallerEngine

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 52))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 60)
            Button("Try Again") { engine.startScan() }
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct InstallerRow: View {
    let file: UninstallerEngine.InstallerFile
    let isSelected: Bool
    let onToggle: () -> Void
    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
            Image(nsImage: FileIcon.image(forPath: file.url.path))
                .resizable()
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(file.url.deletingLastPathComponent().path.replacingOccurrences(of: DemoMode.homePath, with: "~")
                     + (file.modified.map { " · " + $0.formatted(date: .abbreviated, time: .omitted) } ?? ""))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(Theme.byteString(file.bytes))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(HoverHighlight(active: hover || isSelected, cornerRadius: 10))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibleRow(selected: isSelected) { onToggle() }
        .fileContextMenu(url: file.url)
        .glassCard(cornerRadius: 10)
    }
}
