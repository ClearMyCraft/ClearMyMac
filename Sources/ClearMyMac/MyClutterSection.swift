import SwiftUI
import AppKit
import ScanningCore
import ToolkitScanning
import CleaningCore

@MainActor
final class ClutterEngine: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case large = "Large Files"
        case old = "Old Files"
        case duplicates = "Duplicates"
        case projectPurge = "Dev Build Folders"
        case similarPhotos = "Similar Photos"
        case mediaSqueezer = "Media Squeezer"

        var id: String { rawValue }
    }

    enum Phase: Equatable {
        case idle
        case scanning
        case browsing
        case removing
        case done(freed: Int64, removed: Int, failed: Int)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle {
        didSet { SoundFX.phaseChanged(from: oldValue, to: phase) }
    }
    @Published private(set) var results: ClutterScanResults?
    @Published private(set) var projectArtifacts: [PurgableProjectArtifact] = []
    @Published private(set) var similarPhotoClusters: [SimilarPhotoCluster] = []
    @Published private(set) var squeezableMedia: [SqueezableMediaItem] = []
    @Published private(set) var mediaSqueezeStatus: String?
    @Published private(set) var isScanningPhotosLibrary = false
    @Published private(set) var customProjectRoots: [URL] = []
    @Published private(set) var selectedFiles = Set<String>()
    @Published private(set) var selectedGroups = Set<String>()
    @Published private(set) var selectedProjectIDs = Set<String>()
    @Published private(set) var selectedPhotoIDs = Set<String>()
    @Published private(set) var progress = 0.0
    @Published private(set) var progressText = ""
    @Published var tab: Tab = .large
    @Published var moveToTrash: Bool = UserDefaults.standard.object(forKey: IgnoreStore.defaultMoveToTrashKey) as? Bool ?? true
    @Published var showOverview = true

    private var scanTask: Task<Void, Never>?

    var isBusy: Bool {
        switch phase {
        case .scanning, .removing: return true
        default: return false
        }
    }

    init() {
        if DemoMode.isEnabled { loadDemo() }
    }

    func loadDemo() {
        let demo = DemoData.clutter
        results = demo
        projectArtifacts = DemoData.projectPurge
        similarPhotoClusters = DemoData.similarPhotos
        squeezableMedia = DemoData.squeezableMedia
        selectedFiles = []
        selectedGroups = Set(demo.duplicates.map(\.id))
        selectedProjectIDs = Set(projectArtifacts.filter(\.isDefaultSelected).map(\.id))
        selectedPhotoIDs = Set(similarPhotoClusters.flatMap { $0.members.filter { !$0.isBestShot }.map(\.id) })
        progress = 1
        showOverview = true
        phase = .browsing
    }

    func startScan() {
        guard !isBusy else { return }
        if DemoMode.isEnabled { return loadDemo() }
        results = nil
        projectArtifacts = []
        similarPhotoClusters = []
        squeezableMedia = []
        mediaSqueezeStatus = nil
        selectedFiles = []
        selectedGroups = []
        selectedProjectIDs = []
        selectedPhotoIDs = []
        progress = 0
        progressText = "Preparing…"
        phase = .scanning
        let extraRoots = customProjectRoots
        scanTask = Task { [weak self] in
            guard let self else { return }
            let clutterSink = ProgressSink { [weak self] fraction, text in
                await MainActor.run { self?.applyProgress(fraction * 0.50, text) }
            }
            let projectSink = ProgressSink { [weak self] fraction, text in
                await MainActor.run { self?.applyProgress(0.50 + fraction * 0.30, text) }
            }
            let photoSink = ProgressSink { [weak self] fraction, text in
                await MainActor.run { self?.applyProgress(0.80 + fraction * 0.20, text) }
            }

            let rootsToSearch = (ProjectPurgeScanner.defaultSearchRoots() + extraRoots)
            async let clutterTask = offMain {
                await ClutterScanner().scan(sink: clutterSink)
            }
            async let projectTask = offMain {
                await ProjectPurgeScanner().scan(roots: rootsToSearch, sink: projectSink)
            }
            async let photoTask = offMain {
                await PhotoSimilarityScanner().scan(sink: photoSink)
            }
            async let mediaTask = offMain {
                await MediaSqueezer().scan()
            }

            let (outcome, projectsFound, photosFound, mediaFound) = await (clutterTask, projectTask, photoTask, mediaTask)
            guard !Task.isCancelled else { return }

            let filtered = ClutterScanResults(
                largeFiles: outcome.largeFiles.filter { !IgnoreStore.shared.isExcluded($0.url) },
                oldFiles: outcome.oldFiles.filter { !IgnoreStore.shared.isExcluded($0.url) },
                duplicates: outcome.duplicates.compactMap { group in
                    let kept = group.files.filter { !IgnoreStore.shared.isExcluded($0.url) }
                    return kept.count > 1 ? DuplicateGroup(files: kept, contentHash: group.contentHash) : nil
                }
            )
            let filteredProjects = projectsFound.filter { !IgnoreStore.shared.isExcluded($0.artifactDirectory) }
            let filteredPhotos = photosFound.compactMap { cluster -> SimilarPhotoCluster? in
                let kept = cluster.members.filter { !IgnoreStore.shared.isExcluded($0.url) }
                return kept.count >= 2 ? SimilarPhotoCluster(id: cluster.id, members: kept) : nil
            }

            self.results = filtered
            self.projectArtifacts = filteredProjects
            self.similarPhotoClusters = filteredPhotos
            self.squeezableMedia = mediaFound.filter { !IgnoreStore.shared.isExcluded($0.url) }
            self.selectedFiles = []
            self.selectedGroups = Set(filtered.duplicates.map(\.id))
            // Only projects untouched 30+ days AND clean in Git are selected by default
            self.selectedProjectIDs = Set(filteredProjects.filter(\.isDefaultSelected).map(\.id))
            // Best shots stay unselected; redundant burst frames are pre-selected
            self.selectedPhotoIDs = Set(filteredPhotos.flatMap { $0.members.filter { !$0.isBestShot }.map(\.id) })
            self.progress = 1
            self.showOverview = true
            self.phase = .browsing
        }
    }

    func addProjectSearchFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Scan Developer Folder"
        if panel.runModal() == .OK {
            var existing = Set(customProjectRoots.map(\.standardizedFileURL.path))
            for url in panel.urls where existing.insert(url.standardizedFileURL.path).inserted {
                customProjectRoots.append(url.standardizedFileURL)
            }
            startScan()
        }
    }

    func backToOverview() { showOverview = true }

    func startOver() {
        guard !isBusy else { return }
        results = nil
        projectArtifacts = []
        similarPhotoClusters = []
        squeezableMedia = []
        mediaSqueezeStatus = nil
        selectedFiles = []
        selectedGroups = []
        selectedProjectIDs = []
        selectedPhotoIDs = []
        showOverview = true
        phase = .idle
    }

    func open(_ tab: Tab) {
        self.tab = tab
        if tab == .large || tab == .old {
            selectedFiles = []
        }
        showOverview = false
    }

    var totalBytes: Int64 {
        guard let results else { return 0 }
        var seen = Set<String>()
        var bytes: Int64 = 0
        for file in results.largeFiles + results.oldFiles where seen.insert(file.id).inserted {
            bytes += file.bytes
        }
        let dupBytes = results.duplicates.map(\.wastedBytes).reduce(0, +)
        let projBytes = projectArtifacts.map(\.bytes).reduce(0, +)
        let photoBytes = similarPhotoClusters.map(\.reclaimableBytes).reduce(0, +)
        return bytes + dupBytes + projBytes + photoBytes
    }

    func cancel() {
        guard phase == .scanning else { return }
        scanTask?.cancel()
        scanTask = nil
        phase = results == nil ? .idle : .browsing
    }

    private func applyProgress(_ fraction: Double, _ text: String) {
        progress = fraction
        progressText = text
    }

    func toggleFile(_ file: ClutterFile) {
        if selectedFiles.contains(file.id) {
            selectedFiles.remove(file.id)
        } else {
            selectedFiles.insert(file.id)
        }
    }

    func toggleGroup(_ group: DuplicateGroup) {
        if selectedGroups.contains(group.id) {
            selectedGroups.remove(group.id)
        } else {
            selectedGroups.insert(group.id)
        }
    }

    func toggleProject(_ item: PurgableProjectArtifact) {
        if selectedProjectIDs.contains(item.id) {
            selectedProjectIDs.remove(item.id)
        } else {
            selectedProjectIDs.insert(item.id)
        }
    }

    func togglePhoto(_ member: SimilarPhotoMember) {
        if selectedPhotoIDs.contains(member.id) {
            selectedPhotoIDs.remove(member.id)
        } else {
            selectedPhotoIDs.insert(member.id)
        }
    }

    func setAll(_ enabled: Bool) {
        guard let results else { return }
        switch tab {
        case .large:
            selectedFiles = enabled ? Set(results.largeFiles.map(\.id)) : selectedFiles.subtracting(results.largeFiles.map(\.id))
        case .old:
            selectedFiles = enabled ? Set(results.oldFiles.map(\.id)) : selectedFiles.subtracting(results.oldFiles.map(\.id))
        case .duplicates:
            selectedGroups = enabled ? Set(results.duplicates.map(\.id)) : []
        case .projectPurge:
            // Select All skips dirty git repositories; user must tick uncommitted repos individually
            selectedProjectIDs = enabled
                ? Set(projectArtifacts.filter { !$0.hasUncommittedGitChanges }.map(\.id))
                : []
        case .similarPhotos:
            selectedPhotoIDs = enabled
                ? Set(similarPhotoClusters.flatMap { $0.members.filter { !$0.isBestShot }.map(\.id) })
                : []
        case .mediaSqueezer:
            break
        }
    }

    func selectStaleProjectsOnly() {
        selectedProjectIDs = Set(projectArtifacts.filter(\.isDefaultSelected).map(\.id))
    }

    var scopeFiles: [ClutterFile] {
        switch tab {
        case .large: return results?.largeFiles ?? []
        case .old: return results?.oldFiles ?? []
        case .duplicates, .projectPurge, .similarPhotos, .mediaSqueezer: return []
        }
    }

    var scopeGroups: [DuplicateGroup] { tab == .duplicates ? results?.duplicates ?? [] : [] }
    var scopeProjects: [PurgableProjectArtifact] { tab == .projectPurge ? projectArtifacts : [] }
    var scopePhotoMembers: [SimilarPhotoMember] {
        tab == .similarPhotos ? similarPhotoClusters.flatMap(\.members) : []
    }

    var selectedBytes: Int64 {
        scopeFiles.filter { selectedFiles.contains($0.id) }.map(\.bytes).reduce(0, +)
            + scopeGroups.filter { selectedGroups.contains($0.id) }.map(\.wastedBytes).reduce(0, +)
            + scopeProjects.filter { selectedProjectIDs.contains($0.id) }.map(\.bytes).reduce(0, +)
            + scopePhotoMembers.filter { selectedPhotoIDs.contains($0.id) }.map(\.bytes).reduce(0, +)
    }

    var selectedCount: Int {
        scopeFiles.filter { selectedFiles.contains($0.id) }.count
            + scopeGroups.filter { selectedGroups.contains($0.id) }.reduce(0) { $0 + $1.files.count - 1 }
            + scopeProjects.filter { selectedProjectIDs.contains($0.id) }.count
            + scopePhotoMembers.filter { selectedPhotoIDs.contains($0.id) }.count
    }

    var selectedNames: [String] {
        scopeFiles.filter { selectedFiles.contains($0.id) }.sorted { $0.bytes > $1.bytes }.map(\.name)
            + scopeGroups.filter { selectedGroups.contains($0.id) }.map { "extra copies of \($0.files.first?.name ?? "file")" }
            + scopeProjects.filter { selectedProjectIDs.contains($0.id) }.map { "\($0.projectName)/\($0.artifactDirectory.lastPathComponent)" }
            + scopePhotoMembers.filter { selectedPhotoIDs.contains($0.id) }.map(\.name)
    }

    func removeSelected() async {
        guard results != nil, !isBusy else { return }
        var targets: [RemovalTarget] = []
        for file in scopeFiles where selectedFiles.contains(file.id) {
            targets.append(RemovalTarget(
                url: file.url,
                bytes: file.bytes,
                safetyReason: "User-selected large or stale file in \(file.url.deletingLastPathComponent().lastPathComponent)."
            ))
        }
        for group in scopeGroups where selectedGroups.contains(group.id) {
            guard let keeper = group.files.first else { continue }
            for file in group.keep(keeper) {
                targets.append(RemovalTarget(
                    url: file.url,
                    bytes: file.bytes,
                    safetyReason: "Byte-identical SHA-256 duplicate; primary copy at \(keeper.url.path) stays untouched."
                ))
            }
        }
        for proj in scopeProjects where selectedProjectIDs.contains(proj.id) {
            targets.append(RemovalTarget(
                url: proj.artifactDirectory,
                bytes: proj.bytes,
                safetyReason: proj.safetyReason
            ))
        }
        var photoKitIDsToDelete: [String] = []
        for photo in scopePhotoMembers where selectedPhotoIDs.contains(photo.id) {
            if let assetID = photo.photoKitAssetID {
                photoKitIDsToDelete.append(assetID)
            } else {
                targets.append(RemovalTarget(
                    url: photo.url,
                    bytes: photo.bytes,
                    safetyReason: "Visually similar burst/duplicate photo; sharpest Best Shot in cluster stays untouched."
                ))
            }
        }
        guard (!targets.isEmpty || !photoKitIDsToDelete.isEmpty), !DemoMode.isEnabled else { return }

        phase = .removing
        progressText = "Cleaning up…"
        progress = 0

        var photoKitRemovedCount = 0
        var photoKitFreedBytes: Int64 = 0
        if !photoKitIDsToDelete.isEmpty {
            let matchingBytes = scopePhotoMembers
                .filter { if let id = $0.photoKitAssetID { return photoKitIDsToDelete.contains(id) } else { return false } }
                .map(\.bytes)
                .reduce(0, +)
            if let deleted = try? await PhotoSimilarityScanner.deletePhotoKitAssets(localIdentifiers: photoKitIDsToDelete) {
                photoKitRemovedCount = deleted
                photoKitFreedBytes = matchingBytes
                let removedIDSet = Set(photoKitIDsToDelete)
                selectedPhotoIDs.subtract(removedIDSet)
                applyRemovedPaths(removedIDSet)
            }
        }

        if targets.isEmpty {
            phase = .done(freed: photoKitFreedBytes, removed: photoKitRemovedCount, failed: 0)
            applyProgress(1, "Done")
            return
        }
        let sink = ProgressSink { [weak self] fraction, text in
            await MainActor.run { self?.applyProgress(fraction, text) }
        }
        let remover = ConfigDependentFileRemover(moveToTrash: moveToTrash)
        let currentTabName = "My Clutter · \(tab.rawValue)"
        let outcome = await Task.detached(priority: .userInitiated) {
            await CleaningProcessor.clean(targets, remover: remover, sink: sink, sectionName: currentTabName)
        }.value

        let failedPaths = Set(outcome.failed)
        let removedPaths = Set(targets.map(\.url.path)).subtracting(failedPaths)
        selectedFiles.subtract(removedPaths)
        selectedProjectIDs.subtract(removedPaths)
        selectedPhotoIDs.subtract(removedPaths)
        applyRemovedPaths(removedPaths)

        phase = .done(
            freed: outcome.freed + photoKitFreedBytes,
            removed: removedPaths.count + photoKitRemovedCount,
            failed: failedPaths.count
        )
        applyProgress(1, "Done")
    }

    func scanApplePhotosLibraryOptIn() {
        guard !isScanningPhotosLibrary, !DemoMode.isEnabled else { return }
        isScanningPhotosLibrary = true
        Task {
            let sink = ProgressSink { _, _ in }
            let clusters = await offMain {
                await PhotoSimilarityScanner().scanApplePhotosLibrary(sink: sink)
            }
            var existingIDs = Set(self.similarPhotoClusters.map(\.id))
            for cluster in clusters where existingIDs.insert(cluster.id).inserted {
                self.similarPhotoClusters.append(cluster)
                for member in cluster.members where !member.isBestShot {
                    self.selectedPhotoIDs.insert(member.id)
                }
            }
            self.isScanningPhotosLibrary = false
        }
    }

    func squeezeSingleMedia(_ item: SqueezableMediaItem) {
        if DemoMode.isEnabled {
            mediaSqueezeStatus = "Demo preview · In live use, \(item.name) compresses on-device and moves the untouched original to macOS Trash."
            return
        }
        mediaSqueezeStatus = "Compressing \(item.name) on-device (original backed up to Trash)…"
        Task {
            do {
                let outcome = try await Task.detached(priority: .userInitiated) {
                    try await MediaSqueezer().squeeze(item)
                }.value
                self.squeezableMedia.removeAll { $0.id == item.id }
                self.mediaSqueezeStatus = "Saved \(Theme.byteString(outcome.savedBytes)) on \(item.name) — original moved safely to macOS Trash."
                SoundFX.play(.success)
            } catch {
                self.mediaSqueezeStatus = error.localizedDescription
            }
        }
    }

    private func applyRemovedPaths(_ removed: Set<String>) {
        if let results {
            let large = results.largeFiles.filter { !removed.contains($0.id) }
            let old = results.oldFiles.filter { !removed.contains($0.id) }
            let duplicates = results.duplicates.compactMap { group -> DuplicateGroup? in
                let remaining = group.files.filter { !removed.contains($0.id) }
                guard remaining.count > 1 else { return nil }
                return DuplicateGroup(files: remaining, contentHash: group.contentHash)
            }
            self.results = ClutterScanResults(largeFiles: large, oldFiles: old, duplicates: duplicates)
        }
        projectArtifacts.removeAll { removed.contains($0.id) }
        similarPhotoClusters = similarPhotoClusters.compactMap { cluster in
            let remaining = cluster.members.filter { !removed.contains($0.id) }
            return remaining.count >= 2 ? SimilarPhotoCluster(id: cluster.id, members: remaining) : nil
        }
    }

    func dismissSummary() {
        phase = .browsing
    }

    func exclude(_ file: ClutterFile) {
        IgnoreStore.shared.add(file.url)
        selectedFiles.remove(file.id)
        applyRemovedPaths([file.id])
    }
}

