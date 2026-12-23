// Sends one Debug automation command to a running Debug RightHand and prints its JSON reply.
//   rh-debug cmd=state
//   rh-debug cmd=window appearance=dark width=940 height=640 out=/tmp/x.png
// It opens righthand://debug?… in the background (open -g), so nothing comes to the front.
// Build: swiftc -O -o ~/Library/Developer/Xcode/DerivedData/RightHand-local/rh-debug script/rh-debug.swift
import Foundation
var items: [URLQueryItem] = []
var timeout = 30.0
for argument in CommandLine.arguments.dropFirst() {
    let parts = argument.split(separator: "=", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { continue }
    if parts[0] == "timeout" { timeout = Double(parts[1]) ?? 30 }
    items.append(URLQueryItem(name: parts[0], value: parts[1].replacingOccurrences(of: "\\n", with: "\n")))
}
let reply = "/tmp/righthand-reply-\(UUID().uuidString).json"
items.append(URLQueryItem(name: "reply", value: reply))
var components = URLComponents()
components.scheme = "righthand"
components.host = "debug"
components.queryItems = items
let open = Process()
open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
open.arguments = ["-g", components.url!.absoluteString]
try open.run()
open.waitUntilExit()
let deadline = Date().addingTimeInterval(timeout)
while Date() < deadline {
    if let data = FileManager.default.contents(atPath: reply) {
        FileHandle.standardOutput.write(data)
        print()
        try? FileManager.default.removeItem(atPath: reply)
        exit(0)
    }
    Thread.sleep(forTimeInterval: 0.1)
}
FileHandle.standardError.write("timed out waiting for RightHand\n".data(using: .utf8)!)
exit(1)
