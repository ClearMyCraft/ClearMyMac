import AppKit
import SwiftUI
import SpaceLensScanning

/// Space Lens after a scan: an interactive ring map of the open folder next to
/// its list (click a slice or a row to go a layer deeper), plus a Large Files
/// view that lists every big file on its own.
struct LensMapView: View {
    @EnvironmentObject private var lens: SpaceLensEngine
    @ObservedObject private var localizer = AppLocalizer.shared
    @State private var showConfirm = false
    @Namespace private var rotorSpace

    var body: some View {
        VStack(spacing: 0) {
            header
            GlowDivider()
            switch lens.mode {
            case .map: mapBody
            case .largeFiles: largeFilesBody
            }
            footer
        }
        .confirmationDialog(
            localizer.tr("Remove selected items?"),
            isPresented: $showConfirm,
            titleVisibility: .visible
        ) {
            Button(localizer.tr("Remove"), role: .destructive) { lens.clean() }
            Button(localizer.tr("Cancel"), role: .cancel) {}
        } message: {
            Text(overviewNameList(lens.selectedNames) + "\n\n" + localizer.tr(lens.moveToTrash
                ? "Items are moved to the Trash — you can still restore them."
                : "Items are deleted permanently. This cannot be undone."))
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Theme.byteString(lens.mode == .map ? lens.totalMappedBytes : lens.largeFiles.map(\.size).reduce(0, +)))
                    .font(.system(size: 28, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text(localizer.tr(lens.mode == .map
                    ? "in \(lens.rootKind == .home ? "your home folder" : "Macintosh HD")"
                    : "in \(lens.largeFiles.count) files of 100 MB or more"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Picker("", selection: $lens.mode) {
                Label(localizer.tr("Map"), systemImage: "circle.circle").tag(SpaceLensEngine.Mode.map)
                Label(localizer.tr("Large Files (\(lens.largeFiles.count))"), systemImage: "doc.fill").tag(SpaceLensEngine.Mode.largeFiles)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 250)
            Picker("", selection: Binding(get: { lens.rootKind }, set: { lens.setRoot($0) })) {
                Text(localizer.tr("Home")).tag(SpaceLensRootKind.home)
                Text(localizer.tr("Macintosh HD")).tag(SpaceLensRootKind.volume)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 190)
            Button {
                lens.startOver()
            } label: {
                Label(localizer.tr("Start Over"), systemImage: "arrow.counterclockwise")
            }
            .controlSize(.large)
            .help(localizer.tr("Start over — back to the Space Lens start page"))
            Button {
                showConfirm = true
            } label: {
                Text(localizer.tr(lens.selectedCount == 0 ? "Remove" : "Remove \(lens.selectedCount) (\(Theme.byteString(lens.selectedBytes)))"))
                    .padding(.horizontal, 6)
            }
            .controlSize(.large)
            .buttonStyle(.glow)
            .disabled(lens.selectedCount == 0)
        }
        .padding(.horizontal, 28)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    // MARK: Map

    private var mapBody: some View {
        VStack(spacing: 0) {
            breadcrumb
            HStack(alignment: .top, spacing: 0) {
                if let current = lens.currentNode {
                    LensSunburst(node: current, canGoUp: lens.path.count > 1, onOpen: { lens.open($0) }, onUp: { lens.goUp() })
                        .id(current.id)
                        .frame(width: 400, height: 400)
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
                ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(lens.visibleChildren) { node in
                            LensRow(
                                node: node,
                                maxBytes: lens.maxSiblingBytes,
                                isSelected: lens.selection.contains(node.id),
                                onToggle: { lens.toggle(node) },
                                onOpen: { lens.open(node) }
                            )
                            .id(node.id)
                            .accessibilityRotorEntry(id: node.id, in: rotorSpace)
                        }
                        if let current = lens.currentNode, current.looseFileCount > 0 {
                            looseRow(current)
                        }
                        if lens.visibleChildren.isEmpty {
                            Text(localizer.tr("Nothing inside this folder was mapped."))
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.top, 40)
                        }
                    }
                    .padding(.trailing, 20)
                    .padding(.vertical, 10)
                }
                // VoiceOver rotors: jump straight to sub-folders or to what is already
                // selected, largest first, without swiping through every row.
                .accessibilityRotor(Text(verbatim: localizer.tr("Folders"))) {
                    ForEach(lens.visibleChildren.filter(\.isFolder)) { node in
                        AccessibilityRotorEntry(Text(verbatim: "\(node.name), \(Theme.byteString(node.size))"), id: node.id, in: rotorSpace) {
                            proxy.scrollTo(node.id)
                        }
                    }
                }
                .accessibilityRotor(Text(verbatim: localizer.tr("Selected"))) {
                    ForEach(lens.visibleChildren.filter { lens.selection.contains($0.id) }) { node in
                        AccessibilityRotorEntry(Text(verbatim: "\(node.name), \(Theme.byteString(node.size))"), id: node.id, in: rotorSpace) {
                            proxy.scrollTo(node.id)
                        }
                    }
                }
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.85), value: lens.currentNode?.id)
            .background {
                // Keyboard-only traversal: ⌘↑ goes to the enclosing folder, as in Finder.
                Button(localizer.tr("Enclosing Folder")) { lens.goUp() }
                    .keyboardShortcut(.upArrow, modifiers: .command)
                    .disabled(lens.path.count <= 1)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
    }

    private func looseRow(_ node: SpaceLensNode) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 14))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 60)
            Text(localizer.tr("+ \(node.looseFileCount.formatted()) smaller files"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(Theme.byteString(node.looseFileBytes))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
                .frame(width: 90, alignment: .trailing)
            Color.clear.frame(width: 11)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
    }

    private var breadcrumb: some View {
        HStack(spacing: 6) {
            ForEach(Array(lens.path.enumerated()), id: \.element.id) { index, node in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
                Button {
                    lens.open(node)
                } label: {
                    HStack(spacing: 4) {
                        if index == 0 {
                            Image(systemName: lens.rootKind == .home ? "house.fill" : "internaldrive.fill")
                                .font(.system(size: 11))
                        }
                        Text(node.name)
                            .font(.system(size: 12, weight: index == lens.path.count - 1 ? .semibold : .regular))
                            .lineLimit(1)
                        Text(Theme.byteString(node.size))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(index == lens.path.count - 1 ? Color.white : Theme.textSecondary)
            }
            Spacer()
            if lens.selectedCount > 0 {
                Button(localizer.tr("Clear Selection")) { lens.clearSelection() }
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 8)
        .glassBar()
    }

    // MARK: Large files

    private var largeFilesBody: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                let top = max(lens.largeFiles.first?.size ?? 1, 1)
                ForEach(lens.largeFiles) { file in
                    LargeFileRow(
                        file: file,
                        root: lens.path.first?.url,
                        maxBytes: top,
                        isSelected: lens.selection.contains(file.id),
                        onToggle: { lens.toggle(file) }
                    )
                }
                if lens.largeFiles.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 38))
                            .foregroundStyle(Theme.accent)
                        Text(localizer.tr("No files of 100 MB or more here"))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.top, 60)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 10)
        }
    }

    private var footer: some View {
        HStack {
            Toggle(localizer.tr("Move to Trash (safe removal)"), isOn: $lens.moveToTrash)
                .font(.caption)
                .toggleStyle(.glassCheck)
            Spacer()
            Text(localizer.tr(lens.mode == .map
                ? "Click a slice or a folder to go inside · click the centre to go back"
                : "\(lens.selectedCount) selected · \(Theme.byteString(lens.selectedBytes))"))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
        .glassBar()
    }
}

