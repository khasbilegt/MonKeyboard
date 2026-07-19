// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MonKeyboardKit",
    platforms: [
        .iOS(.v18),
        .macOS(.v14),
    ],
    products: [
        .library(name: "MonKeyboardKit", targets: ["MonKeyboardKit"])
    ],
    targets: [
        .target(
            name: "MonKeyboardKit",
            resources: [.process("Resources")]
        ),
        .testTarget(name: "MonKeyboardKitTests", dependencies: ["MonKeyboardKit"]),
    ]
)
