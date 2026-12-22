import AppKit
import CleaningCore
import SwiftUI
import ScanningCore
import SpaceLensScanning
import ToolkitScanning
import UniformTypeIdentifiers
import UninstallerScanning

/// Demo mode fills every section with made-up results, for screenshots and
/// demos that must not show anyone's real Mac:
///
///     ClearMyMac.app/Contents/MacOS/ClearMyMac --demo --demo-section=spaceLens
///
/// (or `CLEARMYMAC_DEMO=1`). Nothing is read from the disk: a scan loads the
/// fixtures in `DemoData`, and every clean, remove, uninstall, quit and
/// free-up action does nothing, so demo mode can never touch real files.
enum DemoMode {
    static let isEnabled: Bool = {
        ProcessInfo.processInfo.arguments.contains("--demo")
            || ProcessInfo.processInfo.environment["CLEARMYMAC_DEMO"] == "1"
    }()

    /// `--demo-section=<name>`: a `Section` case name (smartCare, spaceLens, …)
    /// or `menuBar` to open the menu bar panel.
    private static let sectionArgument: String? = {
        guard isEnabled else { return nil }
        let prefix = "--demo-section="
        return ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }
    }()

    static var initialSection: Section? {
        guard let name = sectionArgument else { return nil }
        return Section.allCases.first { "\($0)" == name }
    }

    static var opensMenuBarPanel: Bool { sectionArgument == "menuBar" }

    /// `--demo-snapshot=<path.png>`: renders the active demo window to a 1600×1071 PNG
    /// (with rounded macOS frame & drop shadow) after animations settle, then exits.
    static let snapshotPath: String? = {
        guard isEnabled else { return nil }
        let prefix = "--demo-snapshot="
        return ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }
    }()

    /// The made-up user's home folder; no real paths appear in demo mode.
    static let home = URL(fileURLWithPath: "/Users/jane", isDirectory: true)
    static let windowSize = NSSize(width: 1280, height: 820)

    /// Home folder used to shorten paths to `~/…` in lists.
    static var homePath: String { isEnabled ? home.path : NSHomeDirectory() }

    static var computerName: String {
        isEnabled ? "MacBook Pro" : Host.current().localizedName ?? "This Mac"
    }

    /// Gives the main window its fixed demo size and, for `menuBar`, shows
    /// the menu bar panel.
    @MainActor
    static func arrangeWindows(menuBarPanel: some View) {
        guard isEnabled else { return }
        NSApp.activate()
        if opensMenuBarPanel {
            showMenuBarPanel(menuBarPanel)
            if let outPath = snapshotPath, let panel = panelWindow {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.2))
                    panel.orderFrontRegardless()
                    writePanelSnapshot(window: panel, to: outPath)
                    NSApp.terminate(nil)
                }
            }
            return
        }
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            window.setContentSize(windowSize)
            window.center()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            if let outPath = snapshotPath {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2.4))
                    NSApp.activate(ignoringOtherApps: true)
                    window.makeKeyAndOrderFront(nil)
                    writeWindowSnapshot(window: window, to: outPath)
                    NSApp.terminate(nil)
                }
            }
        }
    }

    @MainActor
    private static func writeWindowSnapshot(window: NSWindow, to outputPath: String) {
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let captured = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: captured)
        let windowImage = NSImage(size: view.bounds.size)
        windowImage.addRepresentation(captured)

        let canvasW = 1600, canvasH = 1071
        let winRect = NSRect(x: 65, y: 85, width: 1470, height: 942)
        let cornerRadius: CGFloat = 15

        guard let outRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: canvasW,
            pixelsHigh: canvasH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let ctx = NSGraphicsContext(bitmapImageRep: outRep) else { return }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high

        let rounded = NSBezierPath(roundedRect: winRect, xRadius: cornerRadius, yRadius: cornerRadius)

        // 1. macOS ambient + directional drop shadow
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -20)
        shadow.shadowBlurRadius = 46
        shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.52)
        shadow.set()
        NSColor(calibratedRed: 0.04, green: 0.04, blue: 0.09, alpha: 1).setFill()
        rounded.fill()
        NSGraphicsContext.restoreGraphicsState()

        // 2. Clipped window content
        NSGraphicsContext.saveGraphicsState()
        rounded.addClip()
        windowImage.draw(in: winRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        // 3. Subtle window rim matching macOS dark-mode glass border
        NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
        rounded.lineWidth = 1.0
        rounded.stroke()

        NSGraphicsContext.restoreGraphicsState()

        if let png = outRep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: outputPath))
        }
    }

    @MainActor
    private static func writePanelSnapshot(window: NSWindow, to outputPath: String) {
        guard let view = window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let captured = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: captured)
        let panelImage = NSImage(size: view.bounds.size)
        panelImage.addRepresentation(captured)

        let canvasW = 640, canvasH = 840
        let scale = min(CGFloat(canvasW - 96) / max(view.bounds.width, 1), CGFloat(canvasH - 96) / max(view.bounds.height, 1))
        let drawW = (view.bounds.width * scale).rounded()
        let drawH = (view.bounds.height * scale).rounded()
        let winRect = NSRect(
            x: ((CGFloat(canvasW) - drawW) / 2).rounded(),
            y: ((CGFloat(canvasH) - drawH) / 2 + 10).rounded(),
            width: drawW,
            height: drawH
        )
        let cornerRadius: CGFloat = 14 * (scale / 1.45)

        guard let outRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: canvasW,
            pixelsHigh: canvasH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let ctx = NSGraphicsContext(bitmapImageRep: outRep) else { return }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high

        let rounded = NSBezierPath(roundedRect: winRect, xRadius: cornerRadius, yRadius: cornerRadius)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -14)
        shadow.shadowBlurRadius = 32
        shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.5)
        shadow.set()
        NSColor(calibratedRed: 0.043, green: 0.047, blue: 0.067, alpha: 1).setFill()
        rounded.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        rounded.addClip()
        panelImage.draw(in: winRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
        rounded.lineWidth = 1.0
        rounded.stroke()

        NSGraphicsContext.restoreGraphicsState()

        if let png = outRep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: outputPath))
        }
    }

    @MainActor private static var panelWindow: NSPanel?

    /// The status item can't be clicked from code, so the panel's view gets a
    /// floating window of its own, shaped like the one under the menu bar icon.
    @MainActor
    private static func showMenuBarPanel(_ panel: some View) {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let hosting = NSHostingView(rootView: panel
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 1)))
        let size = hosting.fittingSize
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .popUpMenu
        window.contentView = hosting
        if let screen = NSScreen.main?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: screen.maxX - size.width - 120, y: screen.maxY - size.height - 6))
        }
        window.orderFrontRegardless()
        panelWindow = window
    }
}

/// Icons for files in lists. Caches downsampled 64×64 thumbnails on real Macs
/// and avoids synchronous per-file disk/LaunchServices I/O on scroll & hover.
@MainActor
enum FileIcon {
    private static var demoCache: [String: NSImage] = [:]
    private static var realPathCache: [String: NSImage] = [:]
    private static var extCache: [String: NSImage] = [:]
    private static var cachedFolderIcon: NSImage?
    private static var cachedExecIcon: NSImage?

    private static let bundleExtensions: Set<String> = [
        "app", "bundle", "prefpane", "framework", "plugin",
        "photoslibrary", "xcodeproj", "xcworkspace", "playground", "qlgenerator", "saver"
    ]

    private static let topLevelSpecialFolders: Set<String> = [
        "Applications", "Desktop", "Documents", "Downloads",
        "Library", "Movies", "Music", "Pictures", "Public", "Sites", "Developer", ".Trash"
    ]

    static func image(forPath path: String) -> NSImage {
        if DemoMode.isEnabled {
            if let cached = demoCache[path] { return cached }
            let image = demoIcon(path)
            demoCache[path] = image
            return image
        }
        if let cached = realPathCache[path] { return cached }

        let resolved = resolveRealIcon(forPath: path)
        if realPathCache.count > 1600 {
            realPathCache.removeAll(keepingCapacity: true)
        }
        realPathCache[path] = resolved
        return resolved
    }

