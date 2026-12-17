// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lyra",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Lyra", path: "Sources/Lyra"),
        .testTarget(name: "LyraTests", dependencies: ["Lyra"], path: "Tests/LyraTests"),
    ]
)