struct MyClutterView: View {
    @EnvironmentObject private var engine: ClutterEngine

    var body: some View {
        switch engine.phase {
        case .idle: ClutterIntroView()
        case .scanning: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: { engine.cancel() })
        case .browsing:
            if engine.showOverview { ClutterOverview() } else { ClutterBrowserView() }
        case .removing: RingView(progress: engine.progress, subtitle: engine.progressText, onCancel: nil)
        case .done(let freed, let removed, let failed): SectionDoneView(freed: freed, removed: removed, failed: failed, what: "item\(removed == 1 ? "" : "s")", onDone: { engine.dismissSummary() })
        case .failed(let message): SectionFailureView(message: message) { engine.startScan() }
        }
    }
}

private struct ClutterIntroView: View {
    @EnvironmentObject private var engine: ClutterEngine

    var body: some View {
        SectionHero(
            section: .myClutter,
            title: "My Clutter",
            subtitle: "Sweep large & old downloads, exact duplicates, stale developer build folders (node_modules, target, .venv), and similar photos.",
            features: [
                HeroFeature(icon: "shippingbox.fill", title: "Dev project purge (node_modules, target, .venv)"),
                HeroFeature(icon: "doc.on.doc.fill", title: "Exact SHA-256 duplicates & large downloads"),
                HeroFeature(icon: "photo.on.rectangle.angled", title: "Perceptual similar & burst photos"),
            ],
            satellites: ["shippingbox.fill", "doc.on.doc.fill", "photo.on.rectangle.angled", "arrow.down.doc.fill"],
            action: { engine.startScan() }
        )
    }
}

