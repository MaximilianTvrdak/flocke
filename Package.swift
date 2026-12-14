// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Flocke",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Flocke", path: "Sources/Flocke")
    ],
    swiftLanguageModes: [.v5]
)
