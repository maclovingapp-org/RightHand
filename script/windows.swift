// Prints "<window id> <owner> <width>x<height>" for on-screen windows of an app (for screencapture -l).
import CoreGraphics
import Foundation
let owner = CommandLine.arguments.dropFirst().first ?? "RightHand"
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for window in list where (window[kCGWindowOwnerName as String] as? String) == owner {
    let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
    print(window[kCGWindowNumber as String] ?? 0, owner, "\(Int(bounds["Width"] ?? 0))x\(Int(bounds["Height"] ?? 0))", window[kCGWindowLayer as String] ?? "")
}
