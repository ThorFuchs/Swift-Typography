// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
// External, isolated client: Swift Math Engine 1.0.1 beside Swift-Typography, with
// Swift-Fonts 0.3.0. Typography never depends on Math; only this client links both.
//
//   MATH_CLIENT_TYPOGRAPHY=release    Typography 0.2.0, the published baseline (default)
//   MATH_CLIENT_TYPOGRAPHY=candidate  Typography from MATH_CLIENT_TYPOGRAPHY_PATH (this checkout)
//
// run.sh sets both and resolves from scratch every time; no Package.resolved is kept.
import Foundation
import PackageDescription

let environment = ProcessInfo.processInfo.environment
let candidate = environment["MATH_CLIENT_TYPOGRAPHY"] == "candidate"
let typography: Package.Dependency = candidate
    ? .package(path: environment["MATH_CLIENT_TYPOGRAPHY_PATH"] ?? "../..")
    : .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", exact: "0.2.0")

let package = Package(
    name: "MathClient",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Math-Engine.git", exact: "1.0.1"),
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", exact: "0.3.0"),
        typography,
    ],
    targets: [
        .executableTarget(
            name: "MathClient",
            dependencies: [
                .product(name: "SwiftMathNative", package: "Swift-Math-Engine"),
                .product(name: "Typography", package: "Swift-Typography"),
                .product(name: "Fonts", package: "Swift-Fonts"),
                // Control source only: Swift-Fonts ships the same STIX Two Math and IBM Plex
                // Math bytes. A Math backend would not link it (duplicate resources).
                .product(name: "FontPackMath", package: "Swift-Fonts"),
            ],
            // The caller-supplied byte API (CT-T01K) exists only in the candidate.
            swiftSettings: candidate ? [.define("TYPOGRAPHY_SUPPLIED_FACES")] : []),
    ],
    swiftLanguageModes: [.v6]
)