    private static func resolveRealIcon(forPath path: String) -> NSImage {
        // 1. Anything inside or pointing to an .app bundle uses the .app bundle's own icon (cached once).
        if let appRange = path.range(of: ".app") {
            let afterApp = appRange.upperBound
            if afterApp == path.endIndex || path[afterApp] == "/" {
                let appPath = String(path[..<afterApp])
                if let cached = realPathCache[appPath] { return cached }
                let icon = downsample(NSWorkspace.shared.icon(forFile: appPath))
                realPathCache[appPath] = icon
                return icon
            }
        }

        let nsPath = path as NSString
        let last = nsPath.lastPathComponent
        let ext = nsPath.pathExtension.lowercased()

        // 2. Package/bundle directories (.photoslibrary, .prefPane, etc.)
        if !ext.isEmpty && bundleExtensions.contains(ext) {
            return downsample(NSWorkspace.shared.icon(forFile: path))
        }

        // 3. System unix executables (/System/..., /usr/...)
        if ext.isEmpty && (path.hasPrefix("/System/") || path.hasPrefix("/usr/") || path.contains("/Contents/MacOS/")) {
            if let cachedExecIcon { return cachedExecIcon }
            let icon = downsample(NSWorkspace.shared.icon(for: .unixExecutable))
            cachedExecIcon = icon
            return icon
        }

        // 4. Regular files with standard extensions (avoid reverse-DNS folder names like "com.spotify.client")
        let dotCount = last.reduce(into: 0) { if $1 == "." { $0 += 1 } }
        if !ext.isEmpty && dotCount == 1, let utType = UTType(filenameExtension: ext), !utType.isDynamic {
            if let cached = extCache[ext] { return cached }
            let icon = downsample(NSWorkspace.shared.icon(for: utType))
            extCache[ext] = icon
            return icon
        }
        if ["plist", "sfl2", "sfl3", "sfl4", "sqlite", "jsonl", "log", "dmg", "pkg", "xip", "zip", "gz", "tar", "iso", "mov", "mp4", "png", "jpg", "jpeg", "pdf", "binarycookies"].contains(ext) {
            if let cached = extCache[ext] { return cached }
            let utType = UTType(filenameExtension: ext) ?? .data
            let icon = downsample(NSWorkspace.shared.icon(for: utType))
            extCache[ext] = icon
            return icon
        }

        // 5. Special home/root folders with custom macOS badges (Downloads, Desktop, Applications, etc.)
        if topLevelSpecialFolders.contains(last) {
            return downsample(NSWorkspace.shared.icon(forFile: path))
        }

        // 6. All other cache/library/worktree subfolders share the standard folder glyph (zero disk I/O!)
        if let cachedFolderIcon { return cachedFolderIcon }
        let folder = downsample(NSWorkspace.shared.icon(for: .folder))
        cachedFolderIcon = folder
        return folder
    }

    /// Rasterizes multi-megabyte .icns representations once into a 96×96 px (@2x 48×48 pt) bitmap
    /// so the heavy source NSImage is immediately released and scrolling never decodes .icns on the main thread.
    private static func downsample(_ source: NSImage, pointSize: CGFloat = 48) -> NSImage {
        let px = Int(pointSize * 2)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: px,
            pixelsHigh: px,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            return source
        }
        rep.size = NSSize(width: pointSize, height: pointSize)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        source.draw(in: NSRect(x: 0, y: 0, width: pointSize, height: pointSize), from: .zero, operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        let out = NSImage(size: NSSize(width: pointSize, height: pointSize))
        out.addRepresentation(rep)
        return out
    }

    private static func demoIcon(_ path: String) -> NSImage {
        if let app = path.split(separator: "/").first(where: { $0.hasSuffix(".app") }) {
            return appTile(String(app.dropLast(4)))
        }
        let ext = (path as NSString).pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext), !type.isDynamic {
            return NSWorkspace.shared.icon(for: type)
        }
        // "Design System.fig" is a file of an unknown type; "com.spotify.client" is a folder.
        if !ext.isEmpty, (path as NSString).lastPathComponent.filter({ $0 == "." }).count < 2 {
            return NSWorkspace.shared.icon(for: .data)
        }
        if path.hasPrefix("/System/") || path.hasPrefix("/usr/") {
            return NSWorkspace.shared.icon(for: .unixExecutable)
        }
        if ["/Preferences/", "/Cookies/", "/com.apple.sharedfilelist/"].contains(where: path.contains) {
            return NSWorkspace.shared.icon(for: .data)
        }
        return NSWorkspace.shared.icon(for: .folder)
    }

    /// Tile hues close to each demo app's own colours; others get one from their name.
    private static let tileHues: [String: CGFloat] = [
        "Xcode": 0.58, "Docker": 0.55, "GarageBand": 0.07, "Microsoft Word": 0.62, "Google Chrome": 0.36,
        "Notion": 0.72, "Visual Studio Code": 0.56, "Figma": 0.78, "Postman": 0.04, "Slack": 0.85,
        "1Password": 0.6, "Spotify": 0.38, "zoom.us": 0.6, "VLC": 0.08, "Keka": 0.11,
        "Rectangle": 0.68, "Safari": 0.53,
    ]

    /// A rounded tile with the app's initial.
    private static func appTile(_ name: String) -> NSImage {
        let seed = name.unicodeScalars.reduce(UInt32(7)) { $0 &* 31 &+ $1.value }
        let hue = tileHues[name] ?? CGFloat(seed % 360) / 360
        let initial = String(name.prefix(1)).uppercased()
        return NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            let tile = NSBezierPath(roundedRect: rect.insetBy(dx: 5, dy: 5), xRadius: 13, yRadius: 13)
            NSGradient(
                starting: NSColor(hue: hue, saturation: 0.55, brightness: 0.98, alpha: 1),
                ending: NSColor(hue: hue, saturation: 0.8, brightness: 0.68, alpha: 1)
            )?.draw(in: tile, angle: -90)
            let text = NSAttributedString(string: initial, attributes: [
                .font: NSFont.systemFont(ofSize: 30, weight: .bold),
                .foregroundColor: NSColor.white,
            ])
            let size = text.size()
            text.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            return true
        }
    }
}

// MARK: - Fixtures

/// Made-up results for every section. Paths live under a fictional user, "jane".
@MainActor
enum DemoData {
    private static let KB: Int64 = 1_000
    private static let MB: Int64 = 1_000_000
    private static let GB: Int64 = 1_000_000_000

    private static func gb(_ value: Double) -> Int64 { Int64(value * Double(GB)) }
    private static func daysAgo(_ days: Double) -> Date { Date().addingTimeInterval(-days * 86_400) }
    private static func url(_ path: String) -> URL {
        path.hasPrefix("~/") ? DemoMode.home.appendingPathComponent(String(path.dropFirst(2))) : URL(fileURLWithPath: path)
    }

    // MARK: Smart Care