private struct ClutterBrowserView: View {
    @EnvironmentObject private var engine: ClutterEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var pendingRemove = false

    var body: some View {
        VStack(spacing: 0) {
            ClutterHeader()
            ClutterTabStrip()
            GlowDivider()
            ScrollView {
                LazyVStack(spacing: 8) {
                    switch engine.tab {
                    case .large:
                        fileRows(engine.results?.largeFiles ?? [], emptyText: "No large files over 100 MB")
                    case .old:
                        fileRows(engine.results?.oldFiles ?? [], emptyText: "No files untouched in over a year")
                    case .duplicates:
                        duplicateRows
                    case .projectPurge:
                        projectPurgeRows
                    case .similarPhotos:
                        similarPhotoRows
                    case .mediaSqueezer:
                        mediaSqueezerRows
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
            }
            if engine.tab != .mediaSqueezer {
                ClutterFooter(pendingRemove: $pendingRemove)
            }
        }
        .confirmationDialog(
            localizer.tr("Remove selected items?"),
            isPresented: $pendingRemove,
            titleVisibility: .visible
        ) {
            Button(localizer.tr("Remove (\(Theme.byteString(engine.selectedBytes)))"), role: .destructive) {
                Task { await engine.removeSelected() }
            }
            Button(localizer.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(overviewNameList(engine.selectedNames) + "\n\n" + localizer.tr(engine.moveToTrash
                ? "Items are moved to the Trash & logged in History so you can restore them in 1 click."
                : "Items are deleted permanently. This cannot be undone."))
        }
    }

    @ViewBuilder
    private func fileRows(_ files: [ClutterFile], emptyText: String) -> some View {
        if files.isEmpty {
            ClutterEmptyView(text: emptyText)
        }
        ForEach(files) { file in
            ClutterFileRow(
                file: file,
                isSelected: engine.selectedFiles.contains(file.id),
                onToggle: { engine.toggleFile(file) },
                onExclude: { engine.exclude(file) }
            )
        }
    }

    @ViewBuilder
    private var duplicateRows: some View {
        let groups = engine.results?.duplicates ?? []
        if groups.isEmpty {
            ClutterEmptyView(text: "No exact duplicates found — files are hashed by content")
        }
        ForEach(groups) { group in
            DuplicateGroupRow(
                group: group,
                isSelected: engine.selectedGroups.contains(group.id),
                onToggle: { engine.toggleGroup(group) }
            )
        }
    }

    @ViewBuilder
    private var projectPurgeRows: some View {
        HStack {
            Text(localizer.tr("Only projects untouched for 30+ days and clean in Git are pre-selected by default."))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Button(localizer.tr("Add Developer Folder…")) {
                engine.addProjectSearchFolder()
            }
            .buttonStyle(.glassPill)
            .controlSize(.small)
        }
        .padding(.bottom, 4)

        if engine.projectArtifacts.isEmpty {
            ClutterEmptyView(text: "No node_modules, target, .venv, .next, or Pods folders found — click Add Developer Folder… to scan custom paths.")
        }
        ForEach(engine.projectArtifacts) { item in
            ProjectArtifactRow(
                item: item,
                isSelected: engine.selectedProjectIDs.contains(item.id),
                onToggle: { engine.toggleProject(item) }
            )
        }
    }

    @ViewBuilder
    private var similarPhotoRows: some View {
        HStack {
            Text(localizer.tr("Scans ~/Pictures, Desktop & Downloads offline. Optionally include your macOS Apple Photos Library via PhotoKit."))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Button(localizer.tr(engine.isScanningPhotosLibrary ? "Scanning Photos Library…" : "Include Apple Photos Library")) {
                engine.scanApplePhotosLibraryOptIn()
            }
            .buttonStyle(.glassPill)
            .controlSize(.small)
            .disabled(engine.isScanningPhotosLibrary)
        }
        .padding(.bottom, 4)

        if engine.similarPhotoClusters.isEmpty {
            ClutterEmptyView(text: "No visually similar photo bursts found in ~/Pictures, Desktop, or Downloads")
        }
        ForEach(engine.similarPhotoClusters) { cluster in
            SimilarPhotoClusterCard(cluster: cluster)
        }
    }

    @ViewBuilder
    private var mediaSqueezerRows: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(localizer.tr("Shrink oversized images (ImageIO) and high-bitrate videos (hardware HEVC) 100% on-device. Every untouched original is moved to macOS Trash first and logged in Cleanup History."))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
            if let status = engine.mediaSqueezeStatus {
                Text(localizer.tr(status))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.glowCyan)
            }
        }
        .padding(.bottom, 6)

        if engine.squeezableMedia.isEmpty {
            ClutterEmptyView(text: "No oversized unoptimized images or high-bitrate videos found in ~/Pictures, ~/Movies, Desktop, or Downloads")
        }
        ForEach(engine.squeezableMedia) { item in
            HStack(spacing: 12) {
                Image(systemName: item.kind == .video ? "film.fill" : "photo.badge.arrow.down.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.glowPurple)
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(.system(size: 13, weight: .semibold))
                        Text(item.dimensionsDescription)
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.10)))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Text(localizer.tr("Why safe: \(item.safetyReason)"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    Text(item.url.path.replacingOccurrences(of: DemoMode.homePath, with: "~"))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Theme.byteString(item.originalBytes))
                        .font(.system(size: 12.5, weight: .semibold))
                        .monospacedDigit()
                    Text(localizer.tr("Save ~\(Theme.byteString(item.estimatedSavedBytes))"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.glowCyan)
                }
                Button(localizer.tr("Squeeze")) {
                    engine.squeezeSingleMedia(item)
                }
                .buttonStyle(.glow)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .glassCard(cornerRadius: 10)
        }
    }
}

