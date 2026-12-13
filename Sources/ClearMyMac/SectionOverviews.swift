import AppKit
import SwiftUI
import ScanningCore
import ToolkitScanning

// The brief each section shows right after a scan. Cards summarise one kind
// of finding and open the matching list; nothing is removed from here except
// through the same confirmation the lists use.

private func chunks<T>(_ items: [T], of size: Int) -> [[T]] {
    stride(from: 0, to: items.count, by: size).map { Array(items[$0..<min($0 + size, items.count)]) }
}

private func plural(_ count: Int, _ word: String, _ pluralWord: String? = nil) -> String {
    "\(count) \(count == 1 ? word : (pluralWord ?? word + "s"))"
}

// MARK: - Smart Care

struct SmartCareOverview: View {
    @EnvironmentObject private var engine: ScanEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var confirm = false

    var body: some View {
        let categories = engine.results?.categories ?? []
        OverviewPage {
            OverviewHeadline(
                value: Theme.byteString(engine.results?.totalBytes ?? 0),
                label: "of junk found",
                subtitle: "\(plural(engine.results?.items.count ?? 0, "item")) in \(plural(categories.count, "category", "categories")) · \(Theme.byteString(engine.selectedBytes)) selected to clean"
            ) {
                Button {
                    confirm = true
                } label: {
                    Label(localizer.tr("Clean \(Theme.byteString(engine.selectedBytes))"), systemImage: "sparkles")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glow)
                .disabled(engine.selectedItems.isEmpty)
                Button(localizer.tr("Review All")) { engine.open(nil) }
                Button {
                    engine.startOver()
                } label: {
                    Label(localizer.tr("Start Over"), systemImage: "arrow.counterclockwise")
                }
                .help(localizer.tr("Back to the start page"))
            }
            .entrance()

            ForEach(Array(chunks(categories, of: 3).enumerated()), id: \.offset) { rowIndex, row in
                OverviewRow {
                    ForEach(Array(row.enumerated()), id: \.element) { index, category in
                        card(category, tint: OverviewTint.all[(rowIndex * 3 + index) % OverviewTint.all.count])
                            .entrance(delay: 0.08 + Double(rowIndex * 3 + index) * 0.06)
                    }
                }
            }
        }
        .confirmationDialog(localizer.tr("Remove selected items?"), isPresented: $confirm, titleVisibility: .visible) {
            Button(localizer.tr("Clean \(engine.selectedItems.count) items (\(Theme.byteString(engine.selectedBytes)))"), role: .destructive) {
                engine.clean()
            }
            Button(localizer.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(localizer.tr(engine.moveToTrash
                ? "Items are moved to the Trash — you can still restore them."
                : "Items are deleted permanently. This cannot be undone."))
        }
    }

    private func card(_ category: JunkCategory, tint: [Color]) -> some View {
        let items = (engine.results?.items(in: category) ?? []).sorted { $0.bytes > $1.bytes }
        let top = max(items.first?.bytes ?? 1, 1)
        let included = engine.isCategorySelected(category)
        return OverviewCard(
            icon: Self.icon(category),
            tint: tint,
            title: Theme.byteString(engine.results?.bytes(in: category) ?? 0),
            detail: "\(category.rawValue) · \(plural(items.count, "item"))\n\(Self.blurb(category))",
            minHeight: 250
        ) {
            OverviewEntries(
                entries: items.prefix(3).map {
                    OverviewEntry(id: $0.id, icon: .file($0.path.path), name: $0.name, value: Theme.byteString($0.bytes), fraction: Double($0.bytes) / Double(top))
                },
                tint: tint
            )
        } actions: {
            Button {
                engine.setCategorySelected(category, selected: !included)
            } label: {
                HStack(spacing: 6) {
                    GlassCheck(isOn: included, size: 17)
                    Text(localizer.tr("Include"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer()
            Button(localizer.tr("Review")) { engine.open(category) }
                .buttonStyle(.glow)
        }
    }

    private static func icon(_ category: JunkCategory) -> String {
        switch category {
        case .systemJunk: return "trash.circle.fill"
        case .creativeAndMessaging: return "film.stack.fill"
        case .systemData: return "externaldrive.fill.badge.timemachine"
        case .trashBins: return "trash.fill"
        case .devJunk: return "hammer.fill"
        case .appLanguages: return "globe"
        case .brokenPrefs: return "gear.badge.questionmark"
        }
    }

    private static func blurb(_ category: JunkCategory) -> String {
        switch category {
        case .systemJunk: return "Caches, logs and temp files apps rebuild on their own."
        case .creativeAndMessaging: return "Regenerable video render caches and messaging media caches."
        case .systemData: return "Local iOS backups, Mail downloads and Messages attachments."
        case .trashBins: return "Files already sitting in your Trash."
        case .devJunk: return "Build caches, DerivedData and old simulators."
        case .appLanguages: return "Translations for languages you don't use."
        case .brokenPrefs: return "Corrupt settings files and dead symlinks."
        }
    }
}

// MARK: - My Clutter

struct ClutterOverview: View {
    @EnvironmentObject private var engine: ClutterEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        let results = engine.results
        let large = (results?.largeFiles ?? []).sorted { $0.bytes > $1.bytes }
        let old = (results?.oldFiles ?? []).sorted { $0.bytes > $1.bytes }
        let duplicates = (results?.duplicates ?? []).sorted { $0.wastedBytes > $1.wastedBytes }
        OverviewPage {
            OverviewHeadline(
                value: Theme.byteString(engine.totalBytes),
                label: "of clutter found",
                subtitle: "In Downloads, Documents, Desktop and your media folders · nothing is selected until you choose"
            ) {
                Button {
                    engine.open(.mediaSqueezer)
                } label: {
                    Label(localizer.tr("Media Squeezer"), systemImage: "film.stack")
                }
                Button {
                    engine.startOver()
                } label: {
                    Label(localizer.tr("Start Over"), systemImage: "arrow.counterclockwise")
                }
                .help(localizer.tr("Back to the start page"))
            }
            .entrance()

            OverviewRow {
                devProjectsCard()
                    .entrance(delay: 0.08)
                duplicatesCard(duplicates)
                    .entrance(delay: 0.12)
                similarPhotosCard()
                    .entrance(delay: 0.16)
            }

            OverviewRow {
                fileCard(
                    files: large, icon: "externaldrive.fill", tint: OverviewTint.ocean,
                    title: large.isEmpty ? "No large files" : "\(Theme.byteString(large.map(\.bytes).reduce(0, +))) in large files",
                    detail: large.isEmpty ? "Nothing over 100 MB." : "\(plural(large.count, "file")) over 100 MB.",
                    showAge: false, tab: .large
                )
                .entrance(delay: 0.20)
                fileCard(
                    files: old, icon: "clock.fill", tint: OverviewTint.gold,
                    title: old.isEmpty ? "No old files" : "\(Theme.byteString(old.map(\.bytes).reduce(0, +))) of old files",
                    detail: old.isEmpty ? "Everything was touched this year." : "\(plural(old.count, "file")) nobody opened in over a year.",
                    showAge: true, tab: .old
                )
                .entrance(delay: 0.24)
            }
        }
    }

    private func devProjectsCard() -> some View {
        let projects = engine.projectArtifacts
        let bytes = projects.map(\.bytes).reduce(0, +)
        let staleCount = projects.filter(\.isDefaultSelected).count
        let top = max(projects.first?.bytes ?? 1, 1)
        return OverviewCard(
            icon: "shippingbox.fill",
            tint: OverviewTint.mint,
            title: projects.isEmpty ? "No build folders" : "\(Theme.byteString(bytes)) in dev projects",
            detail: projects.isEmpty
                ? "No node_modules, target, or .venv found."
                : "\(plural(projects.count, "build folder")) (\(staleCount) untouched 30d+ & clean in Git).",
            minHeight: 270
        ) {
            OverviewEntries(
                entries: projects.prefix(4).map { item in
                    OverviewEntry(
                        id: item.id,
                        icon: .symbol(item.kind.symbol),
                        name: "\(item.projectName)/\(item.artifactDirectory.lastPathComponent)",
                        value: Theme.byteString(item.bytes),
                        fraction: Double(item.bytes) / Double(top)
                    )
                },
                tint: OverviewTint.mint
            )
        } actions: {
            Button(localizer.tr("Review")) { engine.open(.projectPurge) }
                .buttonStyle(.glow)
        }
    }

    private func similarPhotosCard() -> some View {
        let clusters = engine.similarPhotoClusters
        let bytes = clusters.map(\.reclaimableBytes).reduce(0, +)
        return OverviewCard(
            icon: "photo.on.rectangle.angled",
            tint: OverviewTint.rose,
            title: clusters.isEmpty ? "No similar photos" : "\(Theme.byteString(bytes)) in similar photos",
            detail: clusters.isEmpty
                ? "No near-duplicate photo bursts found."
                : "\(plural(clusters.count, "burst cluster")) via 64-bit dHash · sharpest Best Shot kept.",
            minHeight: 270
        ) {
            OverviewEntries(
                entries: clusters.prefix(4).map { cluster in
                    OverviewEntry(
                        id: cluster.id,
                        icon: .symbol("photo.fill"),
                        name: cluster.members.first?.name ?? "Burst",
                        value: "×\(cluster.members.count)"
                    )
                },
                tint: OverviewTint.rose
            )
        } actions: {
            Button(localizer.tr("Review")) { engine.open(.similarPhotos) }
                .buttonStyle(.glow)
                .disabled(clusters.isEmpty)
        }
    }

    private func fileCard(files: [ClutterFile], icon: String, tint: [Color], title: String, detail: String, showAge: Bool, tab: ClutterEngine.Tab) -> some View {
        let top = max(files.first?.bytes ?? 1, 1)
        return OverviewCard(icon: icon, tint: tint, title: title, detail: detail, minHeight: 300) {
            OverviewEntries(
                entries: files.prefix(4).map { file in
                    OverviewEntry(
                        id: file.id,
                        icon: .file(file.url.path),
                        name: file.name,
                        value: showAge ? Self.age(file) : Theme.byteString(file.bytes),
                        fraction: showAge ? nil : Double(file.bytes) / Double(top)
                    )
                },
                tint: tint
            )
        } actions: {
            Button(localizer.tr("Review")) { engine.open(tab) }
                .buttonStyle(.glow)
                .disabled(files.isEmpty)
        }
    }

    private func duplicatesCard(_ groups: [DuplicateGroup]) -> some View {
        let wasted = groups.map(\.wastedBytes).reduce(0, +)
        return OverviewCard(
            icon: "doc.on.doc.fill",
            tint: OverviewTint.violet,
            title: groups.isEmpty ? "No duplicates" : "\(Theme.byteString(wasted)) in duplicates",
            detail: groups.isEmpty ? "Every file is one of a kind." : "\(plural(groups.count, "set")) of identical files. One copy of each is always kept.",
            minHeight: 300
        ) {
            OverviewEntries(
                entries: groups.prefix(4).map { group in
                    OverviewEntry(
                        id: group.id,
                        icon: .file(group.files.first?.url.path ?? "/"),
                        name: group.files.first?.name ?? "Duplicate",
                        value: "×\(group.files.count)"
                    )
                },
                tint: OverviewTint.violet
            )
        } actions: {
            Button(localizer.tr("Review")) { engine.open(.duplicates) }
                .buttonStyle(.glow)
                .disabled(groups.isEmpty)
        }
    }

    private static func age(_ file: ClutterFile) -> String {
        guard let days = file.ageDays else { return Theme.byteString(file.bytes) }
        if days >= 365 { return "\(days / 365)y old" }
        return "\(days / 30)mo old"
    }
}

// MARK: - Performance

struct PerformanceOverview: View {
    @EnvironmentObject private var engine: PerformanceEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        let items = engine.results?.items ?? []
        let thirdParty = items.filter(Self.isThirdParty)
        let processes = (engine.consumers?.processes ?? []).sorted { $0.memoryBytes > $1.memoryBytes }
        OverviewPage {
            OverviewHeadline(
                value: "\(thirdParty.count)",
                label: thirdParty.count == 1 ? "app starts with your Mac" : "apps start with your Mac",
                subtitle: "Plus \(items.count - thirdParty.count) of Apple's own, which stay protected · \(plural(processes.count, "process", "processes")) measured right now"
            ) {
                Button {
                    engine.open(.startup)
                } label: {
                    Label(localizer.tr("Review Startup Items"), systemImage: "power")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glow)
                Button {
                    engine.startOver()
                } label: {
                    Label(localizer.tr("Start Over"), systemImage: "arrow.counterclockwise")
                }
                .help(localizer.tr("Back to the start page"))
            }
            .entrance()

            OverviewRow {
                startupCard(items: items, thirdParty: thirdParty)
                    .entrance(delay: 0.08)
                memoryCard(processes)
                    .entrance(delay: 0.14)
                snapshotsCard()
                    .entrance(delay: 0.20)
            }
        }
    }

    /// The scanner's isApple flag misses many of Apple's own agents, so also
    /// treat com.apple.* identifiers and anything under /System as Apple's.
    private static func isThirdParty(_ item: StartupItem) -> Bool {
        !item.isApple
            && !item.name.hasPrefix("com.apple.")
            && !(item.bundleID ?? "").hasPrefix("com.apple.")
            && !item.url.path.hasPrefix("/System/")
    }

    private func startupCard(items: [StartupItem], thirdParty: [StartupItem]) -> some View {
        let login = thirdParty.filter { $0.type == .loginItem }.count
        let agents = thirdParty.filter { $0.type == .launchAgent }.count
        let daemons = thirdParty.filter { $0.type == .launchDaemon }.count
        return OverviewCard(
            icon: "power",
            tint: OverviewTint.gold,
            title: thirdParty.isEmpty ? "Only Apple starts up" : "\(plural(thirdParty.count, "app")) launch at login",
            detail: "\(plural(login, "login item")) · \(plural(agents, "agent")) · \(plural(daemons, "background service")) from other apps. Each one slows startup a little.",
            minHeight: 300
        ) {
            OverviewEntries(
                entries: thirdParty.prefix(5).map {
                    OverviewEntry(id: $0.id, icon: .file($0.url.path), name: $0.name, value: $0.type.rawValue)
                },
                tint: OverviewTint.gold
            )
        } actions: {
            Button(localizer.tr("Review")) { engine.open(.startup) }
                .buttonStyle(.glow)
                .disabled(items.isEmpty)
        }
    }

    private func memoryCard(_ processes: [RunningProcess]) -> some View {
        let top = Array(processes.prefix(5))
        let maxBytes = max(top.first?.memoryBytes ?? 1, 1)
        return OverviewCard(
            icon: "memorychip.fill",
            tint: OverviewTint.rose,
            title: "Heaviest right now",
            detail: "The top \(top.count) use \(Theme.byteString(top.map(\.memoryBytes).reduce(0, +))) of memory. Quitting them frees it up.",
            minHeight: 300
        ) {
            OverviewEntries(
                entries: top.map {
                    OverviewEntry(id: "\($0.pid)", icon: .file($0.path), name: $0.name, value: Theme.byteString($0.memoryBytes), fraction: Double($0.memoryBytes) / Double(maxBytes))
                },
                tint: OverviewTint.rose
            )
        } actions: {
            Button(localizer.tr("Review")) { engine.open(.consumers) }
                .buttonStyle(.glow)
                .disabled(processes.isEmpty)
        }
    }

    private func snapshotsCard() -> some View {
        let snaps = engine.snapshots?.snapshots ?? []
        let vms = engine.snapshots?.virtualDisks ?? []
        let vmBytes = engine.snapshots?.totalVirtualDiskBytes ?? 0
        var entries: [OverviewEntry] = snaps.prefix(3).map {
            OverviewEntry(id: $0.id, icon: .symbol("clock.arrow.2.circlepath"), name: $0.displayDate, value: "APFS")
        }
        entries.append(contentsOf: vms.prefix(max(1, 5 - entries.count)).map {
            OverviewEntry(id: $0.id, icon: .file($0.url.path), name: $0.title, value: Theme.byteString($0.bytes))
        })
        return OverviewCard(
            icon: "externaldrive.fill.badge.timemachine",
            tint: OverviewTint.ocean,
            title: snaps.isEmpty && vms.isEmpty
                ? "No local snapshots"
                : "\(plural(snaps.count, "snapshot")) · \(Theme.byteString(vmBytes)) VMs",
            detail: "Local Time Machine APFS snapshots and virtual machine disk images hidden inside System Data.",
            minHeight: 300
        ) {
            OverviewEntries(entries: entries, tint: OverviewTint.ocean)
        } actions: {
            Button(localizer.tr("Review")) { engine.open(.snapshots) }
                .buttonStyle(.glow)
        }
    }
}

// MARK: - Protection

struct ProtectionOverview: View {
    @EnvironmentObject private var engine: ProtectionEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        let pushSites = engine.allPushPermissions
        let riskyPush = engine.pushResults?.highRiskCount ?? 0
        let groups = engine.privacy?.groups ?? []
        let extensions = engine.allExtensions
        OverviewPage {
            OverviewHeadline(
                value: riskyPush > 0 ? "\(riskyPush)" : "\(engine.allTraces.count)",
                label: riskyPush > 0
                    ? (riskyPush == 1 ? "suspicious push alert site" : "suspicious push alert sites")
                    : (engine.allTraces.count == 1 ? "privacy trace found" : "privacy traces found"),
                subtitle: "\(plural(pushSites.count, "allowed push site")) · \(Theme.byteString(engine.privacy?.totalBytes ?? 0)) of traces · \(plural(extensions.count, "browser extension"))"
            ) {
                Button {
                    engine.open(riskyPush > 0 ? .pushAlerts : .privacy)
                } label: {
                    Label(localizer.tr(riskyPush > 0 ? "Review Web Push Alerts" : "Review Traces"), systemImage: riskyPush > 0 ? "bell.slash.fill" : "eye.slash.fill")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glow)
                Button {
                    engine.open(.persistence)
                } label: {
                    Label(localizer.tr("Persistence Audit"), systemImage: "shield.lefthalf.filled")
                }
                Button {
                    engine.open(.scrubber)
                } label: {
                    Label(localizer.tr("Metadata & Links"), systemImage: "location.slash.fill")
                }
                Button {
                    engine.startOver()
                } label: {
                    Label(localizer.tr("Start Over"), systemImage: "arrow.counterclockwise")
                }
                .help(localizer.tr("Back to the start page"))
            }
            .entrance()

            OverviewRow {
                OverviewCard(
                    icon: "bell.slash.fill",
                    tint: OverviewTint.rose,
                    title: pushSites.isEmpty ? "No web push sites" : "\(plural(pushSites.count, "push site")) (\(riskyPush) risky)",
                    detail: pushSites.isEmpty
                        ? "No websites are permitted to send desktop push alerts."
                        : "Websites permitted to send desktop notifications across Safari, Chrome, Brave, Edge, Arc and Firefox.",
                    minHeight: 265
                ) {
                    OverviewEntries(
                        entries: pushSites.prefix(4).map {
                            OverviewEntry(
                                id: $0.id,
                                icon: .symbol($0.risk >= .suspicious ? "exclamationmark.triangle.fill" : "bell.fill"),
                                name: $0.displayHost,
                                value: "\($0.browser.rawValue) · \($0.risk.rawValue)"
                            )
                        },
                        tint: OverviewTint.rose
                    )
                } actions: {
                    Button(localizer.tr("Review")) { engine.open(.pushAlerts) }
                        .buttonStyle(.glow)
                }
                .entrance(delay: 0.08)

                OverviewCard(
                    icon: "eye.slash.fill",
                    tint: OverviewTint.violet,
                    title: groups.isEmpty ? "No traces left" : "\(Theme.byteString(engine.privacy?.totalBytes ?? 0)) of traces",
                    detail: groups.isEmpty ? "Nothing to wipe." : "Recent items, download history and website data apps keep about you.",
                    minHeight: 265
                ) {
                    OverviewEntries(
                        entries: groups.map {
                            OverviewEntry(id: $0.id, icon: .symbol($0.category.symbol), name: $0.category.rawValue, value: "\(plural($0.traces.count, "file")) · \(Theme.byteString($0.totalBytes))")
                        },
                        tint: OverviewTint.violet
                    )
                } actions: {
                    Button(localizer.tr("Review")) { engine.open(.privacy) }
                        .buttonStyle(.glow)
                        .disabled(groups.isEmpty)
                }
                .entrance(delay: 0.12)
            }

            OverviewRow {
                OverviewCard(
                    icon: "puzzlepiece.extension.fill",
                    tint: OverviewTint.mint,
                    title: extensions.isEmpty ? "No extensions" : plural(extensions.count, "browser extension"),
                    detail: extensions.isEmpty ? "Your browsers run without add-ons." : "Add-ons can read the pages you visit. Remove the ones you don't recognise.",
                    minHeight: 265
                ) {
                    OverviewEntries(
                        entries: BrowserKind.allCases.compactMap { browser in
                            let count = extensions.filter { $0.browser == browser }.count
                            guard count > 0 else { return nil }
                            return OverviewEntry(id: browser.id, icon: .symbol("globe"), name: browser.rawValue, value: plural(count, "extension"))
                        },
                        tint: OverviewTint.mint
                    )
                } actions: {
                    Button(localizer.tr("Review")) { engine.open(.extensions) }
                        .buttonStyle(.glow)
                        .disabled(extensions.isEmpty)
                }
                .entrance(delay: 0.16)

                OverviewCard(
                    icon: "location.slash.fill",
                    tint: OverviewTint.ocean,
                    title: "Metadata & Link Scrubber",
                    detail: "Strip GPS coordinates, camera serials and PDF author tags locally, or clean utm_* & fbclid trackers from copied links.",
                    minHeight: 265
                ) {
                    OverviewEntries(
                        entries: [
                            OverviewEntry(id: "exif", icon: .symbol("photo.badge.checkmark.fill"), name: "Photo EXIF & GPS Stripper", value: "JPEG · HEIC · PNG · WebP"),
                            OverviewEntry(id: "pdf", icon: .symbol("doc.badge.gearshape.fill"), name: "PDF Author & Producer Scrubber", value: "PDFKit Local"),
                            OverviewEntry(id: "url", icon: .symbol("link"), name: "Clipboard URL Tracker Cleaner", value: "utm_* · fbclid · gclid"),
                        ],
                        tint: OverviewTint.ocean
                    )
                } actions: {
                    Button(localizer.tr("Open Scrubber")) { engine.open(.scrubber) }
                        .buttonStyle(.glow)
                }
                .entrance(delay: 0.20)
            }
        }
    }
}

// MARK: - Cloud Cleanup

struct CloudOverview: View {
    @EnvironmentObject private var engine: CloudCleanupEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        OverviewPage {
            OverviewHeadline(
                value: Theme.byteString(engine.totalLocal),
                label: "of cloud files on this Mac",
                subtitle: "From \(plural(engine.cards.count, "provider")) · " + (engine.totalCacheBytes > 0
                    ? "\(Theme.byteString(engine.totalCacheBytes)) of sync caches can be cleared"
                    : "no sync caches need clearing")
            ) {
                Button {
                    engine.openList()
                } label: {
                    Label(localizer.tr("Review Caches"), systemImage: "arrow.triangle.2.circlepath")
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glow)
                .disabled(engine.cards.isEmpty)
                Button {
                    engine.startOver()
                } label: {
                    Label(localizer.tr("Start Over"), systemImage: "arrow.counterclockwise")
                }
                .help(localizer.tr("Back to the start page"))
            }
            .entrance()

            if engine.cards.isEmpty {
                OverviewCard(icon: "icloud.slash.fill", tint: OverviewTint.ocean, title: "No cloud storage found", detail: "iCloud Drive, Dropbox, Google Drive and OneDrive aren't set up on this Mac.", minHeight: 160) {
                    EmptyView()
                } actions: {
                    EmptyView()
                }
                .entrance(delay: 0.08)
            }

            ForEach(Array(chunks(engine.cards, of: 2).enumerated()), id: \.offset) { rowIndex, row in
                OverviewRow {
                    ForEach(Array(row.enumerated()), id: \.element.id) { index, card in
                        providerCard(card, tint: OverviewTint.all[(rowIndex * 2 + index + 1) % OverviewTint.all.count])
                            .entrance(delay: 0.08 + Double(rowIndex * 2 + index) * 0.06)
                    }
                }
            }
        }
    }

    private func providerCard(_ card: CloudCleanupEngine.ProviderCard, tint: [Color]) -> some View {
        let summary = card.summary
        let cacheBytes = card.caches.map(\.bytes).reduce(0, +)
        var detail = "\(Theme.byteString(summary.localBytes)) on disk · \(plural(summary.itemCount, "file"))"
        if summary.datalessCount > 0 { detail += " · \(summary.datalessCount) online-only" }
        return OverviewCard(
            icon: summary.name == "iCloud Drive" ? "icloud.fill" : "cloud.fill",
            tint: tint,
            title: summary.name,
            detail: detail,
            minHeight: 210
        ) {
            OverviewEntries(
                entries: card.caches.isEmpty
                    ? [OverviewEntry(id: "none", icon: .symbol("checkmark.circle.fill"), name: "No sync cache worth clearing", value: "")]
                    : [OverviewEntry(id: "cache", icon: .symbol("arrow.triangle.2.circlepath"), name: "Sync caches", value: Theme.byteString(cacheBytes))],
                tint: tint
            )
        } actions: {
            Button(localizer.tr("Review")) { engine.openList() }
                .buttonStyle(.glow)
        }
    }
}
