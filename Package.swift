// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Tagwerk",
    platforms: [.macOS(.v26)],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "TagwerkKit"),
        // S-043: KIFinders Regeln (Modelle finden, lesen, aufräumen, laden), mit ihren eigenen Prüfungen.
        .target(name: "KIFinderKit"),
        .executableTarget(
            name: "Tagwerk",
            dependencies: ["TagwerkKit", "KIFinderKit"],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "TagwerkKitTests", dependencies: ["TagwerkKit"]),
        .testTarget(name: "KIFinderKitTests", dependencies: ["KIFinderKit"]),
    ]
)
