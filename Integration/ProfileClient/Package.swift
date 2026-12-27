// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// An external consumer of what the native typography profiles need: run shaping with
// language and features, the feature list, variable axes and colour layers. It uses the
// public products only.
let package = Package(
    name: "ProfileClient",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-Typography", path: "../.."),
        // Exact: the colour checks name OpenMoji, which later Swift-Fonts versions replace.
        .package(url: "https://github.com/ThorFuchs/Swift-Fonts.git", exact: "0.3.2"),
    ],
    targets: [
        .executableTarget(name: "ProfileClient", dependencies: [
            .product(name: "Typography", package: "Swift-Typography"),
            .product(name: "Fonts", package: "Swift-Fonts"),
            .product(name: "FontPackSans", package: "Swift-Fonts"),
            .product(name: "FontPackSerif", package: "Swift-Fonts"),
            .product(name: "FontPackSlab", package: "Swift-Fonts"),
            .product(name: "FontPackEffects", package: "Swift-Fonts"),
            .product(name: "FontPackEmoji", package: "Swift-Fonts"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