// MARK: - Ring map

/// Two rings: the open folder's contents, and one layer below them. Hover a
/// slice to see its name and size in the centre; click to go inside.
private struct LensSunburst: View {
    let node: SpaceLensNode
    let canGoUp: Bool
    let onOpen: (SpaceLensNode) -> Void
    let onUp: () -> Void
    private let precomputedSlices: [Slice]

    @State private var hovered: Int?
    @State private var hoverCenter = false
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var localizer = AppLocalizer.shared

    init(node: SpaceLensNode, canGoUp: Bool, onOpen: @escaping (SpaceLensNode) -> Void, onUp: @escaping () -> Void) {
        self.node = node
        self.canGoUp = canGoUp
        self.onOpen = onOpen
        self.onUp = onUp
        self.precomputedSlices = Self.buildSlices(for: node)
    }

    struct Slice {
        let node: SpaceLensNode?
        let label: String
        let bytes: Int64
        let start: Double // 0…1 of the full turn
        let end: Double
        let ring: Int
        let color: Color
    }

    private static let palette: [Color] = [
        Color(red: 0.36, green: 0.62, blue: 1.0), Color(red: 0.66, green: 0.42, blue: 1.0),
        Color(red: 1.0, green: 0.42, blue: 0.66), Color(red: 1.0, green: 0.62, blue: 0.30),
        Color(red: 0.30, green: 0.88, blue: 0.70), Color(red: 0.30, green: 0.85, blue: 1.0),
        Color(red: 1.0, green: 0.82, blue: 0.32), Color(red: 0.88, green: 0.45, blue: 1.0),
        Color(red: 0.45, green: 0.95, blue: 0.45), Color(red: 1.0, green: 0.50, blue: 0.42),
    ]

