import AppKit
import SwiftUI
import UninstallerScanning

/// First screen after an Applications scan: a short brief of what was found,
/// with one card per finding that opens the matching list.
struct AppsOverviewView: View {
    @EnvironmentObject private var engine: UninstallerEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var confirm: Confirm?

    private enum Confirm: Identifiable {
        case leftovers, installers
        var id: Self { self }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                headline
                    .entrance()
                // Heights come from content; fixedSize + maxHeight: .infinity
                // stretches every card in a row to the tallest one, so the
                // left card and the right column share top and bottom edges.
                HStack(alignment: .top, spacing: 16) {
                    unusedCard
                        .frame(minWidth: 260, maxWidth: 340, minHeight: 440, maxHeight: .infinity)
                        .entrance(delay: 0.08)
                    VStack(spacing: 16) {
                        largestCard
                            .fixedSize(horizontal: false, vertical: true)
                            .entrance(delay: 0.14)
                        HStack(alignment: .top, spacing: 16) {
                            leftoversCard
                                .frame(maxHeight: .infinity)
                                .entrance(delay: 0.2)
                            installersCard
                                .frame(maxHeight: .infinity)
                                .entrance(delay: 0.26)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 28)
            .padding(.top, 18)
            .padding(.bottom, 24)
        }
        .confirmationDialog(localizer.tr(confirmTitle), isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            Button(localizer.tr(confirmButton), role: .destructive) {
                switch confirm {
                case .leftovers:
                    engine.selectAllLeftovers(true)
                    Task { await engine.removeSelectedLeftovers() }
                case .installers:
                    engine.selectAllInstallers(true)
                    Task { await engine.removeSelectedInstallers() }
                case nil: break
                }
                confirm = nil
            }
            Button(localizer.tr("Cancel"), role: .cancel) { confirm = nil }
        } message: {
            Text(localizer.tr(engine.moveToTrash
                ? "Everything goes to the Trash, so you can still restore it."
                : "Files are deleted permanently. This cannot be undone."))
        }
    }

    // MARK: Headline

    private var headline: some View {
        OverviewHeadline(
            value: "\(engine.allApps.count)",
            label: "apps you can manage",
            subtitle: subtitle
        ) {
            Button {
                engine.open(.applications)
            } label: {
                Label(localizer.tr("Manage All Apps"), systemImage: "square.grid.2x2.fill")
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.glow)
            Button {
                engine.setBrowserTab(.updates)
                engine.open(.updates)
            } label: {
                Label(localizer.tr("Updates (Opt-In)"), systemImage: "arrow.down.circle")
            }
            .help(localizer.tr("Opt-in update checker for non-App-Store apps (offline by default)"))
            Button {
                engine.startOver()
            } label: {
                Label(localizer.tr("Start Over"), systemImage: "arrow.counterclockwise")
            }
            .help(localizer.tr("Back to the start page"))
        }
    }

