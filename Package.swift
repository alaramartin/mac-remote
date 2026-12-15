// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacRemote",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MacControls", path: "Sources/MacControls"),
        .executableTarget(name: "mr", dependencies: ["MacControls"], path: "Sources/mr"),
        .executableTarget(name: "MacRemote", dependencies: ["MacControls"], path: "Sources/MacRemote"),
    ]
)
