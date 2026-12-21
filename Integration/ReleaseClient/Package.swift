// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Release client (Swift-Typography#22, P0 last step): the typography platform from
// published tags only, resolved fresh. Every root requirement is an exact tag; nothing
// is overridden by a revision. It is not a dependency of Swift-Typography.
// `verify.sh` records what SwiftPM actually resolved.
let package = Package(
    name: "ReleaseClient",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", exact: "0.3.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", exact: "0.2.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-DesignTokens.git", exact: "0.2.1"),
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", exact: "0.3.1"),
        .package(url: "https://github.com/ThorFuchs/Swift-Typography-Graphics.git", exact: "0.1.0"),
    ],
    targets: [
        .testTarget(name: "ReleaseClientTests", dependencies: [
            .product(name: "Fonts", package: "Swift-Fonts"),
            .product(name: "Typography", package: "Swift-Typography"),
            .product(name: "DesignTokens", package: "Swift-DesignTokens"),
            .product(name: "DiagramKit", package: "Swift-DiagramKit"),
            .product(name: "TypographyGraphics", package: "Swift-Typography-Graphics"),
            .product(name: "TypographyDiagrams", package: "Swift-Typography-Graphics"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
