// swift-tools-version: 6.0
import PackageDescription

// Only for the tests of the core on a Mac: swift test. The app itself is built with PSMultiTools.xcodeproj, which takes the files of the core directly.
let package = Package(
    name: "PSMultiTools",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .target(name: "Core", path: "Core", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "CoreTests", dependencies: ["Core"], path: "CoreTests", exclude: ["Files/archives"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
