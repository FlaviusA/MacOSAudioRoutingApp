// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "AppVolumes",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(name: "AppVolumes", path: "Sources/AppVolumes",
                          swiftSettings: [.unsafeFlags(["-Ounchecked", "-wmo"])])
    ]
)
