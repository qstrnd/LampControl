// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TuyaLAN",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "TuyaLAN", targets: ["TuyaLAN"]),
    ],
    targets: [
        .target(name: "TuyaLAN"),
        .testTarget(name: "TuyaLANTests", dependencies: ["TuyaLAN"], resources: [.copy("Resources/vectors.json")]),
    ]
)
