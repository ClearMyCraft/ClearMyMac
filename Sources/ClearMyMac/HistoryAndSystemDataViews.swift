import AppKit
import CleaningCore
import SwiftUI
import ToolkitScanning
import UniformTypeIdentifiers

// MARK: - Cleanup History, Restore & Storage Trends Sheet

struct CleanupHistorySheetView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var batches: [CleanupHistoryBatch] = []
    @State private var trendComparison: StorageTrendComparison?
    @State private var statusBanner: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(localizer.tr("Cleanup History & Storage Trends"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Theme.textGradient)
                    Text(localizer.tr("Restore items still in macOS Trash, review why each item was safe, or export a plain-text log."))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button {
                    exportAuditLog()
                } label: {
                    Label(localizer.tr("Export Log (.txt)"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.glassPill)
                .disabled(batches.isEmpty)

                Button(localizer.tr("Done")) { dismiss() }
                    .buttonStyle(.glow)
            }
            .padding(20)

            GlowDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let statusBanner {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text(localizer.tr(statusBanner))
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                        }
                        .padding(12)
                        .glassCard(cornerRadius: 10, glow: .green)
                    }

                    trendSection

                    if batches.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 32))
                                .foregroundStyle(Theme.textTertiary)
                            Text(localizer.tr("No cleanup sessions recorded yet"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                            Text(localizer.tr("Every Smart Care, AI Tools, Clutter, or CLI cleanup session appears here with paths, safety reasons, and 1-click Trash restore."))
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.textTertiary)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: 460)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .glassCard(cornerRadius: 12)
                    } else {
                        ForEach(batches) { batch in
                            HistoryBatchCard(
                                batch: batch,
                                onRestoreItem: { itemID in
                                    if CleanupHistoryStore.shared.restoreItem(batchID: batch.id, itemID: itemID) {
                                        statusBanner = "Restored item back to its original path."
                                        reload()
                                    }
                                },
                                onRestoreBatch: {
                                    let out = CleanupHistoryStore.shared.restoreBatch(batchID: batch.id)
                                    statusBanner = "Restored \(out.restoredCount) item\(out.restoredCount == 1 ? "" : "s") (\(Theme.byteString(out.restoredBytes)))."
                                    reload()
                                }
                            )
                        }
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 780, height: 580)
        .background(Theme.windowBg)
        .preferredColorScheme(.dark)
        .onAppear { reload() }
    }

    @ViewBuilder
    private var trendSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .foregroundStyle(Theme.glowCyan)
                Text(localizer.tr("What Changed Since Last Scan"))
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                if let cmp = trendComparison {
                    let sign = cmp.usedDeltaBytes >= 0 ? "+" : "-"
                    Text(localizer.tr("Disk used: \(sign)\(Theme.byteString(abs(cmp.usedDeltaBytes)))"))
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(cmp.usedDeltaBytes > 0 ? .orange : .green)
                }
            }

            if let cmp = trendComparison, !cmp.categoryDeltas.isEmpty {
                ForEach(cmp.categoryDeltas.prefix(5)) { delta in
                    HStack {
                        Text(localizer.tr(delta.category))
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        let grew = delta.deltaBytes > 0
                        Text("\(grew ? "+" : "-")\(Theme.byteString(abs(delta.deltaBytes)))")
                            .font(.system(size: 12, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(grew ? .orange : .green)
                        Text(localizer.tr("(now \(Theme.byteString(delta.currentBytes)))"))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.textTertiary)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 2)
                }
            } else {
                Text(localizer.tr("Run two or more Smart Care scans over time to see which caches or folders grew since your previous scan."))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 12)
    }

    private func reload() {
        if DemoMode.isEnabled {
            batches = DemoData.historyBatches
            trendComparison = DemoData.storageTrendComparison
        } else {
            batches = CleanupHistoryStore.shared.loadBatches()
            trendComparison = StorageTrendStore.shared.latestComparison()
        }
    }

    private func exportAuditLog() {
        let logText = DemoMode.isEnabled
            ? CleanupHistoryStore.formatPlainTextLog(batches: batches)
            : CleanupHistoryStore.shared.exportPlainTextLog()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "ClearMyMac-Cleanup-Log.txt"
        if panel.runModal() == .OK, let url = panel.url {
            try? logText.data(using: .utf8)?.write(to: url, options: [.atomic])
            statusBanner = "Saved audit log to \(url.lastPathComponent)."
        }
    }
}

private struct HistoryBatchCard: View {
    let batch: CleanupHistoryBatch
    let onRestoreItem: (String) -> Void
    let onRestoreBatch: () -> Void
    @State private var expanded = false
    @ObservedObject private var localizer = AppLocalizer.shared

