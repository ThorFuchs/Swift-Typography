// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription
import Foundation

// Wave 2 integration client (Swift-Typography#22). An isolated SwiftPM graph that
// selects exactly one revision per package of the typography platform and exercises
// the products together. It is not a dependency of Swift-Typography and nothing
// depends on it. `verify.sh` resolves it fresh and records the actual resolution.
//
// Root pins below override the ranges that the packages declare for each other
// (DiagramKit and Diagram Engine accept DesignTokens 0.2.x; the candidate is a
// revision). WAVE2_CRYPTO=floor adds an exact swift-crypto 5.2.0 pin to test the
// lower bound of Swift-Typography's declared 5.2.0..<6.0.0 range.
let env = ProcessInfo.processInfo.environment
let engineRevision = env["WAVE2_ENGINE"] ?? "585b9f3da2e3d358da42e524752c772287cc4a77"

var dependencies: [Package.Dependency] = [
    .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", revision: "8411d3c42b4a4a24a0cdb879efcce0281dc8e20c"),
    .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", revision: "d163a6e1fe806a431aaa76297139e87ee5729997"),
    .package(url: "https://github.com/ThorFuchs/Swift-Color.git", exact: "0.1.1"),
    .package(url: "https://github.com/ThorFuchs/Swift-DesignTokens.git", revision: "4954e2b57a21360fd45c06bb8536d7062b1539aa"),
    .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", exact: "0.3.1"),
    .package(url: "https://github.com/ThorFuchs/Swift-Typography-Graphics.git", revision: "9e182a50348f233681c84e623150de8c5fbaa98d"),
    env["WAVE2_ENGINE_PATH"].map { .package(name: "Swift-Diagram-Engine", path: $0) }
        ?? .package(url: "https://github.com/ThorFuchs/Swift-Diagram-Engine.git", revision: engineRevision),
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
            .product(name: "DesignTokens", package: "Swift-DesignTokens"),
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
