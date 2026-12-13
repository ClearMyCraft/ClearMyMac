import AppKit
import SwiftUI

private struct FileContextMenuModifier: ViewModifier {
    let url: URL
    let onExclude: (() -> Void)?
    @ObservedObject private var localizer = AppLocalizer.shared

    func body(content: Content) -> some View {
        content.contextMenu {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: {
                Label(localizer.tr("Show in Finder"), systemImage: "folder")
            }

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.path, forType: .string)
            } label: {
                Label(localizer.tr("Copy Path"), systemImage: "doc.on.doc")
            }

            if let onExclude {
                Divider()
                Button {
                    onExclude()
                } label: {
                    Label(localizer.tr("Add to Exclusions"), systemImage: "eye.slash")
                }
            }
        }
    }
}

extension View {
    /// Attaches standard native macOS file operations (Show in Finder, Copy Path,
    /// Open, and optional Add to Exclusions) to any scanned item row.
    func fileContextMenu(url: URL, onExclude: (() -> Void)? = nil) -> some View {
        modifier(FileContextMenuModifier(url: url, onExclude: onExclude))
    }
}