    static var junk: [ScannedItem] {
        func item(_ root: String, _ name: String, _ category: JunkCategory, _ bytes: Int64, selected: Bool = true) -> ScannedItem {
            let rootURL = url(root)
            return ScannedItem(
                path: rootURL.appendingPathComponent(name),
                name: name,
                detail: rootURL.path,
                category: category,
                bytes: bytes,
                isSelected: selected && category != .trashBins
            )
        }
        return [
            item("~/Library/Caches", "com.spotify.client", .systemJunk, gb(1.42)),
            item("~/Library/Caches", "Google", .systemJunk, 964 * MB),
            item("~/Library/Caches", "Homebrew", .systemJunk, 881 * MB),
            item("~/Library/Caches", "com.tinyspeck.slackmacgap", .systemJunk, 538 * MB),
            item("~/Library/Caches", "com.apple.Safari", .systemJunk, 412 * MB, selected: false),
            item("~/Library/Caches", "Yarn", .systemJunk, 362 * MB),
            item("~/Library/Caches", "pip", .systemJunk, 214 * MB),
            item("~/Library/Caches", "com.apple.QuickLook.thumbnailcache", .systemJunk, 93 * MB, selected: false),
            item("~/Library/Logs", "Docker Desktop", .systemJunk, 126 * MB),
            item("~/Library/Logs", "DiagnosticReports", .systemJunk, 84 * MB),
            item("/Library/Logs", "DiagnosticReports", .systemJunk, 57 * MB),
            item("~/.Trash", "Old Installer.dmg", .trashBins, gb(1.02)),
            item("~/.Trash", "Screen Recording.mov", .trashBins, 240 * MB),
            item("~/Library/Developer/Xcode", "DerivedData", .devJunk, gb(2.36)),
            item("~/Library/Developer/Xcode", "iOS DeviceSupport", .devJunk, gb(1.12)),
            item("~/Library/Developer/CoreSimulator", "Caches", .devJunk, 684 * MB),
            item("~/.npm", "_cacache", .devJunk, 618 * MB),
            item("~/Library/Developer/Xcode", "Archives", .devJunk, 458 * MB),
            item("~/Library/Application Support/Adobe/Common", "Media Cache Files", .creativeAndMessaging, gb(1.84)),
            item("~/Library/Application Support/discord", "Cache", .creativeAndMessaging, 612 * MB),
            item("~/Library/Application Support/Slack", "Service Worker/CacheStorage", .creativeAndMessaging, 384 * MB),
            ScannedItem(
                path: url("~/Library/Application Support/MobileSync/Backup/00008130-001C4591"),
                name: "Device Backup · iPhone 15 Pro (iOS 17.6)",
                detail: "Last backup Aug 14, 2025 · 00008130-001C4591",
                category: .systemData,
                bytes: gb(9.64),
                isSelected: false
            ),
            item("~/Library/Containers/com.apple.mail/Data/Library", "Mail Downloads", .systemData, 742 * MB, selected: false),
            item("~/Library/Preferences", "com.oldvendor.helper.plist", .brokenPrefs, 8 * KB),
        ].sorted { $0.bytes > $1.bytes }
    }

    // MARK: Applications

    struct DemoApp {
        let app: InstalledApplication
        let lastUsed: Date
    }

    static var apps: [DemoApp] {
        func app(_ name: String, _ bundleID: String, _ version: String, _ bytes: Int64, usedDaysAgo: Double) -> DemoApp {
            DemoApp(
                app: InstalledApplication(
                    url: URL(fileURLWithPath: "/Applications/\(name).app"), name: name, bundleID: bundleID,
                    version: version, bytes: bytes, isSystem: false, lastOpened: daysAgo(usedDaysAgo)
                ),
                lastUsed: daysAgo(usedDaysAgo)
            )
        }
        return [
            app("Xcode", "com.apple.dt.Xcode", "16.1", gb(11.8), usedDaysAgo: 0.2),
            app("Docker", "com.docker.docker", "4.36.0", gb(2.14), usedDaysAgo: 1),
            app("GarageBand", "com.apple.garageband10", "10.4.11", gb(2.06), usedDaysAgo: 214),
            app("Microsoft Word", "com.microsoft.Word", "16.91", gb(2.31), usedDaysAgo: 19),
            app("Google Chrome", "com.google.Chrome", "131.0", gb(1.38), usedDaysAgo: 0.1),
            app("Notion", "notion.id", "4.2.1", 642 * MB, usedDaysAgo: 0.5),
            app("Visual Studio Code", "com.microsoft.VSCode", "1.95.3", 618 * MB, usedDaysAgo: 0.1),
            app("Figma", "com.figma.Desktop", "124.6.5", 524 * MB, usedDaysAgo: 0.3),
            app("Postman", "com.postmanlabs.mac", "11.20.0", 512 * MB, usedDaysAgo: 12),
            app("Slack", "com.tinyspeck.slackmacgap", "4.41.105", 486 * MB, usedDaysAgo: 0.05),
            app("1Password", "com.1password.1password", "8.10.54", 412 * MB, usedDaysAgo: 0.2),
            app("Spotify", "com.spotify.client", "1.2.52", 381 * MB, usedDaysAgo: 0.1),
            app("zoom.us", "us.zoom.xos", "6.2.11", 312 * MB, usedDaysAgo: 5),
            app("VLC", "org.videolan.vlc", "3.0.21", 184 * MB, usedDaysAgo: 31),
            app("Keka", "com.aone.keka", "1.4.6", 32 * MB, usedDaysAgo: 44),
            app("Rectangle", "com.knollsoft.Rectangle", "0.84", 18 * MB, usedDaysAgo: 0.1),
        ]
    }

    /// Related files an uninstall would also remove.
    static func plan(for app: InstalledApplication) -> UninstallPlan {
        let id = app.bundleID ?? app.name
        func file(_ folder: String, _ name: String, _ bytes: Int64) -> AppFile {
            AppFile(url: url("~/Library/\(folder)/\(name)"), bytes: bytes, isBundle: false)
        }
        var groups = [
            AppFileGroup(kind: .appSupport, items: [file("Application Support", app.name, app.bytes / 7)]),
            AppFileGroup(kind: .caches, items: [file("Caches", id, app.bytes / 13)]),
            AppFileGroup(kind: .preferences, items: [file("Preferences", "\(id).plist", 46 * KB)]),
            AppFileGroup(kind: .savedState, items: [file("Saved Application State", "\(id).savedState", 212 * KB)]),
        ]
        if id == "com.microsoft.VSCode" {
            // Curated footprint demo: settings & extensions are listed but left unselected.
            groups.append(AppFileGroup(kind: .userData, items: [
                file("Application Support/Code", "User", 184 * MB),
                AppFile(url: url("~/.vscode"), bytes: gb(1.08), isBundle: false),
            ]))
        }
        return UninstallPlan(app: app, groups: groups)
    }

    static var leftovers: [Leftover] {
        func leftover(_ path: String, _ bundleID: String, _ name: String, _ bytes: Int64) -> Leftover {
            Leftover(url: url(path), bundleID: bundleID, name: name, bytes: bytes)
        }
        return [
            leftover("~/Library/Application Support/discord", "com.hnc.Discord", "Discord", gb(1.21)),
            leftover("~/Library/Caches/com.hnc.Discord", "com.hnc.Discord", "Discord", 286 * MB),
            leftover("~/Library/Containers/com.evernote.Evernote", "com.evernote.Evernote", "Evernote", 418 * MB),
            leftover("~/Library/Application Support/Microsoft/Teams", "com.microsoft.teams2", "Microsoft Teams", 342 * MB),
            leftover("~/Library/Preferences/com.skype.skype.plist", "com.skype.skype", "Skype", 14 * KB),
            leftover("~/Library/Application Support/Skype", "com.skype.skype", "Skype", 96 * MB),
        ]
    }

    static var installers: [UninstallerEngine.InstallerFile] {
        [UninstallerEngine.InstallerFile(url: url("~/Downloads/Docker.dmg"), bytes: gb(1.62), modified: daysAgo(9))]
    }

    // MARK: Performance

    static var startupItems: [StartupItem] {
        func item(
            _ path: String,
            _ type: LaunchItemType,
            program: String? = nil,
            bundleID: String? = nil,
            bytes: Int64 = 2 * KB,
            apple: Bool = false,
            orphaned: Bool = false,
            unsigned: Bool = false
        ) -> StartupItem {
            let itemURL = url(path)
            return StartupItem(
                url: itemURL,
                name: itemURL.deletingPathExtension().lastPathComponent,
                type: type,
                bytes: bytes,
                program: program,
                bundleID: bundleID,
                isDisabled: false,
                isApple: apple,
                isOrphaned: orphaned,
                isUnsigned: unsigned
            )
        }
        return [
            item("~/Library/LaunchAgents/com.legacyapp.updater.plist", .launchAgent,
                 program: "/Applications/LegacyConverter.app/Contents/MacOS/Updater", orphaned: true),
            item("~/Library/LaunchAgents/com.spotify.webhelper.plist", .launchAgent,
                 program: "/Applications/Spotify.app/Contents/Resources/SpotifyWebHelper", bundleID: "com.spotify.client"),
            item("~/Library/LaunchAgents/com.google.keystone.agent.plist", .launchAgent,
                 program: "~/Library/Google/GoogleSoftwareUpdate/GoogleSoftwareUpdate.bundle"),
            item("~/Library/LaunchAgents/com.dropbox.DropboxMacUpdate.agent.plist", .launchAgent),
            item("/Library/LaunchAgents/us.zoom.updater.plist", .launchAgent, bundleID: "us.zoom.xos"),
            item("/Library/LaunchAgents/us.zoom.updater.login.check.plist", .launchAgent, bundleID: "us.zoom.xos"),
            item("/Library/LaunchAgents/com.adobe.ccxprocess.plist", .launchAgent),
            item("/Library/LaunchAgents/com.microsoft.update.agent.plist", .launchAgent),
            item("/Library/LaunchDaemons/com.docker.helper.plist", .launchDaemon, bundleID: "com.docker.docker"),
            item("/Library/LaunchDaemons/com.docker.vmnetd.plist", .launchDaemon, bundleID: "com.docker.docker"),
            item("/Library/LaunchDaemons/com.adobe.acc.installer.v2.plist", .launchDaemon),
            item("/Applications/Rectangle.app", .loginItem, bundleID: "com.knollsoft.Rectangle", bytes: 18 * MB),
            item("/Applications/1Password.app", .loginItem, bundleID: "com.1password.1password", bytes: 412 * MB),
            item("/System/Library/LaunchAgents/com.apple.photoanalysisd.plist", .launchAgent, apple: true),
        ]
    }

