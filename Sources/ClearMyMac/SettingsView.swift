import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject private var ignoreStore = IgnoreStore.shared
    @ObservedObject private var scheduleManager = ScheduleManager.shared
    @ObservedObject private var trashSentinel = TrashSentinel.shared
    @AppStorage(IgnoreStore.defaultMoveToTrashKey) private var defaultMoveToTrash = true
    @AppStorage(SoundFX.enabledKey) private var soundEnabled = false
    @State private var tab: SettingsTab = .general

    enum SettingsTab: String, CaseIterable, Identifiable {
        case general = "General"
        case schedule = "Schedule & Alerts"
        case exclusions = "Exclusions"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("", selection: $tab) {
                    ForEach(SettingsTab.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 360)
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
        .frame(width: 560, height: 420)
        .background(Theme.windowBg)
        .preferredColorScheme(.dark)
    }

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Safety & Cleanup")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)

                Toggle("Move items to macOS Trash by default (recommended)", isOn: $defaultMoveToTrash)
                    .toggleStyle(.glassCheck)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)

                Text("Cleaned caches, leftovers, and files move to Trash first and are logged in Cleanup History for 1-click restore.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 10)

            VStack(alignment: .leading, spacing: 10) {
                Text("Trash Leftover Monitor & Interface")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)

                Toggle("Detect ~/Library leftovers when an app is moved to Trash", isOn: $trashSentinel.isEnabled)
                    .toggleStyle(.glassCheck)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)

                Toggle("Play macOS sound effects on scan & cleanup completion", isOn: $soundEnabled)
                    .toggleStyle(.glassCheck)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 10)

            Spacer()

            HStack {
                Text("ClearMyMac runs 100% offline with zero network calls. Headless CLI: ClearMyMac --cli --dry-run")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
            }
        }
        .padding(20)
    }

    private var schedulePane: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Scheduled Preview Scans")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Picker("Frequency", selection: $scheduleManager.frequency) {
                        ForEach(ScanScheduleFrequency.allCases) { freq in
                            Text(freq.rawValue).tag(freq)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 210)
                }

                Text("Installs a lightweight user LaunchAgent that runs Smart Care in preview-only mode (--dry-run) and posts a local macOS summary notification. It never deletes files automatically.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let msg = scheduleManager.statusMessage {
                    Text(msg)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.glowCyan)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 10)

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Alert when free SSD space drops below threshold", isOn: $scheduleManager.lowStorageAlertEnabled)
                    .toggleStyle(.glassCheck)
                    .font(.system(size: 12.5, weight: .semibold))

                HStack {
                    Text("Low-storage threshold:")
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
                    Text("Excluded Paths & Applications")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("Items inside these folders or app bundles are hidden from cleanup scans.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button("Add…") {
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
                    Text("No exclusions configured")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    Text("Click Add… or right-click any item in a scan list to exclude it.")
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
                                .help("Show in Finder")

                                Button {
                                    ignoreStore.remove(path: path)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.textSecondary)
                                .help("Remove exclusion")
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
                    Text("\(ignoreStore.excludedPaths.count) excluded path\(ignoreStore.excludedPaths.count == 1 ? "" : "s")")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                    Button("Clear All") {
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
