import AppKit
import SwiftUI
import UninstallerScanning

/// First screen after an Applications scan: a short brief of what was found,
/// with one card per finding that opens the matching list.
struct AppsOverviewView: View {
    @EnvironmentObject private var engine: UninstallerEngine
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
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            Button(confirmButton, role: .destructive) {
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
            Button("Cancel", role: .cancel) { confirm = nil }
        } message: {
            Text(engine.moveToTrash
                ? "Everything goes to the Trash, so you can still restore it."
                : "Files are deleted permanently. This cannot be undone.")
        }
    }

    // MARK: Headline

    private var headline: some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(engine.allApps.count)")
                    .font(.system(size: 54, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.accent)
                    .contentTransition(.numericText())
                Text("apps you can manage")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textGradient)
            }
            Text(subtitle)
                .font(.system(size: 14, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
            HStack(spacing: 10) {
                Button {
                    engine.open(.applications)
                } label: {
                    Label("Manage All Apps", systemImage: "square.grid.2x2.fill")
                        .padding(.horizontal, 6)
                }
                .controlSize(.large)
                .buttonStyle(.glow)
                Button {
                    engine.startOver()
                } label: {
                    Label("Start Over", systemImage: "arrow.counterclockwise")
                }
                .help("Back to the start page")
                    .controlSize(.large)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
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
            Button("Review") { engine.open(.applications, filter: .unused) }
                .buttonStyle(.glow)
                .disabled(apps.isEmpty)
        }
    }

    private var largestCard: some View {
        let top = Array(engine.largestApps.prefix(4))
        let maxBytes = max(top.first?.bytes ?? 1, 1)
        return OverviewCard(
            icon: "chart.bar.fill",
            tint: [Color(red: 0.25, green: 0.65, blue: 1.0), Color(red: 0.30, green: 0.90, blue: 0.85)],
            title: "Your heaviest apps",
            detail: "The top 4 take \(Theme.byteString(top.map(\.bytes).reduce(0, +)))."
        ) {
            VStack(spacing: 9) {
                ForEach(top) { app in
                    HStack(spacing: 10) {
                        Image(nsImage: FileIcon.image(forPath: app.url.path))
                            .resizable()
                            .frame(width: 22, height: 22)
                        Text(app.name)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .frame(width: 120, alignment: .leading)
                        GeometryReader { geo in
                            Capsule()
                                .fill(LinearGradient(colors: [Color(red: 0.25, green: 0.65, blue: 1.0), Color(red: 0.30, green: 0.90, blue: 0.85)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(8, geo.size.width * CGFloat(Double(app.bytes) / Double(maxBytes))))
                                .frame(maxHeight: .infinity)
                        }
                        .frame(height: 7)
                        Text(Theme.byteString(app.bytes))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                            .monospacedDigit()
                            .frame(width: 64, alignment: .trailing)
                    }
                }
            }
            .padding(.top, 4)
        } actions: {
            Button("Review") { engine.open(.applications, filter: .largest) }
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
            Button("Review") { engine.open(.leftovers) }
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
            Button("Review") { engine.open(.installers) }
                .disabled(count == 0)
            Button("Remove") { confirm = .installers }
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