    static var processes: [RunningProcess] {
        func process(_ pid: Int32, _ path: String, _ memory: Int64, _ cpu: Double, apple: Bool = false) -> RunningProcess {
            RunningProcess(pid: pid, path: path, name: URL(fileURLWithPath: path).lastPathComponent,
                           memoryBytes: memory, cpuPercent: cpu, totalCpuSeconds: cpu * 310, isApple: apple)
        }
        return [
            process(1844, "/Applications/Xcode.app/Contents/MacOS/Xcode", gb(3.42), 18.4),
            process(2310, "/Applications/Docker.app/Contents/MacOS/com.docker.backend", gb(2.61), 6.2),
            process(1207, "/Applications/Safari.app/Contents/MacOS/Safari", gb(1.87), 4.1),
            process(2977, "/Applications/Figma.app/Contents/MacOS/Figma", gb(1.52), 9.6),
            process(1532, "/Applications/Slack.app/Contents/MacOS/Slack", gb(1.12), 2.3),
            process(3105, "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)", 938 * MB, 3.8),
            process(1689, "/Applications/Spotify.app/Contents/MacOS/Spotify", 684 * MB, 1.2),
            process(2044, "/Applications/Notion.app/Contents/MacOS/Notion", 612 * MB, 0.8),
            process(2561, "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper (Plugin).app/Contents/MacOS/Code Helper (Plugin)", 541 * MB, 2.9),
            process(412, "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer", 476 * MB, 7.1, apple: true),
            process(2733, "/Applications/zoom.us.app/Contents/MacOS/zoom.us", 408 * MB, 0.6),
            process(377, "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Versions/A/Support/mds_stores", 212 * MB, 1.4, apple: true),
        ]
    }

    static var systemSnapshots: SystemSnapshotsScanResults {
        SystemSnapshotsScanResults(
            snapshots: [
                LocalTimeMachineSnapshot(
                    fullName: "com.apple.TimeMachine.2026-12-12-090418.local",
                    dateToken: "2026-12-12-090418",
                    displayDate: "Dec 12, 2026 at 9:04 AM"
                ),
                LocalTimeMachineSnapshot(
                    fullName: "com.apple.TimeMachine.2026-12-11-184210.local",
                    dateToken: "2026-12-11-184210",
                    displayDate: "Dec 11, 2026 at 6:42 PM"
                ),
                LocalTimeMachineSnapshot(
                    fullName: "com.apple.TimeMachine.2026-12-10-121504.local",
                    dateToken: "2026-12-10-121504",
                    displayDate: "Dec 10, 2026 at 12:15 PM"
                ),
            ],
            virtualDisks: [
                VirtualDiskFootprint(
                    title: "Docker Desktop Virtual Disk",
                    subtitle: "Linux VM sparse image · reclaim inside Docker via `docker system prune`",
                    url: url("~/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"),
                    bytes: gb(31.4)
                ),
                VirtualDiskFootprint(
                    title: "OrbStack Container & Linux Storage",
                    subtitle: "Container & Linux machine images stored under ~/.orbstack",
                    url: url("~/.orbstack/data"),
                    bytes: gb(8.2)
                ),
            ]
        )
    }

    // MARK: Protection

    static var pushPermissions: BrowserPushScanResults {
        let chromePrefs = url("~/Library/Application Support/Google/Chrome/Default/Preferences")
        let safariPlist = url("~/Library/Safari/UserNotificationPermissions.plist")
        return BrowserPushScanResults(
            permissions: [
                BrowserPushPermission(
                    browser: .chrome,
                    profileName: "Default",
                    origin: "https://virus-security-alert.xyz:443",
                    rawKey: "https://virus-security-alert.xyz:443,*",
                    storeURL: chromePrefs,
                    storeKind: .chromiumPreferences,
                    risk: .highRisk,
                    riskReason: "Scareware / captcha-trap domain keyword (virus) · High-abuse push-spam TLD (.xyz)"
                ),
                BrowserPushPermission(
                    browser: .chrome,
                    profileName: "Default",
                    origin: "https://verify-human-captcha.top:443",
                    rawKey: "https://verify-human-captcha.top:443,*",
                    storeURL: chromePrefs,
                    storeKind: .chromiumPreferences,
                    risk: .highRisk,
                    riskReason: "Scareware / captcha-trap domain keyword (captcha) · High-abuse push-spam TLD (.top)"
                ),
                BrowserPushPermission(
                    browser: .safari,
                    profileName: "Safari",
                    origin: "https://daily-prize-spin.click",
                    rawKey: "https://daily-prize-spin.click",
                    storeURL: safariPlist,
                    storeKind: .safariPlist,
                    risk: .highRisk,
                    riskReason: "Scareware / captcha-trap domain keyword (prize) · High-abuse push-spam TLD (.click)"
                ),
                BrowserPushPermission(
                    browser: .chrome,
                    profileName: "Default",
                    origin: "https://calendar.google.com:443",
                    rawKey: "https://calendar.google.com:443,*",
                    storeURL: chromePrefs,
                    storeKind: .chromiumPreferences,
                    risk: .standard,
                    riskReason: "Allowed website push notifications"
                ),
                BrowserPushPermission(
                    browser: .safari,
                    profileName: "Safari",
                    origin: "https://github.com",
                    rawKey: "https://github.com",
                    storeURL: safariPlist,
                    storeKind: .safariPlist,
                    risk: .standard,
                    riskReason: "Allowed website push notifications"
                ),
            ],
            hijackPolicies: [],
            safariNeedsAccess: false
        )
    }

    static var scrubItems: [ScrubbableMetadataItem] {
        [
            ScrubbableMetadataItem(
                url: url("~/Pictures/IMG_4821.HEIC"),
                kind: .image,
                bytes: 4_120 * KB,
                detectedTags: ["GPS Coordinates", "Device Make & Model", "Camera / Lens Serial", "Capture Timestamp"]
            ),
            ScrubbableMetadataItem(
                url: url("~/Documents/Quarterly-Proposal.pdf"),
                kind: .pdf,
                bytes: 1_840 * KB,
                detectedTags: ["Author", "Creator App", "Creation Timestamp"]
            ),
        ]
    }

    static var privacy: PrivacyTracesScanResults {
        let lists = "~/Library/Application Support/com.apple.sharedfilelist"
        func trace(_ path: String, _ bytes: Int64) -> TraceRecord {
            let traceURL = url(path)
            return TraceRecord(url: traceURL, name: traceURL.lastPathComponent, bytes: bytes)
        }
        return PrivacyTracesScanResults(groups: [
            PrivacyTraceGroup(category: .recentItems, traces: [
                trace("\(lists)/com.apple.LSSharedFileList.RecentDocuments.sfl3", 38 * KB),
                trace("\(lists)/com.apple.LSSharedFileList.RecentApplications.sfl3", 12 * KB),
                trace("\(lists)/com.apple.LSSharedFileList.RecentServers.sfl2", 4 * KB),
                trace("~/Library/Preferences/com.apple.recentitems.plist", 2 * KB),
            ]),
            PrivacyTraceGroup(category: .downloadsHistory, traces: [
                trace("~/Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2", 1_840 * KB),
            ]),
            PrivacyTraceGroup(category: .cookies, traces: [
                trace("~/Library/Cookies/Cookies.binarycookies", 2_610 * KB),
            ]),
        ])
    }

