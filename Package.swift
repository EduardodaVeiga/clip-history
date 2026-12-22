// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ClipHistory",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "ClipCore", swiftSettings: [.swiftLanguageMode(.v5)], linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "ClipHistory", dependencies: ["ClipCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "ClipCoreTests", dependencies: ["ClipCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
