// swift-tools-version: 5.10
import Foundation
import PackageDescription

let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
var studioExcludes = ["App", "Tests", "brand", "Packaging", "README.md", "LICENSE"]
if FileManager.default.fileExists(atPath: packageDir.appendingPathComponent("dist").path) {
    studioExcludes.append("dist")
}

let package = Package(name: "Studio1564", platforms: [.macOS(.v13)], targets: [
    .target(name: "Studio", path: ".", exclude: studioExcludes,
            sources: ["Core", "Editor", "UI", "Extensions"]),
    .executableTarget(name: "StudioApp", dependencies: ["Studio"], path: "App"),
    .testTarget(name: "StudioTests", dependencies: ["Studio"], path: "Tests")
])
