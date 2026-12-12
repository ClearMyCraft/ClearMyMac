import AppKit
import SwiftUI

extension View {
    /// Attaches standard native macOS file operations (Show in Finder, Copy Path,
    /// Open, and optional Add to Exclusions) to any scanned item row.
    func fileContextMenu(url: URL, onExclude: (() -> Void)? = nil) -> some View {
        contextMenu {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } label: {
                Label("Show in Finder", systemImage: "folder")
            }

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.path, forType: .string)
            } label: {
                Label("Copy Path", systemImage: "doc.on.doc")
            }

            if let onExclude {
                Divider()
                Button {
                    onExclude()
                } label: {
                    Label("Add to Exclusions", systemImage: "eye.slash")
                }
            }
        }
    }
}
