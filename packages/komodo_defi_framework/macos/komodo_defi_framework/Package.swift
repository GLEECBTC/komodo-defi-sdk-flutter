// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "komodo_defi_framework",
    platforms: [.macOS(.v12)],
    products: [
        .library(name: "komodo-defi-framework", targets: ["KdfMacOS"]),
    ],
    targets: [
        .binaryTarget(name: "KdfMacOS", path: "KdfMacOS.xcframework"),
    ]
)
