import AppKit
import SwiftUI
import ScanningCore

struct SmartScanView: View {
    @EnvironmentObject private var engine: ScanEngine

    private var stageID: String {
        switch engine.phase {
        case .idle: return "idle"
        case .scanning: return "scanning"
        case .cleaning: return "cleaning"
        case .review: return engine.showOverview ? "overview" : "review"
        case .cleaned: return "cleaned"
        case .failed: return "failed"
        }
    }

    var body: some View {
        ZStack {
            switch engine.phase {
            case .idle:
                ScanIntroView()
            case .scanning:
                RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: { engine.cancel() })
            case .cleaning:
                RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: nil)
            case .review:
                if engine.showOverview {
                    SmartCareOverview()
                } else {
                    ReviewView()
                }
            case .cleaned(let freed, let inTrash, let failed):
                CleanedView(freed: freed, inTrash: inTrash, failed: failed)
            case .failed(let message):
                FailureView(message: message)
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: stageID)
    }
}

struct ScanIntroView: View {
    @EnvironmentObject private var engine: ScanEngine

    var body: some View {
        SectionHero(
            section: .smartCare,
            title: "Smart Care",
            subtitle: "One scan that sweeps away system junk, developer toolchain caches, logs, and Trash bins.",
            features: [
                HeroFeature(icon: "trash.fill", title: "System caches & Trash bins"),
                HeroFeature(icon: "doc.text.magnifyingglass", title: "Diagnostic logs & crash reports"),
                HeroFeature(icon: "hammer.fill", title: "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle & uv"),
                HeroFeature(icon: "globe", title: "Browser & app leftovers"),
            ],
            satellites: ["trash.fill", "doc.text.fill", "hammer.fill", "globe"],
            action: { engine.startScan() }
        )
    }
}

/// Scanning and cleaning stage: gently swaying 3D glass centerpiece,
/// live target subtitle, and a round bottom Stop orb whose rim fills with progress.
struct RingView: View {
    let progress: Double
    let subtitle: String
    let onCancel: (() -> Void)?
    @Environment(\.activeSection) private var section
    @Environment(\.motionActive) private var motionActive
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 10)
            Isolated {
                HeroIllustration(section: section, satellites: [], sway: true)
                    .environment(\.motionActive, motionActive)
            }
            .frame(width: 300, height: 300)

            VStack(spacing: 10) {
                Text(localizer.tr(title))
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(Theme.textGradient)
                    .shadow(color: section.glow.opacity(0.38), radius: 14)
                Text(subtitle.isEmpty ? " " : localizer.tr(subtitle))
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 560)
                    .animation(nil, value: subtitle)
            }
            .padding(.top, 8)

            Spacer(minLength: 20)
            Isolated(interactive: onCancel != nil) {
                StopOrb(progress: progress, section: section, onStop: onCancel)
                    .environment(\.motionActive, motionActive)
            }
            .frame(width: 150, height: 150)
            .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .entrance()
    }

    private var title: String {
        guard onCancel != nil else { return "Cleaning up…" }
        switch section {
        case .smartCare: return "Sweeping for junk…"
        case .spaceLens: return "Mapping your space…"
        case .applications: return "Reading your apps…"
        case .performance: return "Checking what slows you down…"
        case .protection: return "Looking for traces…"
        case .myClutter: return "Digging through your files…"
        case .cloudCleanup: return "Checking cloud storage…"
        case .aiTools: return "Scanning AI tools & worktrees…"
        case .assistant: return "Working…"
        }
    }
}

private struct StopOrb: View {
    let progress: Double
    let section: Section
    let onStop: (() -> Void)?
    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        let fill = max(0.02, min(progress, 1))
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [section.glow.opacity(0.68), section.glow.opacity(0)], center: .center, startRadius: 38, endRadius: 74))
                .frame(width: 150, height: 150)
            Circle()
                .stroke(Color.black.opacity(0.36), lineWidth: 11)
                .frame(width: 122, height: 122)
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: 11)
                .frame(width: 122, height: 122)
            Circle()
                .trim(from: 0, to: fill)
                .stroke(
                    AngularGradient(
                        colors: section.palette.colors + [section.palette.primary.color],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    style: StrokeStyle(lineWidth: 11, lineCap: .round)
                )
                .frame(width: 122, height: 122)
                .rotationEffect(.degrees(-90))
                .shadow(color: section.glow.opacity(0.55), radius: 8)
                .animation(.easeOut(duration: 0.2), value: fill)

            if let onStop {
                Button(action: onStop) {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(hover ? 0.18 : 0.11))
                            .frame(width: 98, height: 98)
                        Circle()
                            .strokeBorder(Theme.glassStroke, lineWidth: 0.9)
                            .frame(width: 98, height: 98)
                        VStack(spacing: 3) {
                            Text(localizer.tr("Stop"))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                            Text("\(Int((fill * 100).rounded()))%")
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .contentShape(Circle())
                }
                .buttonStyle(OrbPressStyle())
                .keyboardShortcut(.cancelAction)
                .onHover { hover = $0 }
            } else {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.10))
                        .frame(width: 98, height: 98)
                    Text("\(Int((fill * 100).rounded()))%")
                        .font(.system(size: 17, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
            }
        }
    }
}

