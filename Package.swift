// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "Lawine",
    platforms: [.macOS(.v13)],
    targets: [.executableTarget(name: "Lawine", path: "Sources/Lawine",
                                swiftSettings: [.unsafeFlags(["-Ounchecked"], .when(configuration: .release))])]
)
