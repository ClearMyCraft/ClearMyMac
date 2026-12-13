import AppKit
import SwiftUI
import ToolkitScanning

struct SettingsView: View {
    @ObservedObject private var ignoreStore = IgnoreStore.shared
    @ObservedObject private var scheduleManager = ScheduleManager.shared
    @ObservedObject private var trashSentinel = TrashSentinel.shared
    @ObservedObject private var finderIntegration = FinderIntegrationManager.shared
    @ObservedObject private var localizer = AppLocalizer.shared
    @AppStorage(IgnoreStore.defaultMoveToTrashKey) private var defaultMoveToTrash = true
    @AppStorage(SoundFX.enabledKey) private var soundEnabled = false
    @AppStorage(AppUpdaterScanner.optInDefaultsKey) private var optInUpdaterEnabled = false
    @State private var tab: SettingsTab = .general

    enum SettingsTab: String, CaseIterable, Identifiable {
        case general = "General"
        case schedule = "Schedule & Alerts"
        case exclusions = "Exclusions"
        var id: String { rawValue }

        @MainActor
        var localizedLabel: String {
            let loc = AppLocalizer.shared
            switch self {
            case .general: return loc.t("settings.general")
            case .schedule: return loc.t("settings.schedule")
            case .exclusions: return loc.t("settings.exclusions")
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("", selection: $tab) {
                    ForEach(SettingsTab.allCases) { item in
                        Text(item.localizedLabel).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 400)
            }
            .padding(.vertical, 14)

            GlowDivider()

            switch tab {
            case .general:
                generalPane
            case .schedule:
                schedulePane
            case .exclusions:
                exclusionsPane
            }
        }
        .frame(width: 580, height: 470)
        .background(Theme.windowBg)
        .environment(\.locale, localizer.locale)
        .preferredColorScheme(.dark)
    }

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(localizer.tr("Safety & Cleanup"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    HStack(spacing: 6) {
                        Text(localizer.t("settings.language"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                        Picker("", selection: $localizer.selectedLanguage) {
                            ForEach(AppLanguage.allCases) { lang in
                                Text(lang.displayName).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 145)
                    }
                }

                Toggle(localizer.tr("Move items to macOS Trash by default (recommended)"), isOn: $defaultMoveToTrash)
                    .toggleStyle(.glassCheck)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)

                Text(localizer.tr("Cleaned caches, leftovers, and compressed originals move to Trash first and are logged in Cleanup History for 1-click restore."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 10)

            VStack(alignment: .leading, spacing: 8) {
                Text(localizer.tr("Finder Integration, Sentinel & Interface"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)

                Toggle(localizer.t("settings.finderQuickActions"), isOn: $finderIntegration.isQuickActionsInstalled)
                    .toggleStyle(.glassCheck)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)

                Toggle(localizer.tr("Detect ~/Library leftovers when an app is moved to Trash"), isOn: $trashSentinel.isEnabled)
                    .toggleStyle(.glassCheck)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)

                Toggle(localizer.tr("Play macOS sound effects on scan & cleanup completion"), isOn: $soundEnabled)
                    .toggleStyle(.glassCheck)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)

                if let finderMsg = finderIntegration.statusMessage {
                    Text(localizer.tr(finderMsg))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.glowCyan)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 10)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(localizer.tr("Opt-In Non-App-Store Update Checker"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(localizer.t("badge.offlineByDefault"))
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(Theme.glowCyan)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(Theme.glowCyan.opacity(0.14)))
                }

                Toggle(localizer.t("settings.optInUpdater"), isOn: $optInUpdaterEnabled)
                    .toggleStyle(.glassCheck)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 10)

            Spacer(minLength: 0)

            HStack {
                Text(localizer.tr("All cleanup scanners run 100% offline. Headless CLI: ClearMyMac --cli --dry-run --json"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
            }
        }
        .padding(18)
    }

    private var schedulePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(localizer.tr("Scheduled Preview Scans"))
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Picker("", selection: $scheduleManager.frequency) {
                        ForEach(ScanScheduleFrequency.allCases) { freq in
                            Text(localizer.tr(freq.rawValue)).tag(freq)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 210)
                }

                Text(localizer.tr("Installs a lightweight user LaunchAgent that runs Smart Care in preview-only mode (--dry-run) and posts a local macOS summary notification. It never deletes files automatically."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let msg = scheduleManager.statusMessage {
                    Text(localizer.tr(msg))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.glowCyan)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 10)

            VStack(alignment: .leading, spacing: 10) {
                Toggle(localizer.tr("Alert when free SSD space drops below threshold"), isOn: $scheduleManager.lowStorageAlertEnabled)
                    .toggleStyle(.glassCheck)
                    .font(.system(size: 12.5, weight: .semibold))

                HStack {
                    Text(localizer.tr("Low-storage threshold:"))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                    Picker("", selection: $scheduleManager.lowStorageThresholdGB) {
                        Text("10 GB").tag(10)
                        Text("20 GB").tag(20)
                        Text("40 GB").tag(40)
                        Text("60 GB").tag(60)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 240)
                    .disabled(!scheduleManager.lowStorageAlertEnabled)
                    Spacer()
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 10)

            Spacer()
        }
        .padding(20)
    }

    private var exclusionsPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(localizer.tr("Excluded Paths & Applications"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(localizer.tr("Items inside these folders or app bundles are hidden from cleanup scans."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button(localizer.tr("Add…")) {
                    ignoreStore.presentAddPanel()
                }
                .buttonStyle(.glow)
            }

            if ignoreStore.excludedPaths.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "eye.slash")
                        .font(.system(size: 26))
                        .foregroundStyle(Theme.textTertiary)
                    Text(localizer.tr("No exclusions configured"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    Text(localizer.tr("Click Add… or right-click any item in a scan list to exclude it."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .glassCard(cornerRadius: 10)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(ignoreStore.excludedPaths, id: \.self) { path in
                            HStack(spacing: 10) {
                                Image(nsImage: FileIcon.image(forPath: path))
                                    .resizable()
                                    .frame(width: 20, height: 20)
                                Text(path)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                                } label: {
                                    Image(systemName: "folder")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.textSecondary)
                                .help(localizer.tr("Show in Finder"))

                                Button {
                                    ignoreStore.remove(path: path)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.textSecondary)
                                .help(localizer.tr("Remove exclusion"))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .glassCard(cornerRadius: 7)
                        }
                    }
                    .padding(4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack {
                    Text(localizer.tr("\(ignoreStore.excludedPaths.count) excluded paths"))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                    Button(localizer.tr("Clear All")) {
                        ignoreStore.clearAll()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11.5))
                }
            }
        }
        .padding(20)
    }
}