struct ReviewView: View {
    @EnvironmentObject private var engine: ScanEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var expanded: Set<JunkCategory> = []
    @State private var showConfirm = false

    var body: some View {
        VStack(spacing: 0) {
            header
            GlowDivider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(visibleCategories, id: \.self) { category in
                            CategoryCard(
                                category: category,
                                items: filteredItems(in: category),
                                isExpanded: engine.focusCategory == category || expanded.contains(category) || !engine.searchText.isEmpty,
                                onToggleExpand: {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                        toggleExpand(category)
                                    }
                                },
                                onToggleItem: { engine.toggle($0) },
                                onExcludeItem: { engine.exclude($0) },
                                onSelectAll: { engine.setCategorySelected(category, selected: true) },
                                onDeselectAll: { engine.setCategorySelected(category, selected: false) }
                            )
                            .id(category)
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, 18)
                }
                .onAppear {
                    guard let focus = engine.focusCategory else { return }
                    DispatchQueue.main.async { proxy.scrollTo(focus, anchor: .top) }
                }
            }
            footer
        }
        .confirmationDialog(
            localizer.tr("Remove selected items?"),
            isPresented: $showConfirm,
            titleVisibility: .visible
        ) {
            Button(localizer.tr("Remove \(Theme.byteString(engine.scopedSelectedBytes))"), role: .destructive) {
                engine.clean(scoped: true)
            }
            Button(localizer.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(localizer.tr(confirmMessage))
        }
    }

    private func filteredItems(in category: JunkCategory) -> [ScannedItem] {
        let base = engine.results?.items(in: category) ?? []
        let q = engine.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.path.path.localizedCaseInsensitiveContains(q)
        }
    }

    private var visibleCategories: [JunkCategory] {
        let base: [JunkCategory] = engine.focusCategory.map { [$0] } ?? (engine.results?.categories ?? [])
        if engine.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return base
        }
        return base.filter { !filteredItems(in: $0).isEmpty }
    }

    private var scopeName: String { engine.focusCategory?.rawValue ?? "all categories" }

    private var confirmMessage: String {
        let names = overviewNameList(engine.scopedSelectedItems.sorted { $0.bytes > $1.bytes }.map(\.name))
        let scope = engine.focusCategory.map { "Only \($0.rawValue) is affected." } ?? ""
        let how = engine.removalNotice(for: engine.scopedSelectedItems)
        return "\(names)\n\n\(scope)\(scope.isEmpty ? "" : "\n")\(how)"
    }

    private func toggleExpand(_ category: JunkCategory) {
        if expanded.contains(category) {
            expanded.remove(category)
        } else {
            expanded.insert(category)
        }
    }

    private var cleanLabel: String {
        let count = engine.scopedSelectedItems.count
        guard count > 0 else { return localizer.tr("Select Items") }
        return localizer.tr("Clean \(Theme.byteString(engine.scopedSelectedBytes))")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            OverviewBackButton { engine.backToOverview() }
            VStack(alignment: .leading, spacing: 2) {
                OverviewBreadcrumb(parent: "Smart Care", current: engine.focusCategory?.rawValue ?? "All Junk")
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Theme.byteString(engine.scopedItems.map(\.bytes).reduce(0, +)))
                        .font(.system(size: 28, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.accent)
                    Text(localizer.tr(engine.focusCategory.map { "in \($0.rawValue)" } ?? "found"))
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                TextField(localizer.tr("Filter items…"), text: $engine.searchText)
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
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(Theme.glassStroke, lineWidth: 0.8))

            HStack(spacing: 10) {
                Button(localizer.tr("Select All")) { engine.setScopeSelected(true) }
                Button(localizer.tr("None")) { engine.setScopeSelected(false) }
                Button {
                    showConfirm = true
                } label: {
                    Label(cleanLabel, systemImage: "sparkles")
                }
                .controlSize(.large)
                .buttonStyle(.glow)
                .disabled(engine.scopedSelectedItems.isEmpty)
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
    }

    private var footer: some View {
        HStack {
            Toggle(localizer.tr("Move to Trash (safer)"), isOn: $engine.moveToTrash)
                .font(.system(size: 12))
                .toggleStyle(.glassCheck)
            Spacer()
            Text(localizer.tr("\(engine.scopedSelectedItems.count) of \(engine.scopedItems.count) selected · \(Theme.byteString(engine.scopedSelectedBytes))"))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 10)
        .glassBar()
    }
}

