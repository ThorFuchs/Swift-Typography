// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Swift-Typography is the typography engine of the Swift diagram family:
// reading OpenType tables, shaping, measuring and rendering text. It loads
// the vendored font files from Swift-Fonts and holds no fonts itself.
//
//   Swift-Fonts → Swift-Typography → Swift-DesignTokens → Swift-DiagramKit → engines → Swift-Diagrams
let package = Package(
    name: "Swift-Typography",
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
    products: [
        .library(name: "Typography", targets: ["Typography"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", from: "0.1.0"),
    ],
    targets: [
        .target(name: "Typography", dependencies: [.product(name: "Fonts", package: "Swift-Fonts")]),
        .testTarget(name: "TypographyTests", dependencies: ["Typography"]),
    ],
    swiftLanguageModes: [.v6]
)
