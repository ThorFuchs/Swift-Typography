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
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", revision: "1dc67d4ab2b5c36c6b358936e11adf3c2c2fbb26"),
    ],
    targets: [
        // Package-internal staged extraction; no public product until cross-repo qualification.
        .target(name: "TypographyOpenTypeCore"),
        .target(name: "Typography", dependencies: ["TypographyOpenTypeCore", .product(name: "Fonts", package: "Swift-Fonts")]),
        .testTarget(name: "TypographyOpenTypeCoreTests", dependencies: ["TypographyOpenTypeCore"]),
        .testTarget(name: "TypographyTests", dependencies: ["Typography"]),
    ],
    swiftLanguageModes: [.v6]
)
