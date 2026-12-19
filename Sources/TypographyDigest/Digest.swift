// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs
// Transfer Swift-Math-Engine@47fdc46db1fa1d6e52382c0d00e4e15fa4801d01
// Sources/SwiftMathDigest/Digest.swift blob d293f576ba19c01cb3d354049ca06863bf724c5e.
import Foundation

#if os(Linux)
import Crypto
#elseif canImport(CryptoKit)
import CryptoKit
#else
#error("TypographyDigest requires CryptoKit or the admitted Linux Crypto provider")
#endif

/// Package-only SHA-256 boundary. No provider-specific values cross this boundary.
package enum Digest {
    /// A uniquely owned incremental hash. `finalize` consumes the state, so it
    /// cannot be copied, updated, or finalized again after completion.
    package struct Accumulator: ~Copyable {
        private var hasher = SHA256()

        package init() {}

        package mutating func update(_ data: Data) {
            hasher.update(data: data)
        }

        package consuming func finalize() -> [UInt8] {
            Array(hasher.finalize())
        }
    }

    #if os(Linux)
    package static let provider = "Swift Crypto"
    #else
    package static let provider = "CryptoKit"
    #endif

    package static func sha256(_ bytes: [UInt8]) -> [UInt8] {
        Array(SHA256.hash(data: bytes))
    }

    /// Hash Foundation data directly, without materializing a second full byte array.
    package static func sha256(_ bytes: Data) -> [UInt8] {
        Array(SHA256.hash(data: bytes))
    }

    package static func sha256(chunks: [[UInt8]]) -> [UInt8] {
        var hasher = SHA256()
        for chunk in chunks { hasher.update(data: chunk) }
        return Array(hasher.finalize())
    }

    package static func hex(_ bytes: [UInt8]) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            result.append(digits[Int(byte >> 4)])
            result.append(digits[Int(byte & 0x0f)])
        }
        return String(decoding: result, as: UTF8.self)
    }
}
