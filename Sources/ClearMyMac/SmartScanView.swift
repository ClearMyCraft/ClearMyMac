import AppKit
import SwiftUI
import ScanningCore

struct SmartScanView: View {
    @EnvironmentObject private var engine: ScanEngine

    var body: some View {
        switch engine.phase {
        case .idle: ScanIntroView()
        case .scanning: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: { engine.cancel() })
        case .cleaning: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: nil)
        case .review:
            if engine.showOverview { SmartCareOverview() } else { ReviewView() }
        case .cleaned(let freed, let failed): CleanedView(freed: freed, failed: failed)
        case .failed(let message): FailureView(message: message)
        }
    }
}

struct ScanIntroView: View {
    @EnvironmentObject private var engine: ScanEngine

    var body: some View {
        SectionHero(
            section: .smartCare,
            title: "Smart Care",
            subtitle: "One scan that sweeps away the junk your Mac piles up every day.",
            features: [
                HeroFeature(icon: "trash.fill", title: "System caches & Trash"),
                HeroFeature(icon: "doc.text.magnifyingglass", title: "Logs & crash reports"),
                HeroFeature(icon: "hammer.fill", title: "Xcode & developer junk"),
                HeroFeature(icon: "globe", title: "Browser leftovers"),
            ],
            satellites: ["trash.fill", "doc.text.fill", "hammer.fill", "globe"],
            action: { engine.startScan() }
        )
    }
}

/// Shown while a section works: its illustration rocking gently, a line for
/// what it is looking at right now, and a Stop orb whose rim fills with progress.
struct RingView: View {
    let progress: Double
    let subtitle: String
    let onCancel: (() -> Void)?
    @Environment(\.activeSection) private var section
    @Environment(\.motionActive) private var motionActive

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 10)
            Isolated {
                HeroIllustration(section: section, satellites: [], sway: true)
                    .environment(\.motionActive, motionActive)
            }
            .frame(width: 300, height: 300)
            VStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textGradient)
                    .shadow(color: section.glow.opacity(0.45), radius: 16)
                Text(subtitle.isEmpty ? " " : subtitle)
                    .font(.system(size: 14, design: .rounded))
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

/// Round Stop button; its rim fills as the work progresses and a soft glow breathes behind it.
private struct StopOrb: View {
    let progress: Double
    let section: Section
    let onStop: (() -> Void)?
    @State private var hover = false

    var body: some View {
        Clock(fps: 24) { t in
            let pulse = 0.5 + 0.5 * sin(t * 2)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [section.glow.opacity(0.75), section.glow.opacity(0)], center: .center, startRadius: 40, endRadius: 75))
                    .frame(width: 150, height: 150)
                    .scaleEffect(0.92 + 0.1 * pulse)
                // Track: dark and thick, so the filled part stands out clearly.
                Circle()
                    .stroke(Color.black.opacity(0.38), lineWidth: 12)
                    .frame(width: 124, height: 124)
                Circle()
                    .stroke(Color.white.opacity(0.10), lineWidth: 12)
                    .frame(width: 124, height: 124)
                // Progress: bright gradient that runs from the start to the current point,
                // ending in a white glowing head.
                let fill = max(0.02, min(progress, 1))
                Circle()
                    .trim(from: 0, to: fill)
                    .stroke(
                        AngularGradient(
                            colors: [section.palette.primary.color, section.palette.accent.color, .white],
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360 * fill)
                        ),
                        style: StrokeStyle(lineWidth: 12, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 124, height: 124)
                    .shadow(color: section.glow.opacity(0.9), radius: 8)
                    .animation(.easeOut(duration: 0.4), value: progress)
                Circle()
                    .fill(.white)
                    .frame(width: 9, height: 9)
                    .shadow(color: .white, radius: 6)
                    .shadow(color: section.glow, radius: 10)
                    .offset(y: -62)
                    .rotationEffect(.degrees(360 * fill))
                    .animation(.easeOut(duration: 0.4), value: progress)
                // Core
                Circle()
                    .fill(section.gradient)
                    .frame(width: 92, height: 92)
                Circle()
                    .fill(RadialGradient(colors: [.white.opacity(0.45), .clear], center: UnitPoint(x: 0.3, y: 0.2), startRadius: 0, endRadius: 60))
                    .frame(width: 92, height: 92)
                Circle()
                    .strokeBorder(.white.opacity(0.5), lineWidth: 1)
                    .frame(width: 92, height: 92)
                if onStop != nil {
                    Text("Stop")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                } else {
                    Image(systemName: "sparkles")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(sin(t * 1.6) * 10))
                }
            }
            .scaleEffect(hover && onStop != nil ? 1.06 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: hover)
            .contentShape(Circle().inset(by: 30))
            .onTapGesture { onStop?() }
            .onHover { hover = $0 }
        }
        .frame(width: 150, height: 150)
    }
}

