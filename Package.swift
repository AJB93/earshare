// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Earshare",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "EarshareCore"),
        .executableTarget(name: "Earshare", dependencies: ["EarshareCore"]),
        .executableTarget(name: "selftest", dependencies: ["EarshareCore"]),
    ]
)