private struct ClutterTabStrip: View {
    @EnvironmentObject private var engine: ClutterEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ClutterEngine.Tab.allCases) { tab in
                let active = engine.tab == tab
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                        engine.open(tab)
                    }
                } label: {
                    Text(localizer.tr(tab.rawValue))
                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? .white : Theme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(active ? Color.white.opacity(0.16) : Color.white.opacity(0.05))
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 10)
    }
}

private struct ProjectArtifactRow: View {
    let item: PurgableProjectArtifact
    let isSelected: Bool
    let onToggle: () -> Void
    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    private var ageBadgeText: String {
        if item.ageDays >= 365 { return "\(item.ageDays / 365)y untouched" }
        if item.ageDays >= 30 { return "\(item.ageDays)d untouched" }
        return item.ageDays == 0 ? "Active today" : "Active (\(item.ageDays)d ago)"
    }

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
                .contentShape(Rectangle())
                .onTapGesture { onToggle() }
            Image(systemName: item.kind.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(item.ageDays >= 30 ? Theme.glowCyan : Theme.textSecondary)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("\(item.projectName) / \(item.artifactDirectory.lastPathComponent)")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(localizer.tr(ageBadgeText))
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill((item.ageDays >= 30 ? Color.cyan : Color.gray).opacity(0.16)))
                        .foregroundStyle(item.ageDays >= 30 ? Theme.glowCyan : Theme.textSecondary)
                    if item.hasUncommittedGitChanges {
                        Text(localizer.tr("Uncommitted git edits"))
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.18)))
                            .foregroundStyle(.orange)
                    }
                }
                Text(item.artifactDirectory.path.replacingOccurrences(of: DemoMode.homePath, with: "~"))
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
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassCard(cornerRadius: 10)
        .background(HoverHighlight(active: hover, cornerRadius: 10))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibleRow(selected: isSelected) { onToggle() }
        .fileContextMenu(url: item.artifactDirectory)
    }
}

