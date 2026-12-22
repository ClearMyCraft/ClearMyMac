import SwiftUI
import ScanningCore

struct AssistantView: View {
    @Binding var selection: Section
    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var lens: SpaceLensEngine
    @EnvironmentObject private var uninstaller: UninstallerEngine
    @EnvironmentObject private var performance: PerformanceEngine
    @EnvironmentObject private var protection: ProtectionEngine
    @EnvironmentObject private var clutter: ClutterEngine
    @EnvironmentObject private var cloud: CloudCleanupEngine
    @EnvironmentObject private var aiTools: AIToolsEngine
    @EnvironmentObject private var monitor: SystemStatusMonitor
    @ObservedObject private var localizer = AppLocalizer.shared

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                heroBanner
                    .entrance()

                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(Array(assistantCards.enumerated()), id: \.element.id) { index, card in
                        AssistantCardView(card: card) {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                                selection = card.section
                            }
                        }
                        .entrance(delay: 0.05 + Double(index) * 0.03)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 14)
            .padding(.bottom, 26)
        }
    }

    private var heroBanner: some View {
        HStack(spacing: 18) {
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
                    .shadow(color: monitor.health.color.opacity(0.65), radius: 6)
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(monitor.health.color)
            }
            .frame(width: 56, height: 56)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("\(DemoMode.computerName) · \(localizer.tr(monitor.health.rawValue))")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(Theme.textGradient)
                    PulsingDot(color: monitor.health.color)
                }
                Text(localizer.tr("\(Theme.byteString(monitor.reading.diskFree)) free on disk · Memory \(Int(monitor.reading.memoryPercent))% · CPU \(Int(monitor.reading.cpuPercent))%"))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 12)

            Button {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                    selection = .smartCare
                }
                if !engine.isBusy {
                    engine.startScan()
                }
            } label: {
                Label(localizer.tr("Run Smart Care"), systemImage: "sparkles")
                    .padding(.horizontal, 4)
            }
            .controlSize(.large)
            .buttonStyle(.glow)
        }
        .padding(20)
        .glassCard(cornerRadius: 20, glow: monitor.health.color)
    }

    private var healthFraction: Double {
        switch monitor.health {
        case .excellent: return 1.0
        case .good: return 0.78
        case .fair: return 0.52
        case .poor: return 0.28
        }
    }

    private var assistantCards: [AssistantCard] {
        [
            AssistantCard(section: .smartCare, title: "Smart Care", detail: smartCareDetail, symbol: "sparkles", tint: OverviewTint.violet),
            AssistantCard(section: .aiTools, title: "AI Tools & Worktrees", detail: aiToolsDetail, symbol: "brain.head.profile.fill", tint: OverviewTint.rose),
            AssistantCard(section: .applications, title: "Applications", detail: applicationsDetail, symbol: "shippingbox.fill", tint: OverviewTint.ocean),
            AssistantCard(section: .spaceLens, title: "Space Lens", detail: spaceLensDetail, symbol: "circle.hexagongrid.circle.fill", tint: OverviewTint.ocean),
            AssistantCard(section: .myClutter, title: "My Clutter", detail: clutterDetail, symbol: "folder.fill", tint: OverviewTint.rose),
            AssistantCard(section: .cloudCleanup, title: "Cloud Cleanup", detail: cloudDetail, symbol: "cloud.fill", tint: OverviewTint.ocean),
            AssistantCard(section: .performance, title: "Performance", detail: performanceDetail, symbol: "bolt.fill", tint: OverviewTint.sunset),
            AssistantCard(section: .protection, title: "Protection", detail: protectionDetail, symbol: "shield.lefthalf.filled", tint: OverviewTint.mint),
        ]
    }

    private var smartCareDetail: String {
        switch engine.phase {
        case .idle:
            return "Caches, logs, Trash & dev toolchains ready to scan"
        case .scanning, .cleaning:
            return "Working… \(Int(engine.progress * 100))%"
        case .review:
            let bytes = engine.results?.totalBytes ?? 0
            return "\(Theme.byteString(bytes)) ready to clean"
        case .cleaned(let freed, _, _):
            return "Last sweep removed \(Theme.byteString(freed))"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }

    private var aiToolsDetail: String {
        switch aiTools.phase {
        case .idle:
            return "Claude Code, Codex, Gemini, Grok & agent worktrees"
        case .scanning, .removing:
            return "Working… \(Int(aiTools.progress * 100))%"
        case .browsing:
            let count = aiTools.results?.artifacts.count ?? 0
            let total = aiTools.results?.totalBytes ?? 0
            return "\(Theme.byteString(total)) across \(count) AI artifact\(count == 1 ? "" : "s")"
        case .done(let freed, let removed, _):
            return "Cleaned \(removed) artifact\(removed == 1 ? "" : "s") · freed \(Theme.byteString(freed))"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }

    private var applicationsDetail: String {
        switch uninstaller.phase {
        case .idle:
            return "Uninstall apps or drop any .app to inspect leftovers"
        default:
            return "\(uninstaller.results?.applications.count ?? 0) apps · \(uninstaller.results?.leftovers.count ?? 0) leftover groups"
        }
    }

    private var spaceLensDetail: String {
        switch lens.phase {
        case .idle:
            return "Interactive visual map of folders filling your drive"
        default:
            return "Storage map ready to explore"
        }
    }

    private var clutterDetail: String {
        switch clutter.phase {
        case .idle:
            return "Large, old, and duplicate files in your home folders"
        case .scanning, .removing:
            return "Working…"
        case .browsing:
            let res = clutter.results
            return "\(res?.largeFiles.count ?? 0) large · \(res?.oldFiles.count ?? 0) old · \(res?.duplicates.count ?? 0) duplicate groups"
        case .done(_, let removed, _):
            return "Removed \(removed) item\(removed == 1 ? "" : "s")"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }

    private var cloudDetail: String {
        switch cloud.phase {
        case .idle:
            return "iCloud Drive, Dropbox, Google Drive & OneDrive caches"
        case .scanning, .removing:
            return "Working…"
        case .browsing:
            return "\(cloud.cards.count) provider\(cloud.cards.count == 1 ? "" : "s") · \(Theme.byteString(cloud.cards.map { $0.summary.localBytes }.reduce(0, +))) local"
        case .done(_, let removed, _):
            return "Cleared \(removed) cache item\(removed == 1 ? "" : "s")"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }

    private var performanceDetail: String {
        switch performance.phase {
        case .idle:
            return "Login items, orphaned agents, active RAM hogs & APFS snapshots"
        case .scanning, .removing:
            return "Working…"
        case .browsing:
            let items = performance.results?.items.count ?? 0
            let procs = performance.consumers?.processes.count ?? 0
            let snaps = performance.snapshots?.snapshots.count ?? 0
            return "\(items) startup · \(procs) active apps · \(snaps) snapshots"
        case .done(_, let removed, _):
            return "Updated \(removed) item\(removed == 1 ? "" : "s")"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }

    private var protectionDetail: String {
        switch protection.phase {
        case .idle:
            return "Web push alerts, privacy traces, extensions & EXIF/link scrubber"
        case .scanning, .removing:
            return "Working…"
        case .browsing:
            let push = protection.allPushPermissions.count
            return "\(push) push sites · \(protection.allTraces.count) traces · \(protection.allExtensions.count) extensions"
        case .done(_, let removed, _, let label):
            return "Processed \(removed) \(label)"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }
}

struct AssistantCard: Identifiable {
    let section: Section
    let title: String
    let detail: String
    let symbol: String
    let tint: [Color]

    var id: String { section.rawValue }
}

struct AssistantCardView: View {
    let card: AssistantCard
    let onOpen: () -> Void
    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 14) {
                OverviewIconTile(icon: card.symbol, tint: card.tint)
                    .scaleEffect(hover ? 1.05 : 1.0)

                VStack(alignment: .leading, spacing: 3) {
                    Text(localizer.tr(card.title))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(localizer.tr(card.detail))
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(hover ? .white : Theme.textTertiary)
                    .offset(x: hover ? 2 : 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .glassCard(cornerRadius: 18, glow: card.section.glow)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: hover)
        .onHover { hover = $0 }
    }
}
