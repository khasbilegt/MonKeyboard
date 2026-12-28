// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MonKeyboardKit",
    platforms: [
        .iOS(.v18),
        .macOS(.v14),
    ],
    products: [
        .library(name: "MonKeyboardKit", targets: ["MonKeyboardKit"]),
        // Replays recorded swipes through the decoder and scores it:
        //   swift run -c release swipe-bench <recordings-dir-or-files>
        .executable(name: "swipe-bench", targets: ["swipe-bench"]),
    ],
    targets: [
        // KenLM query runtime (vendored subset: lm/ + util/, no builder or
        // tools) behind the C shim in include/kenlm_shim.h. The model file
        // is uncompressed, so no zlib/bz2/xz support is compiled in.
        .target(
            name: "CKenLM",
            exclude: ["LICENSE", "COPYING.LGPL-2.1", "util/double-conversion/LICENSE"],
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
        .executableTarget(name: "swipe-bench", dependencies: ["MonKeyboardKit"]),
        .testTarget(name: "MonKeyboardKitTests", dependencies: ["MonKeyboardKit"]),
    ],
    cxxLanguageStandard: .cxx14
)