    static var extensions: BrowserExtensionsScanResults {
        func ext(_ browser: BrowserKind, _ name: String, _ version: String, _ id: String, _ bytes: Int64) -> BrowserExtension {
            let root = browser == .firefox
                ? "~/Library/Application Support/Firefox/Profiles/k3x9q2lw.default-release/extensions"
                : "~/Library/Application Support/Google/Chrome/Default/Extensions"
            return BrowserExtension(browser: browser, name: name, version: version,
                                    directory: url("\(root)/\(id)/\(version)"), bytes: bytes)
        }
        return BrowserExtensionsScanResults(extensions: [
            ext(.chrome, "Grammarly", "14.1201.0", "kbfnbcaeplbcioakkpcpgfkobkghlhen", 21 * MB),
            ext(.chrome, "React Developer Tools", "6.0.1", "fmkadmapgofadopljbjfkapdkoienihi", 8_200 * KB),
            ext(.chrome, "Google Docs Offline", "1.83.0", "ghbmnnjooekpmoecnnnilnnbdlolhkhi", 5_100 * KB),
            ext(.chrome, "uBlock Origin", "1.61.2", "cjpalhdlnbpafiamejdnhcphjbkeiagm", 3_400 * KB),
            ext(.chrome, "JSON Formatter", "0.7.1", "bcjindcccaagfpapjjmafapmmgkkhgoa", 920 * KB),
            ext(.firefox, "Dark Reader", "4.9.96", "addon@darkreader.org", 2_100 * KB),
        ], safariNeedsAccess: false)
    }

    // MARK: My Clutter

    static var clutter: ClutterScanResults {
        func file(_ path: String, _ bytes: Int64, days: Double) -> ClutterFile {
            let fileURL = url(path)
            return ClutterFile(url: fileURL, name: fileURL.lastPathComponent, bytes: bytes, modified: daysAgo(days))
        }
        let archive = file("~/Documents/Archive/Photos-2021-backup.zip", gb(4.4), days: 1_104)
        let recording = file("~/Desktop/Screen Recording 2022-03-14.mov", gb(1.2), days: 987)
        let large = [
            file("~/Movies/Product Launch – Raw Footage.mov", gb(8.6), days: 92),
            file("~/Downloads/Xcode_16.1.xip", gb(7.2), days: 34),
            archive,
            file("~/Downloads/ubuntu-24.04-desktop-arm64.iso", gb(3.1), days: 61),
            file("~/Movies/Conference Talk 2024.mp4", gb(2.2), days: 203),
            file("~/Developer/ml-experiments/datasets/taxi-trips-2023.csv", gb(1.9), days: 48),
            file("~/Music/Stems/Mixdown_Final.wav", gb(1.4), days: 161),
            recording,
        ]
        let old = [
            archive,
            recording,
            file("~/Downloads/Keynote Template Pack.zip", 862 * MB, days: 702),
            file("~/Documents/Old Projects/website-redesign.sketch", 312 * MB, days: 1_296),
            file("~/Downloads/node-v16.20.2.pkg", 74 * MB, days: 818),
            file("~/Documents/Old Projects/Brand Guidelines 2020.pdf", 48 * MB, days: 1_688),
        ]
        func group(_ hash: String, _ bytes: Int64, _ paths: [String], days: Double) -> DuplicateGroup {
            DuplicateGroup(files: paths.map { file($0, bytes, days: days) }, contentHash: hash)
        }
        let duplicates = [
            group("a41f09c2", gb(1.31), ["~/Documents/Vacation 2023.zip", "~/Downloads/Vacation 2023.zip"], days: 410),
            group("7be2d518", 418 * MB, ["~/Documents/Videos/Onboarding Video.mp4", "~/Downloads/Onboarding Video.mp4"], days: 75),
            group("c90e3f77", 182 * MB, ["~/Documents/Design/Design System.fig", "~/Desktop/Design System.fig"], days: 12),
            group("19d4ab60", 2_100 * KB, ["~/Documents/Invoice Template.pdf", "~/Downloads/Invoice Template.pdf", "~/Desktop/Invoice Template.pdf"], days: 140),
        ]
        return ClutterScanResults(largeFiles: large, oldFiles: old, duplicates: duplicates)
    }

    static var projectPurge: [PurgableProjectArtifact] {
        [
            PurgableProjectArtifact(
                projectName: "legacy-dashboard",
                projectDirectory: url("~/Developer/legacy-dashboard"),
                artifactDirectory: url("~/Developer/legacy-dashboard/node_modules"),
                kind: .nodeModules,
                bytes: gb(1.84),
                lastModified: daysAgo(74),
                ageDays: 74,
                hasUncommittedGitChanges: false
            ),
            PurgableProjectArtifact(
                projectName: "telemetry-indexer",
                projectDirectory: url("~/Developer/telemetry-indexer"),
                artifactDirectory: url("~/Developer/telemetry-indexer/target"),
                kind: .rustOrJavaTarget,
                bytes: gb(3.42),
                lastModified: daysAgo(51),
                ageDays: 51,
                hasUncommittedGitChanges: false
            ),
            PurgableProjectArtifact(
                projectName: "ml-experiments",
                projectDirectory: url("~/Developer/ml-experiments"),
                artifactDirectory: url("~/Developer/ml-experiments/.venv"),
                kind: .pythonVenv,
                bytes: gb(1.40),
                lastModified: daysAgo(38),
                ageDays: 38,
                hasUncommittedGitChanges: false
            ),
            PurgableProjectArtifact(
                projectName: "portfolio-site",
                projectDirectory: url("~/Developer/portfolio-site"),
                artifactDirectory: url("~/Developer/portfolio-site/node_modules"),
                kind: .nodeModules,
                bytes: 482 * MB,
                lastModified: daysAgo(2),
                ageDays: 2,
                hasUncommittedGitChanges: true
            ),
        ]
    }

    static var similarPhotos: [SimilarPhotoCluster] {
        [
            SimilarPhotoCluster(
                id: "burst-sunset",
                members: [
                    SimilarPhotoMember(url: url("~/Pictures/Sunset_Burst_01.HEIC"), bytes: 8_400 * KB, pixelWidth: 4032, pixelHeight: 3024, sharpnessScore: 412, dHash: 0x8F3C, isBestShot: true, takenAt: Date(timeIntervalSince1970: 1_750_000_001)),
                    SimilarPhotoMember(url: url("~/Pictures/Sunset_Burst_02.HEIC"), bytes: 8_120 * KB, pixelWidth: 4032, pixelHeight: 3024, sharpnessScore: 198, dHash: 0x8F3D, isBestShot: false, takenAt: Date(timeIntervalSince1970: 1_750_000_002)),
                    SimilarPhotoMember(url: url("~/Pictures/Sunset_Burst_03.HEIC"), bytes: 7_960 * KB, pixelWidth: 4032, pixelHeight: 3024, sharpnessScore: 154, dHash: 0x8F39, isBestShot: false, takenAt: Date(timeIntervalSince1970: 1_750_000_003)),
                ]
            ),
            SimilarPhotoCluster(
                id: "burst-stage",
                members: [
                    SimilarPhotoMember(url: url("~/Pictures/Keynote_Stage_1.JPG"), bytes: 6_200 * KB, pixelWidth: 4032, pixelHeight: 3024, sharpnessScore: 385, dHash: 0x1A44, isBestShot: true, takenAt: Date(timeIntervalSince1970: 1_750_000_004)),
                    SimilarPhotoMember(url: url("~/Pictures/Keynote_Stage_2.JPG"), bytes: 6_050 * KB, pixelWidth: 4032, pixelHeight: 3024, sharpnessScore: 204, dHash: 0x1A45, isBestShot: false, takenAt: Date(timeIntervalSince1970: 1_750_000_005)),
                ]
            ),
        ]
    }

