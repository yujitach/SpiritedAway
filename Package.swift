// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "SpiritedAway",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "SpiritedAway",
            path: "Sources/SpiritedAway"
        )
    ]
)
