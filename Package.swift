// swift-tools-version: 6.0
import PackageDescription

// Built on Linux by xtool against the Xcode 27 Darwin SDK (scripts/build-ipa.sh):
// xtool turns the single `StriveRing` library product into the app bundle.
// The XcodeGen project (project.yml) remains the Xcode/simulator entry point.
//
// The scoring engine and live-session timer live in StriveRingCore, which only
// needs Foundation + Observation, so their tests run natively on Linux:
//
//     STRIVERING_CORE_ONLY=1 swift test
//
// SwiftUI/SwiftData don't exist on Linux, so that mode leaves the app target out.
let coreOnly = Context.environment["STRIVERING_CORE_ONLY"] == "1"

var products: [Product] = []
var targets: [Target] = [
    .target(
        name: "StriveRingCore",
        path: "Sources/StriveRingCore"
    ),
    .testTarget(
        name: "StriveRingCoreTests",
        dependencies: ["StriveRingCore"],
        path: "Tests/StriveRingCoreTests"
    ),
]

if !coreOnly {
    products.append(.library(name: "StriveRing", targets: ["StriveRing"]))
    targets.append(
        .target(
            name: "StriveRing",
            dependencies: ["StriveRingCore"],
            path: "Sources/StriveRing"
        )
    )
}

let package = Package(
    name: "StriveRing",
    platforms: [
        .iOS("27.0"),
    ],
    products: products,
    targets: targets,
    swiftLanguageModes: [.v6]
)