    static var historyBatches: [CleanupHistoryBatch] {
        [
            CleanupHistoryBatch(
                timestamp: daysAgo(0.4),
                section: "Smart Care",
                strategy: "MoveToTrash",
                totalBytes: gb(3.78),
                items: [
                    CleanupHistoryEntryItem(
                        name: "DerivedData",
                        originalPath: "~/Library/Developer/Xcode/DerivedData",
                        trashedPath: "~/.Trash/DerivedData",
                        bytes: gb(2.36),
                        safetyReason: "Rebuilt automatically by Xcode on your next build; source code and project settings are untouched."
                    ),
                    CleanupHistoryEntryItem(
                        name: "com.spotify.client",
                        originalPath: "~/Library/Caches/com.spotify.client",
                        trashedPath: "~/.Trash/com.spotify.client",
                        bytes: gb(1.42),
                        safetyReason: "Temporary application cache; macOS and apps regenerate needed cache files automatically."
                    ),
                ]
            )
        ]
    }

    static var storageTrendComparison: StorageTrendComparison {
        let prev = StorageSnapshotPoint(
            timestamp: daysAgo(3),
            diskFreeBytes: 316 * GB,
            diskTotalBytes: 994_662_584_320,
            categoryBytes: [
                "Development Junk": gb(3.90),
                "System Junk": gb(5.80),
                "Creative & Messaging Caches": gb(2.10),
            ]
        )
        let curr = StorageSnapshotPoint(
            timestamp: Date(),
            diskFreeBytes: 312 * GB,
            diskTotalBytes: 994_662_584_320,
            categoryBytes: [
                "Development Junk": gb(5.24),
                "System Junk": gb(5.15),
                "Creative & Messaging Caches": gb(2.84),
            ]
        )
        return StorageTrendStore.compare(previous: prev, current: curr)
    }

    static var systemDataExplainer: SystemDataExplainerReport {
        SystemDataExplainerReport(
            buckets: [
                SystemDataBucketExplanation(
                    id: "vms",
                    title: "Container & Virtual Machine Disks",
                    symbol: "cube.transparent.fill",
                    bytes: gb(39.6),
                    plainExplanation: "Sparse Linux & VM disk images (Docker.raw, OrbStack) stored under ~/Library/Containers.",
                    recommendation: "Protected from automated deletion; prune unused images inside Docker/OrbStack.",
                    safetyAction: .reviewManually
                ),
                SystemDataBucketExplanation(
                    id: "developer",
                    title: "Xcode, Simulators & Device Symbols",
                    symbol: "hammer.fill",
                    bytes: gb(14.4),
                    plainExplanation: "DerivedData, iOS simulator runtimes, and device symbols in ~/Library/Developer.",
                    recommendation: "Safe to clean DerivedData & old DeviceSupport in Smart Care.",
                    safetyAction: .safeViaSmartCare
                ),
                SystemDataBucketExplanation(
                    id: "ios-backups",
                    title: "Local iPhone & iPad Backups",
                    symbol: "iphone.and.arrow.forward",
                    bytes: gb(9.64),
                    plainExplanation: "Full device backups created by Finder in ~/Library/Application Support/MobileSync/Backup.",
                    recommendation: "Review in Smart Care → System Data & Backups.",
                    safetyAction: .reviewManually
                ),
            ],
            knownBugs: [
                KnownStorageBugAlert(
                    id: "macos-aerial-cache",
                    title: "4K Aerial Wallpaper Video Cache Bloat",
                    bytes: gb(11.2),
                    plainExplanation: "macOS idleassetsd cached 4K live wallpaper videos inside /Library/Application Support/com.apple.idleassetsd/Customer.",
                    recommendedFix: "Switch to a static wallpaper in System Settings → Wallpaper if disk space is tight.",
                    path: URL(fileURLWithPath: "/Library/Application Support/com.apple.idleassetsd/Customer")
                )
            ],
            snapshotCount: 3
        )
    }

    // MARK: Space Lens

    private indirect enum LensItem {
        case folder(String, loose: Int64, days: Double?, [LensItem])
        case file(String, Int64, days: Double)
    }

    private static func dir(_ name: String, _ loose: Double = 0, days: Double? = nil, _ children: [LensItem] = []) -> LensItem {
        .folder(name, loose: gb(loose), days: days ?? (children.isEmpty ? 30 : nil), children)
    }

    private static func dir(_ name: String, _ children: [LensItem]) -> LensItem {
        dir(name, 0, children)
    }

    private static func file(_ name: String, _ size: Double, days: Double = 90) -> LensItem {
        .file(name, gb(size), days: days)
    }

    private static func build(_ item: LensItem, in parent: URL) -> SpaceLensNode {
        switch item {
        case let .file(name, bytes, days):
            return SpaceLensTree.make(url: parent.appendingPathComponent(name), isFolder: false,
                                      bytes: bytes, modified: daysAgo(days))
        case let .folder(name, loose, days, children):
            let folderURL = parent.appendingPathComponent(name, isDirectory: true)
            return SpaceLensTree.make(
                url: folderURL, isFolder: true, modified: days.map(daysAgo),
                children: children.map { build($0, in: folderURL) },
                looseCount: loose > 0 ? Int(max(loose / (4 * MB), 1)) : 0, looseBytes: loose
            )
        }
    }

    private static var homeTree: LensItem {
        dir("jane", 0.05, [
            dir("Library", 1.2, [
                dir("Containers", 0.4, [
                    dir("com.docker.docker", 31.4, days: 0.5),
                    dir("com.apple.mail", 3.2, days: 1),
                    dir("com.microsoft.Word", 1.1, days: 19),
                    dir("com.apple.Notes", 0.9, days: 2),
                ]),
                dir("Developer", [
                    dir("CoreSimulator", [dir("Devices", 9.8, days: 3), dir("Caches", 0.68, days: 3)]),
                    dir("Xcode", [
                        dir("DerivedData", 2.36, days: 0.2),
                        dir("iOS DeviceSupport", 1.12, days: 60),
                        dir("Archives", 0.46, days: 45),
                    ]),
                ]),
                dir("Application Support", 1.1, [
                    dir("MobileSync", 9.6, days: 128),
                    dir("Google", 5.8, days: 0.2),
                    dir("Slack", 1.9, days: 0.1),
                    dir("Code", 1.6, days: 0.3),
                    dir("Spotify", 0.7, days: 1),
                ]),
                dir("Caches", 0.6, [
                    dir("com.spotify.client", 1.42, days: 0.1),
                    dir("Google", 0.96, days: 0.1),
                    dir("Homebrew", 0.88, days: 6),
                    dir("com.tinyspeck.slackmacgap", 0.54, days: 0.2),
                    dir("com.apple.Safari", 0.41, days: 0.3),
                    dir("Yarn", 0.36, days: 14),
                ]),
                dir("Messages", 4.6, days: 0.5),
                dir("Group Containers", 3.4, days: 1),
                dir("Mail", 2.1, days: 0.3),
                dir("Logs", 0.27, days: 0.1),
            ]),
            dir("Pictures", 0.4, [
                dir("Photos Library.photoslibrary", 46.2, days: 2),
                dir("Lightroom", 3.1, days: 70),
                dir("Screenshots", 1.2, days: 0.5),
            ]),
            dir("Movies", [
                dir("Final Cut Projects", 21.8, days: 25),
                file("Product Launch – Raw Footage.mov", 8.6, days: 92),
                dir("Screen Recordings", 3.9, days: 4),
                file("Conference Talk 2024.mp4", 2.2, days: 203),
            ]),
            dir("Developer", 0.4, [
                dir("ml-experiments", [
                    dir("datasets", [dir("images", 6.2, days: 48), file("taxi-trips-2023.csv", 1.9, days: 48)]),
                    dir("checkpoints", 3.8, days: 20),
                    dir(".venv", 1.4, days: 20),
                ]),
                dir("tracker-ios", 0.3, [dir("build", 1.6, days: 10), dir("Pods", 0.9, days: 10)]),
                dir("weather-app", 0.2, [dir("node_modules", 1.1, days: 6), dir("ios", 0.6, days: 6)]),
                dir("portfolio-site", 0.05, [dir("node_modules", 0.48, days: 33), dir(".next", 0.21, days: 33)]),
            ]),
            dir("Music", [
                dir("Music", 11.6, days: 30),
                dir("Logic", 4.6, days: 140),
                dir("Stems", 0.8, [file("Mixdown_Final.wav", 1.4, days: 161)]),
            ]),
            dir("Documents", 0.8, [
                dir("Archive", 2.1, days: 800, [file("Photos-2021-backup.zip", 4.4, days: 1_104)]),
                dir("Projects", 3.6, days: 3),
                dir("Design", 2.4, days: 12),
                dir("Old Projects", 0.9, days: 1_500, [
                    file("website-redesign.sketch", 0.312, days: 1_296),
                    file("Brand Guidelines 2020.pdf", 0.048, days: 1_688),
                ]),
            ]),
            dir("Downloads", 1.4, days: 5, [
                file("Xcode_16.1.xip", 7.2, days: 34),
                file("ubuntu-24.04-desktop-arm64.iso", 3.1, days: 61),
                file("Docker.dmg", 1.62, days: 9),
                file("Keynote Template Pack.zip", 0.862, days: 702),
            ]),
            dir(".cache", 0.3, [dir("huggingface", 4.8, days: 8), dir("pip", 0.21, days: 8)]),
            dir("Desktop", 2.0, days: 1, [file("Screen Recording 2022-03-14.mov", 1.2, days: 987)]),
            dir(".npm", 2.1, days: 6),
            dir(".gradle", 1.8, days: 50),
            dir(".docker", 1.2, days: 1),
        ])
    }