    private static func buildSlices(for node: SpaceLensNode) -> [Slice] {
        let total = Double(max(node.size, 1))
        var result: [Slice] = []
        var cursor = 0.0
        var colorIndex = 0
        var ring0Count = 0
        var otherBytes: Int64 = node.looseFileBytes
        for child in node.children {
            let share = Double(child.size) / total
            guard share >= 0.004, ring0Count < 16 else {
                otherBytes += child.size
                continue
            }
            ring0Count += 1
            let color = Self.palette[colorIndex % Self.palette.count]
            colorIndex += 1
            let start = cursor, end = cursor + share
            result.append(Slice(node: child, label: child.name, bytes: child.size, start: start, end: end, ring: 0, color: color))
            if child.isFolder, child.size > 0 {
                var inner = start
                for grandchild in child.children {
                    let part = share * Double(grandchild.size) / Double(child.size)
                    if part >= 0.003 {
                        result.append(Slice(node: grandchild, label: grandchild.name, bytes: grandchild.size, start: inner, end: inner + part, ring: 1, color: color))
                    }
                    inner += part
                }
            }
            cursor = end
        }
        if otherBytes > 0, cursor < 0.999 {
            result.append(Slice(node: nil, label: "Smaller items", bytes: otherBytes, start: cursor, end: 1, ring: 0, color: Color.white.opacity(0.25)))
        }
        return result
    }

