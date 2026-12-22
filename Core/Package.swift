// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MeloRoamCore", platforms: [.iOS("26.0"), .macOS(.v14)],
    products: [.library(name: "MeloRoamCore", targets: ["MeloRoamCore"])],
    targets: [
        .target(name: "CVorbis"),
        .target(name: "MeloRoamCore", dependencies: ["CVorbis"]),
        .testTarget(name: "MeloRoamCoreTests", dependencies: ["MeloRoamCore"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v5])