    static func spaceLensTree(for kind: SpaceLensRootKind) -> SpaceLensNode {
        let home = build(homeTree, in: DemoMode.home.deletingLastPathComponent())
        guard kind == .volume else { return home }
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let users = root.appendingPathComponent("Users", isDirectory: true)
        return SpaceLensTree.make(url: root, name: "Macintosh HD", isFolder: true, children: [
            SpaceLensTree.make(url: users, isFolder: true, children: [home, build(dir("Shared", 0.6), in: users)]),
            build(dir("Applications", 41.3, days: 3), in: root),
            build(dir("Library", 12.8, days: 1), in: root),
            build(dir("private", 7.4, days: 0.1), in: root),
            build(dir("usr", 2.1, days: 40), in: root),
        ])
    }

    // MARK: Cloud Cleanup

    static var cloudProviders: [(summary: CloudProviderSummary, caches: [(URL, Int64)])] {
        func provider(_ name: String, _ path: String, local: Double, cloudOnly: Double, items: Int, dataless: Int) -> CloudProviderSummary {
            CloudProviderSummary(name: name, url: url(path), localBytes: gb(local), cloudOnlyBytes: gb(cloudOnly),
                                 itemCount: items, datalessCount: dataless)
        }
        return [
            (provider("iCloud Drive", "~/Library/Mobile Documents/com~apple~CloudDocs", local: 14.2, cloudOnly: 38.6, items: 8_420, dataless: 3_115),
             [(url("~/Library/Caches/CloudDocs"), 642 * MB)]),
            (provider("Dropbox", "~/Library/CloudStorage/Dropbox", local: 6.8, cloudOnly: 21.3, items: 4_127, dataless: 1_730),
             [(url("~/Library/CloudStorage/Dropbox/.dropbox.cache"), 418 * MB),
              (url("~/Library/Caches/com.dropbox.DropboxMac"), 306 * MB)]),
            (provider("Google Drive", "~/Library/CloudStorage/GoogleDrive", local: 2.3, cloudOnly: 9.4, items: 1_904, dataless: 860),
             [(url("~/Library/Application Support/Google/DriveFS"), 884 * MB)]),
        ]
    }

    // MARK: AI Tools

    static var aiArtifacts: [AIToolArtifact] {
        [
            // 1. Reconstructible Caches, Logs & VM Sandboxes (defaultSelected: true)
            AIToolArtifact(
                provider: .claude,
                category: .cachesAndLogs,
                title: "Claude Desktop Linux VM Sandbox",
                subtitle: "Headless Cowork VM image; recreated on demand if Cowork runs",
                url: url("~/Library/Application Support/Claude/vm_bundles"),
                bytes: gb(6.84),
                modified: daysAgo(1.2),
                cleanChildrenOnly: true
            ),
            AIToolArtifact(
                provider: .claude,
                category: .cachesAndLogs,
                title: "Claude Desktop Simulator Builds",
                subtitle: "Cached local preview & simulator bundles",
                url: url("~/Library/Application Support/Claude/simulator-builds"),
                bytes: gb(1.92),
                modified: daysAgo(3.0),
                cleanChildrenOnly: true
            ),
            AIToolArtifact(
                provider: .chatgptCodex,
                category: .cachesAndLogs,
                title: "OpenAI Codex App Cache",
                subtitle: "Desktop Codex app cache & update bundles",
                url: url("~/Library/Caches/Codex"),
                bytes: 642 * MB,
                modified: daysAgo(0.4),
                cleanChildrenOnly: true
            ),
            AIToolArtifact(
                provider: .editors,
                category: .cachesAndLogs,
                title: "Cursor CachedData & VSIX Archives",
                subtitle: "Versioned Electron V8 snapshots & downloaded extension packages",
                url: url("~/Library/Application Support/Cursor/CachedData"),
                bytes: 486 * MB,
                modified: daysAgo(0.8),
                cleanChildrenOnly: true
            ),
            AIToolArtifact(
                provider: .gemini,
                category: .cachesAndLogs,
                title: "Google Gemini macOS Cache",
                subtitle: "Official Gemini desktop app cache",
                url: url("~/Library/Caches/com.google.GeminiMacOS"),
                bytes: 238 * MB,
                modified: daysAgo(0.5),
                cleanChildrenOnly: true
            ),
            AIToolArtifact(
                provider: .grok,
                category: .cachesAndLogs,
                title: "xAI Grok Desktop & CLI Cache",
                subtitle: "~/.grok/cache (preserves auth.json & config.toml)",
                url: url("~/.grok/cache"),
                bytes: 164 * MB,
                modified: daysAgo(1.5),
                cleanChildrenOnly: true
            ),
            AIToolArtifact(
                provider: .codingAgents,
                category: .cachesAndLogs,
                title: "Aider Repo Map Cache · weather-app",
                subtitle: "Rebuilt on next aider run · ~/Sites/weather-app/.aider.tags.cache.v4",
                url: url("~/Sites/weather-app/.aider.tags.cache.v4"),
                bytes: 212 * MB,
                modified: daysAgo(4.0),
                cleanChildrenOnly: false
            ),
            AIToolArtifact(
                provider: .codingAgents,
                category: .memoriesAndHistory,
                title: "Cline Workspace Checkpoints (Code)",
                subtitle: "Shadow git repos used to restore past edits (opt-in)",
                url: url("~/Library/Application Support/Code/User/globalStorage/saoudrizwan.claude-dev/checkpoints"),
                bytes: gb(1.37),
                modified: daysAgo(2.0),
                cleanChildrenOnly: true
            ),

            // 2. Agent Git Worktrees (opt-in, dirty branch protected)
            AIToolArtifact(
                provider: .claude,
                category: .worktrees,
                title: "Claude Worktree · weather-app (feat-liquid-glass)",
                subtitle: "Clean checkout · branch claude/feat-liquid-glass · ~/Developer/weather-app/.claude/worktrees/feat-liquid-glass",
                url: url("~/Developer/weather-app/.claude/worktrees/feat-liquid-glass"),
                bytes: gb(2.34),
                modified: daysAgo(4.0),
                cleanChildrenOnly: false,
                worktree: WorktreeStatus(parentRepoName: "weather-app", branchLabel: "claude/feat-liquid-glass", hasUncommittedChanges: false)
            ),
            AIToolArtifact(
                provider: .chatgptCodex,
                category: .worktrees,
                title: "OpenAI Worktree · tracker-ios (refactor-sync)",
                subtitle: "Clean checkout · branch codex/refactor-sync · ~/.codex/worktrees/8a2c/tracker-ios",
                url: url("~/.codex/worktrees/8a2c/tracker-ios"),
                bytes: gb(1.78),
                modified: daysAgo(6.5),
                cleanChildrenOnly: false,
                worktree: WorktreeStatus(parentRepoName: "tracker-ios", branchLabel: "codex/refactor-sync", hasUncommittedChanges: false)
            ),
            AIToolArtifact(
                provider: .editors,
                category: .worktrees,
                title: "AI Editors Worktree · portfolio-site (wip-theme)",
                subtitle: "⚠️ Has uncommitted edits · branch cursor/wip-theme · ~/.cursor/worktrees/portfolio-site/wip-theme",
                url: url("~/.cursor/worktrees/portfolio-site/wip-theme"),
                bytes: 612 * MB,
                modified: daysAgo(0.2),
                cleanChildrenOnly: false,
                worktree: WorktreeStatus(parentRepoName: "portfolio-site", branchLabel: "cursor/wip-theme", hasUncommittedChanges: true)
            ),

            // 3. Opt-in Memories, Sessions & Generated Media
            AIToolArtifact(
                provider: .claude,
                category: .memoriesAndHistory,
                title: "Claude Code Transcripts · Developer/weather-app",
                subtitle: "JSONL conversation & subagent logs in ~/.claude/projects/-Users-jane-Developer-weather-app",
                url: url("~/.claude/projects/-Users-jane-Developer-weather-app"),
                bytes: gb(1.86),
                modified: daysAgo(0.3),
                cleanChildrenOnly: true,
                excludedChildNames: ["memory"]
            ),
            AIToolArtifact(
                provider: .chatgptCodex,
                category: .memoriesAndHistory,
                title: "Codex Generated Images",
                subtitle: "Local images generated during Codex sessions",
                url: url("~/.codex/generated_images"),
                bytes: gb(1.42),
                modified: daysAgo(2.1),
                cleanChildrenOnly: true
            ),
            AIToolArtifact(
                provider: .claude,
                category: .memoriesAndHistory,
                title: "Claude Auto-Memory · Developer/weather-app",
                subtitle: "Project MEMORY.md notes in ~/.claude/projects/-Users-jane-Developer-weather-app/memory",
                url: url("~/.claude/projects/-Users-jane-Developer-weather-app/memory"),
                bytes: 18 * MB,
                modified: daysAgo(1.0),
                cleanChildrenOnly: true
            ),

            // 4. Opt-in Local Model Weights
            AIToolArtifact(
                provider: .localModels,
                category: .modelWeights,
                title: "HuggingFace Hub Downloaded Models",
                subtitle: "Cached weights & datasets in ~/.cache/huggingface/hub (opt-in)",
                url: url("~/.cache/huggingface/hub"),
                bytes: gb(4.80),
                modified: daysAgo(8.0),
                cleanChildrenOnly: true
            ),
            AIToolArtifact(
                provider: .localModels,
                category: .modelWeights,
                title: "Ollama Local LLM Weights",
                subtitle: "Pulled Ollama models in ~/.ollama/models (opt-in)",
                url: url("~/.ollama/models"),
                bytes: gb(3.64),
                modified: daysAgo(11.0),
                cleanChildrenOnly: true
            ),
        ]
    }

