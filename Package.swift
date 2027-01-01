// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Crewbar",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CrewbarCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "Crewbar", dependencies: ["CrewbarCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "crewbar-ask"),
        .executableTarget(name: "CrewbarWidget", dependencies: ["CrewbarCore"], swiftSettings: [.swiftLanguageMode(.v5), .unsafeFlags(["-application-extension"])],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain", "-Xlinker", "-application_extension"])]),
        .testTarget(name: "CrewbarCoreTests", dependencies: ["CrewbarCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
