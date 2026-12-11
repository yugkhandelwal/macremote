// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacRemoteWebRTCSpike",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/stasel/WebRTC.git", exact: "159.0.0")
    ],
    targets: [
        .executableTarget(
            name: "MacRemoteWebRTCSpike",
            dependencies: [.product(name: "WebRTC", package: "WebRTC")]
        )
    ],
    swiftLanguageModes: [.v5]
)
