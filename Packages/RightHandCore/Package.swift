// swift-tools-version: 6.2
import PackageDescription

// RightHand's domain logic (no interface code), shared by the host app and the sandboxed Finder Sync
// extension. Everything here is app-extension safe.
let package = Package(
    name: "RightHandCore",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "RightHandCore", targets: ["RightHandCore"]),
    ],
    targets: [
        .target(name: "RightHandCore"),
        .testTarget(name: "RightHandCoreTests", dependencies: ["RightHandCore"]),
    ]
)
