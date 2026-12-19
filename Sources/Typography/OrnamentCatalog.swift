// SPDX-License-Identifier: Apache-2.0
import Foundation
import Fonts

/// Stable document identity. PUA scalars alone are never document identifiers.
public struct OrnamentReference: Hashable, Sendable, Codable {
    public let id: String
    public init(id: String) { self.id = id }
}

public enum OrnamentError: Error, Equatable, Sendable {
    case unsupportedSchema(Int)
    case invalidCatalog(String)
    case unknownOrnament(String)
    case unavailableAsset(String)
    case invalidSize
    case fontLoadFailed(String)
    case unexpectedGlyph(String)
}

/// A font-bound ornament with both native text and vector rendering resources.
public struct ResolvedOrnament: Sendable {
    public let reference: OrnamentReference
    public let familyID: String
    public let postScriptName: String
    public let scalar: Unicode.Scalar
    public let fontURL: URL
    public let vectorURL: URL
    public let standardUnicode: Bool
    public let label: String
    public let category: String

    public var text: String { String(scalar) }
}

/// The asset package is the authority for glyph identity and bytes.
/// This resolver is intentionally separate from normal text fallback.
public struct OrnamentCatalog: Sendable {
    private struct Family: Decodable, Sendable {
        let id: String
        let postScriptName: String
        let font: String
        let encoding: String
        let count: Int
    }
    private struct Entry: Decodable, Sendable {
        let id: String
        let familyID: String
        let codepoint: UInt32
        let scalar: String
        let standardUnicode: Bool
        let defaultPicker: Bool
        let label: String
        let category: String
        let vector: String
    }
    private struct Manifest: Decodable, Sendable {
        let schemaVersion: Int
        let catalogVersion: String
        let families: [Family]
        let ornaments: [Entry]
    }
    public let version: String
    private let entries: [Entry]
    private let families: [String: Family]
    private let root: URL

    private static func isPUA(_ cp: UInt32) -> Bool {
        (0xE000...0xF8FF).contains(cp) ||
        (0xF0000...0xFFFFD).contains(cp) ||
        (0x100000...0x10FFFD).contains(cp)
    }

    /// Reject traversal and unexpected paths, including backslashes and URI tricks.
    private static func relativeFile(_ path: String, directory: String, suffixes: [String]) -> Bool {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == 2, components[0] == Substring(directory) else { return false }
        let name = String(components[1])
        return !name.isEmpty && name != "." && name != ".." &&
            name.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) ||
                (97...122).contains($0) || $0 == 45 || $0 == 46 || $0 == 95
            } && suffixes.contains(where: { name.hasSuffix($0) })
    }

    public init() throws {
        let root = FontLibrary.directory.appendingPathComponent("Ornaments", isDirectory: true)
        let manifestURL = root.appendingPathComponent("ornaments.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw OrnamentError.unavailableAsset("Ornaments/ornaments.json")
        }
        let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifestURL))
        guard manifest.schemaVersion == 1 else { throw OrnamentError.unsupportedSchema(manifest.schemaVersion) }
        var families: [String: Family] = [:]
        for family in manifest.families {
            guard families[family.id] == nil,
                  ["unicode", "privateUse"].contains(family.encoding),
                  Self.relativeFile(family.font, directory: "fonts", suffixes: [".ttf", ".otf"]),
                  let registered = try FontLibrary.family(id: family.id),
                  registered.files.contains("Ornaments/" + family.font) else {
                throw OrnamentError.invalidCatalog(family.id)
            }
            guard FileManager.default.fileExists(atPath: root.appendingPathComponent(family.font).path) else {
                throw OrnamentError.unavailableAsset(family.font)
            }
            families[family.id] = family
        }
        var seenIDs: Set<String> = []
        var seenCodes: [String: Set<UInt32>] = [:]
        var counts: [String: Int] = [:]
        for entry in manifest.ornaments {
            guard let family = families[entry.familyID],
                  seenIDs.insert(entry.id).inserted,
                  seenCodes[entry.familyID, default: []].insert(entry.codepoint).inserted,
                  entry.codepoint > 0x7F,
                  Unicode.Scalar(entry.codepoint) != nil,
                  entry.standardUnicode != Self.isPUA(entry.codepoint),
                  entry.standardUnicode == (family.encoding == "unicode"),
                  Self.relativeFile(entry.vector, directory: "vectors", suffixes: [".svg"]) else {
                throw OrnamentError.invalidCatalog(entry.id)
            }
            let hex = String(entry.codepoint, radix: 16, uppercase: true)
            let formatted = "U+" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex
            guard entry.scalar == formatted else { throw OrnamentError.invalidCatalog(entry.id) }
            guard FileManager.default.fileExists(atPath: root.appendingPathComponent(entry.vector).path) else {
                throw OrnamentError.unavailableAsset(entry.vector)
            }
            counts[entry.familyID, default: 0] += 1
        }
        for family in manifest.families where counts[family.id, default: 0] != family.count {
            throw OrnamentError.invalidCatalog(family.id)
        }
        self.root = root
        self.families = families
        self.entries = manifest.ornaments
        self.version = manifest.catalogVersion
    }

    public func references(defaultPickerOnly: Bool = false) -> [OrnamentReference] {
        entries.filter { !defaultPickerOnly || $0.defaultPicker }.map { OrnamentReference(id: $0.id) }
    }

    public func resolve(_ reference: OrnamentReference) throws -> ResolvedOrnament {
        guard let entry = entries.first(where: { $0.id == reference.id }),
              let family = families[entry.familyID],
              let scalar = Unicode.Scalar(entry.codepoint) else {
            throw OrnamentError.unknownOrnament(reference.id)
        }
        return ResolvedOrnament(
            reference: reference, familyID: family.id, postScriptName: family.postScriptName,
            scalar: scalar, fontURL: root.appendingPathComponent(family.font),
            vectorURL: root.appendingPathComponent(entry.vector),
            standardUnicode: entry.standardUnicode, label: entry.label, category: entry.category
        )
    }
}
