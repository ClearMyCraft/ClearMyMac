// Prints the window number of a running ClearMyMac window, for `screencapture -l`.
//
//   window-id <pid> main    the main window
//   window-id <pid> panel   the menu bar panel
//
// Exits 1 while the window isn't on screen yet.
import CoreGraphics
import Foundation

let args = CommandLine.arguments
guard args.count == 3, let pid = Int32(args[1]), ["main", "panel"].contains(args[2]) else {
    FileHandle.standardError.write(Data("usage: window-id <pid> main|panel\n".utf8))
    exit(2)
}

let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let candidates = windows.compactMap { info -> (id: Int, layer: Int, area: CGFloat)? in
    guard (info[kCGWindowOwnerPID as String] as? Int32) == pid,
          let id = info[kCGWindowNumber as String] as? Int,
          let layer = info[kCGWindowLayer as String] as? Int,
          let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
          let bounds = CGRect(dictionaryRepresentation: boundsInfo),
          bounds.width > 200, bounds.height > 200 // skips the status item itself
    else { return nil }
    return (id, layer, bounds.width * bounds.height)
}

// The main window sits on the normal layer; the menu bar panel floats above it.
let wanted = candidates.filter { args[2] == "panel" ? $0.layer > 0 : $0.layer == 0 }
guard let window = wanted.max(by: { $0.area < $1.area }) else { exit(1) }
print(window.id)
