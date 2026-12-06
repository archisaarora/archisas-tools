// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ArchisaTools",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ArchisaTools",
            path: "Sources/ArchisaTools"
        )
    ]
)