private struct SimilarPhotoClusterCard: View {
    let cluster: SimilarPhotoCluster
    @EnvironmentObject private var engine: ClutterEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "photo.on.rectangle.angled")
                    .foregroundStyle(Theme.glowPurple)
                Text(localizer.tr("\(cluster.members.count) similar shots · \(Theme.byteString(cluster.reclaimableBytes)) reclaimable"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(localizer.tr("Sharpest Best Shot stays protected"))
                    .font(.system(size: 11))
                    .foregroundStyle(.green)
            }

            ForEach(cluster.members) { member in
                let selected = engine.selectedPhotoIDs.contains(member.id)
                HStack(spacing: 10) {
                    GlassCheck(isOn: selected, size: 18)
                    Image(nsImage: FileIcon.image(forPath: member.url.path))
                        .resizable()
                        .frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(member.name)
                                .font(.system(size: 12.5, weight: .medium))
                            if member.isBestShot {
                                Text(localizer.tr("Best Shot · Kept"))
                                    .font(.system(size: 9.5, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(Color.green.opacity(0.18)))
                                    .foregroundStyle(.green)
                            }
                            Text("\(member.pixelWidth)×\(member.pixelHeight)")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        Text(member.url.path.replacingOccurrences(of: DemoMode.homePath, with: "~"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Text(Theme.byteString(member.bytes))
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.03)))
                .contentShape(Rectangle())
                .accessibleRow(selected: selected) { engine.togglePhoto(member) }
                .fileContextMenu(url: member.url)
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 11)
    }
}

