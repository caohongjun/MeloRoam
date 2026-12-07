// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MeloRoam",
    platforms: [.iOS("26.0")],
    products: [.library(name: "MeloRoam", targets: ["MeloRoam"])],
    dependencies: [.package(path: "Core")],
    targets: [
        .target(
            name: "MeloRoam", dependencies: [.product(name: "MeloRoamCore", package: "Core")],
            path: "MeloRoam", exclude: ["Info.plist", "PrivacyInfo.xcprivacy", "Assets.xcassets"])
    ],
    swiftLanguageModes: [.v5]
)
