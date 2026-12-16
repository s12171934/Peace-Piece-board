// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "PeacePieceCore",
    platforms: [.macOS(.v14), .iOS("18.0")],
    products: [.library(name: "PeacePieceCore", type: .static, targets: ["PeacePieceCore"])],
    targets: [.target(name: "PeacePieceCore")]
)