private struct ClutterHeader: View {
    @EnvironmentObject private var engine: ClutterEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(alignment: .center) {
            OverviewBackButton { engine.backToOverview() }
            VStack(alignment: .leading, spacing: 2) {
                OverviewBreadcrumb(parent: "My Clutter", current: engine.tab.rawValue)
                Text(headerBytes)
                    .font(.system(size: 26, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text(localizer.tr(headerCaption))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 10) {
                    if engine.tab == .projectPurge {
                        Button(localizer.tr("Select 30d+ Clean Only")) { engine.selectStaleProjectsOnly() }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                    Button(localizer.tr("Select All")) { engine.setAll(true) }
                        .buttonStyle(.link)
                        .font(.caption)
                    Button(localizer.tr("Deselect All")) { engine.setAll(false) }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 10)
    }

    private var headerBytes: String {
        switch engine.tab {
        case .large:
            return Theme.byteString(engine.results?.largeFiles.map(\.bytes).reduce(0, +) ?? 0)
        case .old:
            return Theme.byteString(engine.results?.oldFiles.map(\.bytes).reduce(0, +) ?? 0)
        case .duplicates:
            return Theme.byteString(engine.results?.duplicates.map(\.wastedBytes).reduce(0, +) ?? 0)
        case .projectPurge:
            return Theme.byteString(engine.projectArtifacts.map(\.bytes).reduce(0, +))
        case .similarPhotos:
            return Theme.byteString(engine.similarPhotoClusters.map(\.reclaimableBytes).reduce(0, +))
        case .mediaSqueezer:
            return Theme.byteString(engine.squeezableMedia.map(\.estimatedSavedBytes).reduce(0, +))
        }
    }

    private var headerCaption: String {
        switch engine.tab {
        case .large: return "in files over 100 MB"
        case .old: return "in files untouched for 365+ days"
        case .duplicates: return "wasted by exact duplicate copies"
        case .projectPurge: return "in rebuildable node_modules, target, .venv, .next & Pods folders"
        case .similarPhotos: return "in visually similar burst & near-duplicate photos (64-bit dHash)"
        case .mediaSqueezer: return "estimated savings from on-device ImageIO & hardware HEVC compression"
        }
    }
}

private struct ClutterFooter: View {
    @Binding var pendingRemove: Bool
    @EnvironmentObject private var engine: ClutterEngine
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack {
            Toggle(localizer.tr("Move to Trash (safe removal)"), isOn: $engine.moveToTrash)
                .font(.caption)
                .toggleStyle(.glassCheck)
            Spacer()
            Text(localizer.tr("\(engine.selectedCount) selected · \(Theme.byteString(engine.selectedBytes))"))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
            Button {
                pendingRemove = true
            } label: {
                Text(localizer.tr(engine.selectedCount == 0
                    ? "Select items first"
                    : "Remove \(engine.selectedCount) from \(engine.tab.rawValue) (\(Theme.byteString(engine.selectedBytes)))"))
                    .padding(.horizontal, 6)
            }
            .controlSize(.large)
            .buttonStyle(.glow)
            .disabled(engine.selectedCount == 0)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
        .glassBar()
    }
}

private struct ClutterEmptyView: View {
    let text: String
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 10) {
            Spacer().frame(height: 40)
            Image(systemName: "sparkles")
                .font(.system(size: 40))
                .foregroundStyle(Theme.accent)
            Text(localizer.tr(text))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
        }
    }
}

private struct ClutterFileRow: View {
    let file: ClutterFile
    let isSelected: Bool
    let onToggle: () -> Void
    var onExclude: (() -> Void)? = nil

