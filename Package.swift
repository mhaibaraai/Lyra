// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Lyra",
    platforms: [.macOS(.v14)],
    dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0")],
    targets: [
        .executableTarget(name: "Lyra", dependencies: ["Sparkle"], path: "Sources/Lyra"),
        .testTarget(name: "LyraTests", dependencies: ["Lyra"], path: "Tests/LyraTests"),
    ]
)
