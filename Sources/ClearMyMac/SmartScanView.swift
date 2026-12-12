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
            subtitle: "Sweep application caches, diagnostic logs, Xcode & package-manager build caches, and Trash bins in one pass.",
            features: [
                HeroFeature(icon: "internaldrive", title: "Application caches & diagnostic logs"),
                HeroFeature(icon: "hammer", title: "Xcode, SwiftPM, npm, pnpm, Cargo, Gradle & uv caches"),
                HeroFeature(icon: "trash", title: "Local & external volume Trash bins"),
            ],
            action: { engine.startScan() }
        )
    }
}

/// Precision native macOS progress view shared across all scanners and cleaners.
struct RingView: View {
    let progress: Double
    let subtitle: String
    let onCancel: (() -> Void)?
    @Environment(\.activeSection) private var section

    var body: some View {
        let clamped = max(0.02, min(progress, 1.0))
        VStack(spacing: 22) {
            Spacer()

            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.08), lineWidth: 6)
                    .frame(width: 88, height: 88)
                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(
                        section.glow,
                        style: StrokeStyle(lineWidth: 6, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 88, height: 88)
                    .animation(.easeOut(duration: 0.12), value: clamped)

                Text("\(Int((clamped * 100).rounded()))%")
                    .font(.system(size: 17, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
            }

            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle.isEmpty ? " " : subtitle)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 520)
            }

            if let onCancel {
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var title: String {
        guard onCancel != nil else { return "Cleaning selected items…" }
        switch section {
        case .smartCare: return "Scanning caches, logs & developer toolchains…"
        case .spaceLens: return "Analyzing disk usage…"
        case .applications: return "Scanning applications & leftovers…"
        case .performance: return "Inspecting startup items & processes…"
        case .protection: return "Scanning privacy traces & extensions…"
        case .myClutter: return "Scanning large, old & duplicate files…"
        case .cloudCleanup: return "Inspecting local cloud storage caches…"
        case .aiTools: return "Scanning AI tools & agent worktrees…"
        case .assistant: return "Scanning…"
        }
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
                    LazyVStack(spacing: 12) {
                        ForEach(visibleCategories, id: \.self) { category in
                            CategoryCard(
                                category: category,
                                items: filteredItems(in: category),
                                isExpanded: engine.focusCategory == category || expanded.contains(category) || !engine.searchText.isEmpty,
                                onToggleExpand: { toggleExpand(category) },
                                onToggleItem: { engine.toggle($0) },
                                onExcludeItem: { engine.exclude($0) },
                                onSelectAll: { engine.setCategorySelected(category, selected: true) },
                                onDeselectAll: { engine.setCategorySelected(category, selected: false) }
                            )
                            .id(category)
                        }
                    }
                    .padding(.horizontal, 24)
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
        let how = engine.moveToTrash
            ? "Items are moved to the Trash so you can restore them if needed."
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
        guard count > 0 else { return "Select Items" }
        return "Clean \(Theme.byteString(engine.scopedSelectedBytes))"
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            OverviewBackButton { engine.backToOverview() }
            VStack(alignment: .leading, spacing: 2) {
                OverviewBreadcrumb(parent: "Smart Care", current: engine.focusCategory?.rawValue ?? "All Junk")
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Theme.byteString(engine.scopedItems.map(\.bytes).reduce(0, +)))
                        .font(.system(size: 26, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    Text(engine.focusCategory.map { "in \($0.rawValue.lowercased())" } ?? "found")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                TextField("Filter items…", text: $engine.searchText)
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

            HStack(spacing: 10) {
                Button("Select All") { engine.setScopeSelected(true) }
                    .buttonStyle(.link)
                    .font(.system(size: 12))
                Button("None") { engine.setScopeSelected(false) }
                    .buttonStyle(.link)
                    .font(.system(size: 12))
                Button {
                    showConfirm = true
                } label: {
                    Text(cleanLabel)
                }
                .controlSize(.large)
                .buttonStyle(.glow)
                .disabled(engine.scopedSelectedItems.isEmpty)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    private var footer: some View {
        HStack {
            Toggle("Move to Trash", isOn: $engine.moveToTrash)
                .font(.system(size: 12))
                .toggleStyle(.glassCheck)
            Spacer()
            Text("\(engine.scopedSelectedItems.count) of \(engine.scopedItems.count) selected · \(Theme.byteString(engine.scopedSelectedBytes)) · Right-click any row to reveal or exclude")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 24)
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

    private var totalBytes: Int64 { items.map(\.bytes).reduce(0, +) }
    private var selectedCount: Int { items.filter(\.isSelected).count }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggleExpand) {
                HStack(spacing: 12) {
                    Image(systemName: category.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Section.smartCare.glow)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.rawValue)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("\(selectedCount) of \(items.count) selected")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Text(Theme.byteString(totalBytes))
                        .font(.system(size: 14, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                GlowDivider()
                HStack(spacing: 12) {
                    Button("Select all") { onSelectAll() }
                    Button("Deselect all") { onDeselectAll() }
                    Spacer()
                    Text("\(items.count) items")
                        .foregroundStyle(Theme.textTertiary)
                }
                .font(.system(size: 11.5))
                .buttonStyle(.link)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)

                let displayed = showAll ? items : Array(items.prefix(80))
                LazyVStack(spacing: 1) {
                    ForEach(displayed) { item in
                        ItemRow(
                            item: item,
                            onToggle: { onToggleItem(item) },
                            onExclude: { onExcludeItem(item) }
                        )
                    }
                    if !showAll && items.count > 80 {
                        Button("Show all \(items.count) items…") {
                            showAll = true
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                    }
                }
                .padding(.bottom, 6)
            }
        }
        .glassCard(cornerRadius: 10)
    }
}

struct ItemRow: View {
    let item: ScannedItem
    let onToggle: () -> Void
    var onExclude: (() -> Void)? = nil
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            GlassCheck(isOn: item.isSelected, size: 16)
            Image(nsImage: FileIcon.image(forPath: item.path.path))
                .resizable()
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(item.path.path.replacingOccurrences(of: DemoMode.homePath, with: "~"))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(Theme.byteString(item.bytes))
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(item.isSelected ? Theme.textPrimary : Theme.textSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .background(HoverHighlight(active: hover, cornerRadius: 6))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { onToggle() }
        .fileContextMenu(url: item.path, onExclude: onExclude)
    }
}

struct CleanedView: View {
    let freed: Int64
    let failed: Int
    @EnvironmentObject private var engine: ScanEngine

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            SuccessBadge()
            VStack(spacing: 6) {
                Text("\(Theme.byteString(freed)) freed")
                    .font(.system(size: 26, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                if failed > 0 {
                    Text("\(failed) item\(failed == 1 ? "" : "s") couldn't be removed (permission denied).")
                        .font(.system(size: 13))
                        .foregroundStyle(.orange)
                } else {
                    Text("Selected items have been cleaned.")
                        .font(.system(size: 13.5))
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
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle")
                .font(.system(size: 42))
                .foregroundStyle(Theme.textSecondary)
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 60)
            Button("Scan Again") { engine.startScan() }
                .controlSize(.large)
                .buttonStyle(.glow)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