    @State private var hover = false
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
                .contentShape(Rectangle())
                .onTapGesture { onToggle() }
            Image(nsImage: FileIcon.image(forPath: file.url.path))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(file.url.deletingLastPathComponent().path)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let days = file.ageDays {
                        Text("· \(localizer.tr("\(ageString(days)) old"))")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            Spacer()
            Text(Theme.byteString(file.bytes))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(HoverHighlight(active: hover, cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibleRow(selected: isSelected) { onToggle() }
        .fileContextMenu(url: file.url, onExclude: onExclude)
        .opacity(isSelected ? 1 : 0.88)
    }

    private func ageString(_ days: Int) -> String {
        if days >= 365 { return "\(days / 365)y" }
        if days >= 30 { return "\(days / 30)mo" }
        return "\(days)d"
    }
}

private struct DuplicateGroupRow: View {
    let group: DuplicateGroup
    let isSelected: Bool
    let onToggle: () -> Void
    @ObservedObject private var localizer = AppLocalizer.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                GlassCheck(isOn: isSelected, size: 20)
                    .contentShape(Rectangle())
                    .onTapGesture { onToggle() }
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(localizer.tr("\(group.files.count) identical copies · \(Theme.byteString(group.fileBytes)) each"))
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(localizer.tr("Why safe: SHA-256 content-verified copies — one original copy is always preserved."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text(localizer.tr("\(Theme.byteString(group.wastedBytes)) wasted"))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(group.files.count > 1 ? AnyShapeStyle(Color.primary) : AnyShapeStyle(Theme.textSecondary))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .accessibleRow(selected: isSelected) { onToggle() }

            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(group.files.enumerated()), id: \.element.id) { index, file in
                    HStack(spacing: 6) {
                        Image(systemName: index == 0 ? "pin" : "trash")
                            .font(.system(size: 9))
                            .foregroundStyle(index == 0 ? Color.green : Theme.textSecondary)
                        Text(file.url.path)
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(localizer.tr(index == 0 ? "kept" : "removed"))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(index == 0 ? .green : .secondary)
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 7)
        }
        .glassCard(cornerRadius: 8)
        .opacity(isSelected ? 1 : 0.85)
    }
}
