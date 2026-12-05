// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "MeloRoamCore", platforms: [.iOS("27.0"), .macOS(.v14)],
    products: [.library(name: "MeloRoamCore", targets: ["MeloRoamCore"])],
    targets: [.target(name: "MeloRoamCore"), .testTarget(name: "MeloRoamCoreTests", dependencies: ["MeloRoamCore"])],
    swiftLanguageModes: [.v5])
