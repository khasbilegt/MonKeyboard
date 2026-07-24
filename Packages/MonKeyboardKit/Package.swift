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
        // KenLM query runtime (vendored subset: lm/ + util/, no builder or
        // tools) behind the C shim in include/kenlm_shim.h. The model file
        // is uncompressed, so no zlib/bz2/xz support is compiled in.
        .target(
            name: "CKenLM",
            cxxSettings: [
                .headerSearchPath("."),
                .define("KENLM_MAX_ORDER", to: "3"),
                .define("NDEBUG"),
            ]
        ),
        .target(
            name: "MonKeyboardKit",
            dependencies: ["CKenLM"],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "MonKeyboardKitTests", dependencies: ["MonKeyboardKit"]),
    ],
    cxxLanguageStandard: .cxx14
)
