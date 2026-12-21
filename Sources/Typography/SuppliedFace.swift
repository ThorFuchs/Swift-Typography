// SPDX-License-Identifier: Apache-2.0
// CT-T01K: exact font bytes that a consumer already holds (for example a package's own
// resources), verified against the identity the consumer pins. No catalogue, no file
// path, no fallback: the bytes either are that exact face or the call fails with a
// typed reason. Geometry and shaping then go through the same `OutlineFace` code as a
// catalogue face, so both sources give identical answers for identical bytes.
import Foundation
import TypographyOpenTypeCore
import TypographyDigest

/// The exact identity a consumer asserts for font bytes it supplies.
public struct SuppliedFaceIdentity: Hashable, Sendable, Codable {
    /// Lowercase hex SHA-256 of the whole file (the collection file for a `.ttc`).
    public let sha256: String
    /// Face within a collection; 0 for a single font.
    public let faceIndex: UInt32
    /// When set, the face's own PostScript name (name ID 6) must equal it.
    public let postScriptName: String?

    public init(sha256: String, faceIndex: UInt32 = 0, postScriptName: String? = nil) {
        self.sha256 = sha256
        self.faceIndex = faceIndex
        self.postScriptName = postScriptName
    }
}

/// Why supplied bytes were refused. Every case is final: nothing is substituted.
public enum SuppliedFaceError: Error, Hashable, Sendable {
    /// The pinned SHA-256 is not 64 lowercase hex digits.
    case invalidIdentity(String)
    case emptyBytes
    case tooLarge(byteCount: Int, limit: Int)
    /// The bytes are a different file: altered, truncated or another face.
    case hashMismatch(expected: String, actual: String)
    /// The file has `faceCount` faces (1 for a single font).
    case faceIndexOutOfRange(faceIndex: UInt32, faceCount: Int)
    case postScriptNameMismatch(expected: String, actual: String?)
    /// The pinned bytes are not a readable OpenType face.
    case malformedFace(String)
    /// Readable, but outside what supplied faces support (WOFF, no CFF/glyf outlines,
    /// variable faces). A variable face needs a catalogue descriptor and named instance.
    case unsupportedFace(String)
}

extension OutlineFace {
    /// The face in `bytes` whose file hash and face index equal `identity`.
    ///
    /// The result is reported like a catalogue face, with a synthetic family ID
    /// `sha256-<hash>` and face ID `sha256-<hash>/<faceIndex>`; these are not
    /// Swift-Fonts IDs. Weight and slope come from the face's own OS/2 table.
    /// Outlines, advances, ink bounds and shaping are in font units.
    public init(bytes: Data, identity: SuppliedFaceIdentity) throws(SuppliedFaceError) {
        let expected = identity.sha256
        guard expected.utf8.count == 64,
              expected.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw .invalidIdentity(expected)
        }
        guard !bytes.isEmpty else { throw .emptyBytes }
        let limit = OpenTypeDecodeLimits.maximumFontBytes
        guard bytes.count <= limit else { throw .tooLarge(byteCount: bytes.count, limit: limit) }
        let actual = Digest.hex(Digest.sha256(bytes))
        guard actual == expected else { throw .hashMismatch(expected: expected, actual: actual) }

        let array = Array(bytes)
        let faceCount = try Self.faceCount(array)
        guard Int(identity.faceIndex) < faceCount else {
            throw .faceIndexOutOfRange(faceIndex: identity.faceIndex, faceCount: faceCount)
        }
        let raw: StaticTextFontData
        do { raw = try StaticTextFontData(bytes: array, faceIndex: Int(identity.faceIndex)) }
        catch let failure as OpenTypeDecodeFailure {
            if case .unsupported(let reason) = failure { throw .unsupportedFace(reason) }
            throw .malformedFace(failure.description)
        } catch { throw .malformedFace("\(error)") }
        guard raw.variations == nil else { throw .unsupportedFace("variable face") }
        guard let name = raw.postScriptName, !name.isEmpty else { throw .malformedFace("no PostScript name (name ID 6)") }
        if let pinned = identity.postScriptName, pinned != name {
            throw .postScriptNameMismatch(expected: pinned, actual: name)
        }
        let unitsPerEm = raw.sfnt.unitsPerEm
        guard (16...16384).contains(unitsPerEm) else { throw .malformedFace("unitsPerEm \(unitsPerEm)") }
        let slope: RequestedFontSlope = raw.italic ? .italic : raw.oblique ? .oblique : .upright
        let staticIdentity = StaticFaceIdentity(sha256: expected, faceIndex: identity.faceIndex, postScriptName: name,
                                                unitsPerEm: unitsPerEm, glyphCount: raw.sfnt.glyphCount,
                                                weight: raw.weight, slope: slope)
        let face: VerifiedStaticFace
        let parameters: TextRunParameters
        do {
            face = try VerifiedStaticFace(bytes: bytes, expected: staticIdentity)
            // As for an exact catalogue face: one em at its own unit count, so shaping
            // positions are font units without rescaling.
            parameters = try TextRunParameters(weight: raw.weight, slope: slope,
                                               size: Double(min(unitsPerEm, 4096)), unit: .point)
        } catch { throw .malformedFace("identity \(error)") }
        let id = "sha256-" + expected
        self.init(SelectedStaticFace(query: .familyID(id), familyID: id, canonicalSelector: nil,
                                     familyVersion: "supplied", faceID: "\(id)/\(identity.faceIndex)",
                                     resourcePath: "", face: face, parameters: parameters))
    }

    /// Faces in a file: the `ttcf` header count, otherwise 1. Bounds-checked; the
    /// container is recognised by its tag before any table is read.
    private static func faceCount(_ bytes: [UInt8]) throws(SuppliedFaceError) -> Int {
        func u32(_ p: Int) -> Int? {
            guard p >= 0, p + 4 <= bytes.count else { return nil }
            return bytes[p..<p + 4].reduce(0) { $0 << 8 | Int($1) }
        }
        guard let tag = u32(0) else { throw .malformedFace("shorter than a font header") }
        switch tag {
        case 0x0001_0000, 0x4F54_544F: return 1  // TrueType, "OTTO"
        case 0x774F_4646, 0x774F_4632: throw .unsupportedFace("WOFF or WOFF2 container")  // "wOFF", "wOF2"
        case 0x7474_6366: break  // "ttcf"
        default: throw .malformedFace("not an OpenType font or collection")
        }
        guard let count = u32(8), (1...OpenTypeDecodeLimits.maximumCollectionFaces).contains(count) else {
            throw .malformedFace("collection face count")
        }
        return count
    }
}
