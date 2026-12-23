// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// An external consumer of the published typography packages, as a diagram renderer would
// be one (Swift-Typography#44). Both requirements are exact tags; `verify.sh` checks what
// SwiftPM resolved. Only FontPackSans is linked, so a family of another pack stays missing.
let package = Package(
    name: "TextRunClient",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Typography.git", exact: "0.3.2"),
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", exact: "0.3.1"),
    ],
    targets: [
        .executableTarget(name: "TextRunClient", dependencies: [
            .product(name: "Typography", package: "Swift-Typography"),
            .product(name: "Fonts", package: "Swift-Fonts"),
            .product(name: "FontPackSans", package: "Swift-Fonts"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