    // MARK: Wave 3 Demo Fixtures (Opt-In App Updates, Persistence Audit, Media Squeezer)

    static var appUpdates: [AppUpdateCandidate] {
        [
            AppUpdateCandidate(
                appName: "Blender",
                bundleID: "org.blenderfoundation.blender",
                appURL: URL(fileURLWithPath: "/Applications/Blender.app"),
                currentVersion: "4.2.1",
                currentBuild: "4210",
                availableVersion: "4.3.2",
                channel: .homebrewCask,
                feedURL: nil,
                downloadOrReleaseURL: nil,
                caskToken: "blender",
                releaseNotesSummary: "Update available via Homebrew Cask (4.2.1 → 4.3.2). Geometry Nodes & Metal viewport fixes."
            ),
            AppUpdateCandidate(
                appName: "VLC",
                bundleID: "org.videolan.vlc",
                appURL: URL(fileURLWithPath: "/Applications/VLC.app"),
                currentVersion: "3.0.20",
                currentBuild: "3020",
                availableVersion: "3.0.21",
                channel: .appcastFeed,
                feedURL: URL(string: "https://update.videolan.org/vlc/sparkle/vlc-arm64.xml"),
                downloadOrReleaseURL: URL(string: "https://www.videolan.org/vlc/releases/3.0.21.html"),
                caskToken: nil,
                releaseNotesSummary: "Hardware AV1 & HEVC decoding improvements on Apple Silicon."
            ),
            AppUpdateCandidate(
                appName: "Figma",
                bundleID: "com.figma.Desktop",
                appURL: URL(fileURLWithPath: "/Applications/Figma.app"),
                currentVersion: "124.5.2",
                currentBuild: "12452",
                availableVersion: "124.5.2",
                channel: .appcastFeed,
                feedURL: URL(string: "https://desktop.figma.com/mac/appcast.xml"),
                downloadOrReleaseURL: nil,
                caskToken: nil,
                releaseNotesSummary: nil
            )
        ]
    }

    static var persistenceFindings: [PersistenceFinding] {
        [
            PersistenceFinding(
                title: "com.unknown.searchprotect.agent",
                surface: .userLaunchAgent,
                severity: .highRisk,
                path: url("~/Library/LaunchAgents/com.unknown.searchprotect.agent.plist"),
                ruleID: "PERSIST-ADWARE-TOKEN",
                flagReason: "Matched known adware/search-hijack persistence signature 'searchprotect' in com.unknown.searchprotect.agent.plist.",
                safetyNote: "Why safe: Removes only the persistence launch trigger to macOS Trash without deleting personal files.",
                canMoveToTrash: true
            ),
            PersistenceFinding(
                title: "com.legacy.videohelper",
                surface: .userLaunchAgent,
                severity: .review,
                path: url("~/Library/LaunchAgents/com.legacy.videohelper.plist"),
                ruleID: "PERSIST-ORPHAN-BINARY",
                flagReason: "Target executable no longer exists on disk (/Applications/OldVideoTool.app/Contents/MacOS/helper) — leftover from an uninstalled app.",
                safetyNote: "Why safe: macOS launchd repeatedly fails trying to spawn this missing binary; moving the orphaned plist to Trash stops wasted retries.",
                canMoveToTrash: true
            )
        ]
    }

    static var squeezableMedia: [SqueezableMediaItem] {
        [
            SqueezableMediaItem(
                url: url("~/Movies/Screen_Demo_4K_Uncompressed.mov"),
                kind: .video,
                originalBytes: 412 * MB,
                estimatedSavedBytes: 214 * MB,
                dimensionsDescription: "MOV → HEVC"
            ),
            SqueezableMediaItem(
                url: url("~/Pictures/Studio_Render_Raw.tiff"),
                kind: .image,
                originalBytes: 38 * MB,
                estimatedSavedBytes: 25 * MB,
                dimensionsDescription: "3840×2160 · TIFF"
            ),
            SqueezableMediaItem(
                url: url("~/Desktop/Architecture_Diagram_Retina.png"),
                kind: .image,
                originalBytes: 14 * MB,
                estimatedSavedBytes: 6 * MB,
                dimensionsDescription: "2880×1800 · PNG"
            )
        ]
    }

    // MARK: System status

    static var reading: SystemStatusMonitor.Reading {
        let memoryTotal: Int64 = 32 << 30
        return SystemStatusMonitor.Reading(
            cpuPercent: 23,
            memoryUsed: memoryTotal * 582 / 1_000, // 58 %, ~19 of 32 GB
            memoryTotal: memoryTotal,
            diskFree: 312 * GB,
            diskTotal: 994_662_584_320,
            battery: .init(percent: 86, isCharging: false, onACPower: false, minutesRemaining: 412),
            netUp: 48 * Double(KB),
            netDown: 1_340 * Double(KB),
            uptime: 3 * 86_400 + 4 * 3_600 + 17 * 60
        )
    }

    /// A calm CPU trace that ends on the 23 % the gauges show.
    static var cpuHistory: [Double] {
        var history: [Double] = (0..<39).map { i in
            let t = Double(i)
            return 21 + 6 * sin(t / 3.1) + 3 * sin(t / 1.3 + 1)
        }
        history.append(23)
        return history
    }
}