struct CategoryCard: View {
    let category: JunkCategory
    let items: [ScannedItem]
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onToggleItem: (ScannedItem) -> Void
    let onExcludeItem: (ScannedItem) -> Void
    let onSelectAll: () -> Void
    let onDeselectAll: () -> Void

    @State private var showAll = false
    @ObservedObject private var localizer = AppLocalizer.shared

    private var totalBytes: Int64 { items.map(\.bytes).reduce(0, +) }
    private var selectedCount: Int { items.filter(\.isSelected).count }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggleExpand) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Section.smartCare.gradient)
                        Image(systemName: category.symbol)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 36, height: 36)
                    .shadow(color: Section.smartCare.glow.opacity(0.40), radius: 6, y: 2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(localizer.tr(category.rawValue))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(localizer.tr("\(selectedCount) of \(items.count) selected"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Text(Theme.byteString(totalBytes))
                        .font(.system(size: 15, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                GlowDivider()
                HStack(spacing: 12) {
                    Button(localizer.tr("Select all")) { onSelectAll() }
                    Button(localizer.tr("Deselect all")) { onDeselectAll() }
                    Spacer()
                    Text(localizer.tr("\(items.count) items · Right-click to reveal or exclude"))
                        .foregroundStyle(Theme.textTertiary)
                }
                .font(.system(size: 11.5))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                let displayed = showAll ? items : Array(items.prefix(80))
                LazyVStack(spacing: 2) {
                    ForEach(displayed) { item in
                        ItemRow(
                            item: item,
                            onToggle: { onToggleItem(item) },
                            onExclude: { onExcludeItem(item) }
                        )
                    }
                    if !showAll && items.count > 80 {
                        Button(localizer.tr("Show all \(items.count) items…")) {
                            showAll = true
                        }
                        .font(.system(size: 12))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .glassCard(cornerRadius: 16)
    }
}

struct ItemRow: View {
    let item: ScannedItem
    let onToggle: () -> Void
    var onExclude: (() -> Void)? = nil
    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: item.isSelected, size: 18)
            Image(nsImage: FileIcon.image(forPath: item.path.path))
                .resizable()
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(item.path.path.replacingOccurrences(of: DemoMode.homePath, with: "~"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(localizer.tr("Why safe: \(item.safetyReason)"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(Theme.byteString(item.bytes))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(item.isSelected ? Theme.textPrimary : Theme.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(HoverHighlight(active: hover, cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibleRow(selected: item.isSelected) { onToggle() }
        .fileContextMenu(url: item.path, onExclude: onExclude)
    }
}

struct CleanedView: View {
    let freed: Int64
    let inTrash: Int64
    let failed: Int
    @EnvironmentObject private var engine: ScanEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            SuccessBadge()
            VStack(spacing: 8) {
                Text(localizer.tr("\(Theme.byteString(freed)) \(inTrash > 0 ? "removed" : "freed")"))
                    .font(.system(size: 34, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.accent)
                if failed > 0 {
                    Text(localizer.tr("\(failed) items"))
                        .font(.system(size: 13.5))
                        .foregroundStyle(.orange)
                } else {
                    Text(localizer.tr(inTrash > 0
                        ? "Empty the Trash when you are ready to get this space back."
                        : "Your Mac has breathing room again."))
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Button {
                engine.done()
            } label: {
                Text(localizer.tr("Done"))
                    .padding(.horizontal, 12)
            }
            .controlSize(.large)
            .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .entrance()
    }
}

struct FailureView: View {
    let message: String
    @EnvironmentObject private var engine: ScanEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "sparkles")
                .font(.system(size: 46))
                .foregroundStyle(Theme.accent)
            Text(localizer.tr(message))
                .font(.system(size: 14.5))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 60)
            Button(localizer.tr("Scan Again")) { engine.startScan() }
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .entrance()
    }
}
