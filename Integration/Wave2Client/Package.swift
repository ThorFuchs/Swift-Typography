// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
import PackageDescription
import Foundation

// Wave 2 integration client (Swift-Typography#22). An isolated SwiftPM graph that
// selects exactly one revision per package of the typography platform and exercises
// the products together. It is not a dependency of Swift-Typography and nothing
// depends on it. `verify.sh` resolves it fresh and records the actual resolution.
//
// Every root requirement is an exact release. `DesignTokens` comes from Swift-Style-Engine, the
// only package that still provides it. WAVE2_CRYPTO=floor adds an exact swift-crypto 5.2.0 pin to test the
// lower bound of Swift-Typography's declared 5.2.0..<6.0.0 range.
let env = ProcessInfo.processInfo.environment

var dependencies: [Package.Dependency] = [
    .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", exact: "0.3.2"),
    .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", exact: "0.3.3"),
    .package(url: "https://github.com/ThorFuchs/Swift-Color.git", exact: "0.2.1"),
    .package(url: "https://github.com/ThorFuchs/Swift-Style-Engine.git", exact: "2.2.0", traits: ["FontResolution"]),
    .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", exact: "0.3.6"),
    .package(url: "https://github.com/ThorFuchs/Swift-Typography-Graphics.git", exact: "0.4.0"),
    env["WAVE2_ENGINE_PATH"].map { .package(name: "Swift-Diagram-Engine", path: $0) }
        ?? .package(url: "https://github.com/ThorFuchs/Swift-Diagram-Engine.git", exact: "0.17.0"),
]
if env["WAVE2_CRYPTO"] == "floor" {
    dependencies.append(.package(url: "https://github.com/apple/swift-crypto.git", exact: "5.2.0"))
}

let package = Package(
    name: "Wave2Client",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: dependencies,
    targets: [
        .testTarget(name: "Wave2ClientTests", dependencies: [
            .product(name: "Fonts", package: "Swift-Fonts"),
            .product(name: "Typography", package: "Swift-Typography"),
            .product(name: "ColorKit", package: "Swift-Color"),
            .product(name: "DesignTokens", package: "Swift-Style-Engine"),
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
            .product(name: "TypographyGraphics", package: "Swift-Typography-Graphics"),
            .product(name: "TypographyDiagrams", package: "Swift-Typography-Graphics"),
            .product(name: "DiagramEngines", package: "Swift-Diagram-Engine"),
            .product(name: "DiagramRuntime", package: "Swift-Diagram-Engine"),
            .product(name: "DiagramProjection", package: "Swift-Diagram-Engine"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
