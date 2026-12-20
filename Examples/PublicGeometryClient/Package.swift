// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// An external SwiftPM client of the public `Typography` product only: no @testable,
// no package-internal modules. CI builds and runs it on Apple and Linux (CT-T01I).
let package = Package(
    name: "PublicGeometryClient",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [.package(name: "Swift-Typography", path: "../..")],
    targets: [
        .executableTarget(name: "PublicGeometryClient",
                          dependencies: [.product(name: "Typography", package: "Swift-Typography")]),
    ],
    swiftLanguageModes: [.v6]
)
