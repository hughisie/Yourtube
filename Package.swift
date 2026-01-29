// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YouTubeDownloader",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "YouTubeDownloader", targets: ["YouTubeDownloader"])
    ],
    targets: [
        .executableTarget(
            name: "YouTubeDownloader",
            path: "Sources"
        )
    ]
)
