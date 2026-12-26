// swift-tools-version:5.9
// Only for testing the rules and making pictures without Xcode or a simulator. The app itself is Kwasar.xcodeproj.
import PackageDescription

let package = Package(
    name: "Kwasar",
    targets: [
        .target(name: "KwasarCore", path: "Kwasar/Core"),
        .testTarget(name: "KwasarTests", dependencies: ["KwasarCore"], path: "KwasarTests"),
    ]
)