    private var subtitle: String {
        var parts = ["\(Theme.byteString(engine.allApps.map(\.bytes).reduce(0, +))) installed"]
        if engine.protectedAppCount > 0 {
            parts.append("\(engine.protectedAppCount) system apps protected")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Cards

    private var unusedCard: some View {
        let apps = engine.unusedApps
        let bytes = apps.map(\.bytes).reduce(0, +)
        return OverviewCard(
            icon: "moon.zzz.fill",
            tint: [Color(red: 0.55, green: 0.45, blue: 1.0), Color(red: 0.95, green: 0.45, blue: 0.85)],
            title: !engine.insightsReady ? "Checking app usage…"
                : apps.isEmpty ? "Every app is in use" : "\(apps.count) app\(apps.count == 1 ? "" : "s") you don't use",
            detail: apps.isEmpty
                ? "Nothing has sat unopened for two months."
                : "Not opened in over 2 months · \(Theme.byteString(bytes)). Uninstall them to win the space back."
        ) {
            AppIconFan(apps: Array(apps.prefix(5)))
                .frame(maxWidth: .infinity)
                .frame(height: 150)
                .opacity(apps.isEmpty ? 0 : 1)
        } actions: {
            Button(localizer.tr("Review")) { engine.open(.applications, filter: .unused) }
                .buttonStyle(.glow)
                .disabled(apps.isEmpty)
        }
    }

    private var largestCard: some View {
        let top = Array(engine.largestApps.prefix(4))
        let maxBytes = max(top.first?.bytes ?? 1, 1)
        return OverviewCard(
            icon: "chart.bar.fill",
            tint: OverviewTint.ocean,
            title: "Your heaviest apps",
            detail: "The top 4 take \(Theme.byteString(top.map(\.bytes).reduce(0, +)))."
        ) {
            OverviewEntries(
                entries: top.map { app in
                    OverviewEntry(
                        id: app.id,
                        icon: .file(app.url.path),
                        name: app.name,
                        value: Theme.byteString(app.bytes),
                        fraction: Double(app.bytes) / Double(maxBytes)
                    )
                },
                tint: OverviewTint.ocean,
                barWidth: 160
            )
        } actions: {
            Button(localizer.tr("Review")) { engine.open(.applications, filter: .largest) }
                .buttonStyle(.glow)
        }
    }

    private var leftoversCard: some View {
        let count = engine.results?.leftovers.count ?? 0
        return OverviewCard(
            icon: "archivebox.fill",
            tint: [Color(red: 1.0, green: 0.62, blue: 0.30), Color(red: 1.0, green: 0.38, blue: 0.50)],
            title: count == 0 ? "No leftovers" : "\(Theme.byteString(engine.allLeftoverBytes)) of leftovers",
            detail: count == 0
                ? "Removed apps left nothing behind."
                : "\(count) item\(count == 1 ? "" : "s") from apps that are no longer on this Mac. Review before removing."
        ) {
            EmptyView()
        } actions: {
            Button(localizer.tr("Review")) { engine.open(.leftovers) }
                .buttonStyle(.glow)
                .disabled(count == 0)
        }
    }

    private var installersCard: some View {
        let count = engine.installers.count
        return OverviewCard(
            icon: "shippingbox.fill",
            tint: [Color(red: 0.35, green: 0.85, blue: 0.55), Color(red: 0.20, green: 0.70, blue: 0.95)],
            title: !engine.insightsReady ? "Looking for installers…"
                : count == 0 ? "No installer files" : "\(Theme.byteString(engine.installerBytes)) of installers",
            detail: count == 0
                ? "No .dmg or .pkg files in Downloads or on the Desktop."
                : "\(count) .dmg / .pkg file\(count == 1 ? "" : "s") in Downloads and on the Desktop — usually safe once the app is installed."
        ) {
            EmptyView()
        } actions: {
            Button(localizer.tr("Review")) { engine.open(.installers) }
                .disabled(count == 0)
            Button(localizer.tr("Remove")) { confirm = .installers }
                .buttonStyle(.glow)
                .disabled(count == 0)
        }
    }

    private var confirmTitle: String {
        switch confirm {
        case .leftovers: return "Remove \(Theme.byteString(engine.allLeftoverBytes)) of leftovers?"
        case .installers: return "Remove \(engine.installers.count) installer file\(engine.installers.count == 1 ? "" : "s")?"
        case nil: return ""
        }
    }

    private var confirmButton: String {
        switch confirm {
        case .leftovers: return "Remove All Leftovers"
        case .installers: return "Remove \(Theme.byteString(engine.installerBytes))"
        case nil: return ""
        }
    }
}

/// Up to five app icons fanned out like a hand of cards.
private struct AppIconFan: View {
    let apps: [InstalledApplication]

    var body: some View {
        ZStack {
            ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                let mid = Double(apps.count - 1) / 2
                let offset = Double(index) - mid
                Image(nsImage: FileIcon.image(forPath: app.url.path))
                    .resizable()
                    .frame(width: 84, height: 84)
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 5)
                    .rotationEffect(.degrees(offset * 9), anchor: .bottom)
                    .offset(x: offset * 46, y: abs(offset) * 8)
                    .zIndex(-abs(offset))
            }
        }
    }
}
