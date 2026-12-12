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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                greetingCard

                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                    spacing: 12
                ) {
                    ForEach(assistantCards) { card in
                        AssistantCardView(card: card) {
                            selection = card.section
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
    }

    private var greetingCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Section.smartCare.glow.opacity(0.14))
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Section.smartCare.glow.opacity(0.30), lineWidth: 1)
                Image(systemName: "sparkles")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Section.smartCare.glow)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 3) {
                Text("System Overview")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(healthLine)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button("Run Smart Care") {
                engine.startScan()
                selection = .smartCare
            }
            .controlSize(.large)
            .buttonStyle(.glow)
        }
        .padding(16)
        .glassCard(cornerRadius: 10)
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Working late"
        }
    }

    private var healthLine: String {
        if case .cleaned(let freed, _) = engine.phase {
            return "Last cleanup freed \(Theme.byteString(freed)) — a fresh scan keeps it that way."
        }
        if engine.phase == .review, let results = engine.results {
            return "Smart Care found \(Theme.byteString(results.totalBytes)) cleanable — run it when you like."
        }
        return "Run Smart Care for a full sweep, or pick a tool below."
    }

    private var assistantCards: [AssistantCard] {
        [
            AssistantCard(
                section: .smartCare,
                title: "Smart Care",
                detail: smartCareDetail,
                symbol: "sparkles"
            ),
            AssistantCard(
                section: .performance,
                title: "Performance",
                detail: performanceDetail,
                symbol: "speedometer"
            ),
            AssistantCard(
                section: .protection,
                title: "Protection",
                detail: protectionDetail,
                symbol: "shield.lefthalf.filled"
            ),
            AssistantCard(
                section: .myClutter,
                title: "My Clutter",
                detail: clutterDetail,
                symbol: "folder.badge.gearshape"
            ),
            AssistantCard(
                section: .spaceLens,
                title: "Space Lens",
                detail: spaceLensDetail,
                symbol: "circle.hexagongrid.circle"
            ),
            AssistantCard(
                section: .applications,
                title: "Applications",
                detail: applicationsDetail,
                symbol: "shippingbox"
            ),
            AssistantCard(
                section: .cloudCleanup,
                title: "Cloud Cleanup",
                detail: cloudDetail,
                symbol: "cloud"
            ),
            AssistantCard(
                section: .aiTools,
                title: "AI Tools",
                detail: aiToolsDetail,
                symbol: "brain.head.profile"
            ),
        ]
    }

    private var smartCareDetail: String {
        switch engine.phase {
        case .idle:
            return "Not scanned yet — junk categories, trashes, caches, leftovers"
        case .scanning, .cleaning:
            return "Working… \(Int(engine.progress * 100))%"
        case .review:
            return "Found \(Theme.byteString(engine.results?.totalBytes ?? 0)) in \(engine.results?.items.count ?? 0) items"
        case .cleaned(let freed, _):
            return "Last cleanup freed \(Theme.byteString(freed))"
        case .failed(let message):
            return "Failed: \(message)"
        }
    }

    private var performanceDetail: String {
        switch performance.phase {
        case .idle: return "Login items & launch agents not scanned yet"
        case .scanning, .removing: return "Working…"
        case .browsing: return "\(performance.results?.items.count ?? 0) startup items found"
        case .done(_, let removed, _): return "Removed \(removed) startup item\(removed == 1 ? "" : "s")"
        case .failed(let message): return "Failed: \(message)"
        }
    }

    private var protectionDetail: String {
        switch protection.phase {
        case .idle: return "Privacy traces & browser extensions not scanned yet"
        case .scanning, .removing: return "Working…"
        case .browsing: return "\(protection.allTraces.count) traces · \(protection.allExtensions.count) extensions"
        case .done(_, let removed, _): return "Removed \(removed) item\(removed == 1 ? "" : "s")"
        case .failed(let message): return "Failed: \(message)"
        }
    }

    private var clutterDetail: String {
        switch clutter.phase {
        case .idle: return "Large, old and duplicate files not scanned yet"
        case .scanning, .removing: return "Working…"
        case .browsing:
            let res = clutter.results
            return "\(res?.largeFiles.count ?? 0) large · \(res?.oldFiles.count ?? 0) old · \(res?.duplicates.count ?? 0) duplicate group\(res?.duplicates.count == 1 ? "" : "s")"
        case .done(_, let removed, _): return "Removed \(removed) item\(removed == 1 ? "" : "s")"
        case .failed(let message): return "Failed: \(message)"
        }
    }

    private var spaceLensDetail: String {
        switch lens.phase {
        case .idle: return "Map your disk to see what eats the space"
        default: return "Map shows how your storage is laid out"
        }
    }

    private var applicationsDetail: String {
        switch uninstaller.phase {
        case .idle: return "Installed apps and leftovers not scanned yet"
        default: return "\(uninstaller.results?.applications.count ?? 0) apps · \(uninstaller.results?.leftovers.count ?? 0) leftover groups"
        }
    }

    private var cloudDetail: String {
        switch cloud.phase {
        case .idle: return "Cloud providers not measured yet"
        case .scanning, .removing: return "Working…"
        case .browsing:
            return "\(cloud.cards.count) provider\(cloud.cards.count == 1 ? "" : "s") · \(Theme.byteString(cloud.cards.map { $0.summary.localBytes }.reduce(0, +))) local"
        case .done(_, let removed, _): return "Cleared \(removed) cache item\(removed == 1 ? "" : "s")"
        case .failed(let message): return "Failed: \(message)"
        }
    }

    private var aiToolsDetail: String {
        switch aiTools.phase {
        case .idle:
            return "Claude Code, ChatGPT/Codex, Gemini, Grok & agent git worktrees not scanned yet"
        case .scanning, .removing:
            return "Working… \(Int(aiTools.progress * 100))%"
        case .browsing:
            let count = aiTools.results?.artifacts.count ?? 0
            let total = aiTools.results?.totalBytes ?? 0
            return "Found \(Theme.byteString(total)) across \(count) AI artifact\(count == 1 ? "" : "s")"
        case .done(let freed, let removed, _):
            return "Cleaned \(removed) AI artifact\(removed == 1 ? "" : "s") · freed \(Theme.byteString(freed))"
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

    var id: String { section.rawValue }
}

struct AssistantCardView: View {
    let card: AssistantCard
    let onOpen: () -> Void

    @State private var hover = false

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(card.section.glow.opacity(0.14))
                    Image(systemName: card.section.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(card.section.glow)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(card.detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .glassCard(cornerRadius: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