struct ReviewView: View {
    @EnvironmentObject private var engine: ScanEngine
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
                            items: engine.results?.items(in: category) ?? [],
                            isExpanded: engine.focusCategory == category || expanded.contains(category),
                            onToggleExpand: { toggleExpand(category) },
                            onToggleItem: { engine.toggle($0) },
                            onSelectAll: { engine.setCategorySelected(category, selected: true) },
                            onDeselectAll: { engine.setCategorySelected(category, selected: false) }
                        )
                        .id(category)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 16)
            }
            .onAppear {
                guard let focus = engine.focusCategory else { return }
                DispatchQueue.main.async { proxy.scrollTo(focus, anchor: .top) }
            }
            }
            footer
        }
        .confirmationDialog(
            "Remove \(engine.scopedSelectedItems.count) item\(engine.scopedSelectedItems.count == 1 ? "" : "s") from \(scopeName)?",
            isPresented: $showConfirm,
            titleVisibility: .visible
        ) {
            Button("Remove \(Theme.byteString(engine.scopedSelectedBytes))", role: .destructive) {
                engine.clean(scoped: true)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    /// One category when opened from its card; every category for Review All.
    private var visibleCategories: [JunkCategory] {
        if let focus = engine.focusCategory { return [focus] }
        return engine.results?.categories ?? []
    }

    private var scopeName: String { engine.focusCategory?.rawValue ?? "all categories" }

    private var confirmMessage: String {
        let names = overviewNameList(engine.scopedSelectedItems.sorted { $0.bytes > $1.bytes }.map(\.name))
        let scope = engine.focusCategory.map { "Only \($0.rawValue) is affected — nothing from other categories." } ?? ""
        let how = engine.moveToTrash
            ? "Items are moved to the Trash — you can still restore them."
            : "Items are deleted permanently. This cannot be undone."
        return "\(names)\n\n\(scope)\(scope.isEmpty ? "" : " ")\(how)"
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
        guard count > 0 else { return "Select items to remove" }
        let what = engine.focusCategory.map { " from \($0.rawValue)" } ?? ""
        return "Remove \(count)\(what) (\(Theme.byteString(engine.scopedSelectedBytes)))"
    }

    private var header: some View {
        HStack(alignment: .center) {
            OverviewBackButton { engine.backToOverview() }
            VStack(alignment: .leading, spacing: 2) {
                OverviewBreadcrumb(parent: "Smart Care", current: engine.focusCategory?.rawValue ?? "All junk")
                Text(Theme.byteString(engine.scopedItems.map(\.bytes).reduce(0, +)))
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.accent)
                    .shadow(color: Theme.glowPurple.opacity(0.5), radius: 14)
                    .shimmering(duration: 3)
                Text(engine.focusCategory.map { "in \($0.rawValue.lowercased())" } ?? "of cleanable junk found")
                    .font(.system(size: 14, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 10) {
                    Button {
                        showConfirm = true
                    } label: {
                        Text(cleanLabel)
                            .padding(.horizontal, 6)
                    }
                    .controlSize(.large)
                    .buttonStyle(.glow)
                    .disabled(engine.scopedSelectedItems.isEmpty)
                }
                HStack(spacing: 14) {
                    Button("Select All") { engine.setScopeSelected(true) }
                        .buttonStyle(.link)
                        .font(.caption)
                    Button("Deselect All") { engine.setScopeSelected(false) }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 22)
        .padding(.bottom, 14)
    }

    private var footer: some View {
        HStack {
            Toggle("Move to Trash (safe removal)", isOn: $engine.moveToTrash)
                .font(.caption)
                .toggleStyle(.glassCheck)
            Spacer()
            Text("\(engine.scopedSelectedItems.count) of \(engine.scopedItems.count) selected in \(scopeName) · \(Theme.byteString(engine.scopedSelectedBytes))")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 28)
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
    let onSelectAll: () -> Void
    let onDeselectAll: () -> Void

    @State private var hover = false

    private var totalBytes: Int64 { items.map(\.bytes).reduce(0, +) }
    private var selectedCount: Int { items.filter(\.isSelected).count }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggleExpand) {
                HStack(spacing: 12) {
                    Image(systemName: category.symbol)
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.rawValue)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                        Text("\(selectedCount) of \(items.count) selected")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Text(Theme.byteString(totalBytes))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.accent)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(HoverHighlight(active: hover, cornerRadius: 12))

            if isExpanded {
                Divider().opacity(0.3)
                HStack {
                    Button("Select all") { onSelectAll() }
                    Button("Deselect all") { onDeselectAll() }
                    Spacer()
                    Text("\(items.count) items")
                        .foregroundStyle(Theme.textSecondary)
                }
                .font(.caption)
                .buttonStyle(.link)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)

                LazyVStack(spacing: 2) {
                    ForEach(items.prefix(50)) { item in
                        ItemRow(item: item) { onToggleItem(item) }
                    }
                    if items.count > 50 {
                        Text("\(items.count - 50) more items not shown")
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 6)
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .glassCard(cornerRadius: 12)
        .onHover { hover = $0 }
    }
}

struct ItemRow: View {
    let item: ScannedItem
    let onToggle: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: item.isSelected, size: 20)
            Image(nsImage: FileIcon.image(forPath: item.path.path))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text(item.path.path)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(Theme.byteString(item.bytes))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(item.isSelected ? .primary : .secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .background(HoverHighlight(active: hover, cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { onToggle() }
        .opacity(item.isSelected ? 1 : 0.6)
    }
}

struct CleanedView: View {
    let freed: Int64
    let failed: Int
    @EnvironmentObject private var engine: ScanEngine

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            SuccessBadge()
            VStack(spacing: 8) {
                Text("\(Theme.byteString(freed)) freed")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textGradient)
                if failed > 0 {
                    Text("\(failed) item\(failed == 1 ? "" : "s") couldn't be removed (permission denied).")
                        .font(.system(size: 14))
                        .foregroundStyle(.orange)
                } else {
                    Text("All selected items were removed.")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Button("Done") { engine.done() }
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FailureView: View {
    let message: String
    @EnvironmentObject private var engine: ScanEngine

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

struct PlaceholderView: View {
    let section: Section

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: section.icon)
                .font(.system(size: 54))
                .foregroundStyle(Theme.accent)
            Text(section.rawValue)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textGradient)
            Text("Planned — coming in a future release.")
                .foregroundStyle(Theme.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