    var body: some View {
        let slices = precomputedSlices
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radii = Radii(side: side)
            ZStack {
                Canvas { context, _ in
                    for (index, slice) in slices.enumerated() {
                        let isHovered = hovered == index
                        let (inner, outer) = slice.ring == 0 ? (radii.r0, radii.r1) : (radii.r1 + 3, radii.r2)
                        let grow: CGFloat = isHovered ? 6 : 0
                        let path = arc(center: c, inner: inner, outer: outer + grow,
                                       start: slice.start, end: slice.end)
                        let base = slice.ring == 0 ? slice.color : slice.color.opacity(0.55)
                        context.fill(path, with: .linearGradient(
                            Gradient(colors: [base, base.opacity(slice.ring == 0 ? 0.75 : 0.4)]),
                            startPoint: CGPoint(x: c.x, y: c.y - outer), endPoint: CGPoint(x: c.x, y: c.y + outer)))
                        if isHovered {
                            context.fill(path, with: .color(.white.opacity(0.25)))
                        }
                        context.stroke(path, with: .color(Color.black.opacity(0.35)), lineWidth: 1.2)
                    }
                }
                .shadow(color: Color(red: 0.5, green: 0.45, blue: 1.0).opacity(0.35), radius: 18)
                .scaleEffect(appeared ? 1 : 0.6)
                .rotationEffect(.degrees(appeared ? 0 : -40))
                .opacity(appeared ? 1 : 0)

                centerDisc(slices: slices, radius: radii.r0 - 8)
                    .position(c)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    let hit = hitTest(point, center: c, radii: radii, slices: slices)
                    hoverCenter = hit == nil && hypot(point.x - c.x, point.y - c.y) < radii.r0
                    if hovered != hit { hovered = hit }
                case .ended:
                    hovered = nil
                    hoverCenter = false
                }
            }
            .onTapGesture { point in
                if let index = hitTest(point, center: c, radii: radii, slices: slices),
                   let target = slices[index].node, target.isFolder {
                    onOpen(target)
                } else if hypot(point.x - c.x, point.y - c.y) < radii.r0, canGoUp {
                    onUp()
                }
            }
        }
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(response: 0.7, dampingFraction: 0.85)) { appeared = true }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: localizer.tr("Space Lens map")))
        .accessibilityValue(Text(verbatim: "\(node.name), \(Theme.byteString(node.size))"))
        .accessibilityHint(Text(verbatim: localizer.tr("The list beside the map has one row per item.")))
        .accessibilityAction(named: Text(verbatim: localizer.tr("Enclosing Folder"))) {
            if canGoUp { onUp() }
        }
    }

    private struct Radii {
        let r0, r1, r2: CGFloat
        init(side: CGFloat) {
            let r = side / 2 - 8
            r0 = r * 0.36
            r1 = r * 0.70
            r2 = r * 0.96
        }
    }

    private func centerDisc(slices: [Slice], radius: CGFloat) -> some View {
        let focus = hovered.map { slices[$0] }
        return ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.04)], center: .topLeading, startRadius: 0, endRadius: radius * 2))
            Circle()
                .strokeBorder(Color.white.opacity(hoverCenter && canGoUp ? 0.6 : 0.25), lineWidth: 1)
            VStack(spacing: 3) {
                if let focus {
                    Circle().fill(focus.color).frame(width: 8, height: 8)
                    Text(localizer.tr(focus.label))
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Text(Theme.byteString(focus.bytes))
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(localizer.tr("\(Int((Double(focus.bytes) / Double(max(node.size, 1)) * 100).rounded())) % of \(node.name)"))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    if canGoUp {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Text(node.name)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Text(Theme.byteString(node.size))
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(localizer.tr(canGoUp ? "click to go back" : "hover a slice"))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(14)
            .frame(width: radius * 2, height: radius * 2)
        }
        .frame(width: radius * 2, height: radius * 2)
        .allowsHitTesting(false)
    }

    private func arc(center: CGPoint, inner: CGFloat, outer: CGFloat, start: Double, end: Double) -> Path {
        let a0 = Angle.degrees(start * 360 - 90), a1 = Angle.degrees(end * 360 - 90)
        let gap = Angle.degrees(end - start > 0.01 ? 0.4 : 0)
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: a0 + gap, endAngle: a1 - gap, clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: a1 - gap, endAngle: a0 + gap, clockwise: true)
        path.closeSubpath()
        return path
    }

    private func hitTest(_ point: CGPoint, center: CGPoint, radii: Radii, slices: [Slice]) -> Int? {
        let dx = point.x - center.x, dy = point.y - center.y
        let distance = hypot(dx, dy)
        let ring: Int
        if distance >= radii.r0 && distance <= radii.r1 { ring = 0 }
        else if distance > radii.r1 && distance <= radii.r2 + 6 { ring = 1 }
        else { return nil }
        var turn = (atan2(dy, dx) * 180 / .pi + 90) / 360
        if turn < 0 { turn += 1 }
        return slices.firstIndex { $0.ring == ring && turn >= $0.start && turn < $0.end }
    }
}

// MARK: - Large file row

private struct LargeFileRow: View {
    let file: SpaceLensNode
    let root: URL?
    let maxBytes: Int64
    let isSelected: Bool
    let onToggle: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            GlassCheck(isOn: isSelected, size: 20)
            Image(nsImage: FileIcon.image(forPath: file.url.path))
                .resizable()
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(file.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    Text(location)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let modified = file.modified {
                        Text("· \(modified.formatted(.relative(presentation: .named)))")
                            .fixedSize()
                    }
                }
                .font(.system(size: 10))
                .foregroundStyle(Theme.textSecondary)
                GeometryReader { geo in
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.glowBlue, Theme.glowPurple, Theme.glowPink], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, geo.size.width * CGFloat(Double(file.size) / Double(maxBytes))), height: 4)
                }
                .frame(height: 4)
            }
            Spacer(minLength: 12)
            Text(Theme.byteString(file.size))
                .font(.system(size: 14, weight: .bold))
                .monospacedDigit()
                .frame(width: 90, alignment: .trailing)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            } label: {
                Image(systemName: "magnifyingglass.circle.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
            .help("Show in Finder")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(HoverHighlight(active: hover, cornerRadius: 10))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibleRow(selected: isSelected) { onToggle() }
        .opacity(isSelected ? 1 : 0.92)
    }

    private var location: String {
        let folder = file.url.deletingLastPathComponent().path
        let home = DemoMode.homePath
        return folder.hasPrefix(home) ? "~" + folder.dropFirst(home.count) : folder
    }
}