    private var formattedDate: String {
        let f = DateFormatter()
        f.locale = localizer.locale
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: batch.timestamp)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .foregroundStyle(Theme.textTertiary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(localizer.tr("\(batch.section) · \(Theme.byteString(batch.totalBytes))"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Text("\(formattedDate) · \(localizer.tr("\(batch.items.count) items"))")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                if batch.restorableCount > 0 {
                    Button(localizer.tr("Restore All (\(batch.restorableCount))")) {
                        onRestoreBatch()
                    }
                    .buttonStyle(.glassPill)
                    .controlSize(.small)
                }
            }

            if expanded {
                GlowDivider()
                ForEach(batch.items) { item in
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.originalPath)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(localizer.tr("Why safe: \(item.safetyReason)"))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Text(Theme.byteString(item.bytes))
                            .font(.system(size: 11.5, weight: .semibold))
                            .monospacedDigit()
                        if item.restoredAt != nil {
                            Text(localizer.tr("Restored"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.green)
                        } else if item.canRestoreFromTrash {
                            Button(localizer.tr("Restore")) {
                                onRestoreItem(item.id)
                            }
                            .buttonStyle(.glassPill)
                            .controlSize(.mini)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 12)
    }
}

// MARK: - Plain-Language "System Data" Explainer & Known Storage Bug Sheet

struct SystemDataExplainerSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var report: SystemDataExplainerReport?
    @State private var loading = true

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(localizer.tr("Plain-Language \"System Data\" Explainer"))
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Theme.textGradient)
                    Text(localizer.tr("macOS groups caches, developer runtimes, VM disks, iOS backups, and APFS snapshots into one grey bar. Here is what is inside yours."))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button(localizer.tr("Done")) { dismiss() }
                    .buttonStyle(.glow)
            }
            .padding(20)

            GlowDivider()

            if loading {
                VStack(spacing: 12) {
                    Spacer()
                    ProgressView()
                    Text(localizer.tr("Measuring ~/Library & known macOS storage bug paths…"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let report {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !report.knownBugs.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 8) {
                                    Image(systemName: "ladybug.fill")
                                        .foregroundStyle(.orange)
                                    Text(localizer.tr("Known macOS Storage-Bloat Patterns Detected (\(report.knownBugs.count))"))
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Spacer()
                                }
                                ForEach(report.knownBugs) { bug in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(localizer.tr(bug.title))
                                                .font(.system(size: 12.5, weight: .bold))
                                            Spacer()
                                            Text(Theme.byteString(bug.bytes))
                                                .font(.system(size: 12.5, weight: .bold))
                                                .foregroundStyle(.orange)
                                                .monospacedDigit()
                                        }
                                        Text(localizer.tr(bug.plainExplanation))
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(Theme.textSecondary)
                                        Text(localizer.tr("What to do: \(bug.recommendedFix)"))
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(Theme.glowCyan)
                                    }
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)))
                                }
                            }
                            .padding(14)
                            .glassCard(cornerRadius: 12, glow: .orange)
                        }

                        ForEach(report.buckets) { bucket in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: bucket.symbol)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(Theme.glowPurple)
                                    .frame(width: 28, height: 28)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 8) {
                                        Text(localizer.tr(bucket.title))
                                            .font(.system(size: 13.5, weight: .semibold))
                                        Text(localizer.tr(bucket.safetyAction.rawValue))
                                            .font(.system(size: 9.5, weight: .bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(Color.white.opacity(0.10)))
                                            .foregroundStyle(Theme.glowCyan)
                                        Spacer()
                                        if bucket.bytes > 0 {
                                            Text(Theme.byteString(bucket.bytes))
                                                .font(.system(size: 13.5, weight: .bold))
                                                .monospacedDigit()
                                        }
                                    }
                                    Text(localizer.tr(bucket.plainExplanation))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Theme.textSecondary)
                                    HStack {
                                        Text(localizer.tr(bucket.recommendation))
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(Theme.textPrimary.opacity(0.88))
                                        Spacer()
                                        if let url = bucket.revealURL, !DemoMode.isEnabled, FileManager.default.fileExists(atPath: url.path) {
                                            Button(localizer.tr("Reveal")) {
                                                NSWorkspace.shared.activateFileViewerSelecting([url])
                                            }
                                            .buttonStyle(.glassPill)
                                            .controlSize(.mini)
                                        }
                                    }
                                }
                            }
                            .padding(14)
                            .glassCard(cornerRadius: 11)
                        }
                    }
                    .padding(20)
                }
            }
        }
        .frame(width: 780, height: 580)
        .background(Theme.windowBg)
        .preferredColorScheme(.dark)
        .task {
            if DemoMode.isEnabled {
                report = DemoData.systemDataExplainer
                loading = false
            } else {
                let analyzed = await Task.detached(priority: .userInitiated) {
                    SystemDataExplainer().analyze()
                }.value
                report = analyzed
                loading = false
            }
        }
    }
}
