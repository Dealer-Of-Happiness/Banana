// Lists the on-screen windows of AiGoodbye processes: window id, process
// id, layer, owner, width, height and title, one window per line. For
// macshots400.sh, which hands the id of the trial copy's main window to
// `screencapture -l`.
//
//     swiftc -O mac_windows.swift -o mac_windows && ./mac_windows
import CoreGraphics
import Foundation
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list {
    let owner = w[kCGWindowOwnerName as String] as? String ?? ""
    let pid = w[kCGWindowOwnerPID as String] as? Int ?? 0
    let layer = w[kCGWindowLayer as String] as? Int ?? 0
    let id = w[kCGWindowNumber as String] as? Int ?? 0
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    if owner.contains("AIGoodbye") || owner.contains("AiGoodbye") { print(id, pid, layer, owner, b["Width"] ?? 0, b["Height"] ?? 0, w[kCGWindowName as String] ?? "-") }
}
