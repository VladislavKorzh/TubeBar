// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TubeBar",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "TubeBar")
    ]
)
