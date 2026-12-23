// SPDX-License-Identifier: Apache-2.0
// Cache keys for a renderer, built from public Typography values only. Copy or adapt:
// they belong to the consumer, Swift-Typography does not define a key type.
// Docs/CT-T01M-Text-Run-Identity.md explains every field.
import Typography

/// What is drawn: the bytes, the face in them and the place on its axes. No size, because
/// geometry is in font units, and no name, because names are not unique.
struct FaceKey: Hashable, Codable, Sendable {
    let sha256: String
    let faceIndex: UInt32
    /// Every axis in `fvar` order, empty for a static face. Two instances of one file differ only here.
    let variation: [FontAxisValue]

    init(_ face: ResolvedFace) {
        sha256 = face.sha256
        faceIndex = face.faceIndex
        variation = face.variation
    }
}

/// One glyph outline in font units.
struct OutlineKey: Hashable, Codable, Sendable {
    let face: FaceKey
    let glyphID: UInt16
    let engine: String
}

/// One shaped run in font units: everything that is passed to `shape`, and who shaped it.
struct TextRunKey: Hashable, Codable, Sendable {
    let face: FaceKey
    /// UTF-8, not `String`: Swift compares strings by canonical equivalence, so `é` equals
    /// `e` + U+0301 although their clusters differ.
    let text: [UInt8]
    let script: String
    let language: String?
    /// Sorted by tag, because their order has no effect.
    let features: [FontFeatureSetting]
    /// The resolved package version, for example `swift-typography 0.3.2`. The package has no
    /// public version constant, so the consumer states it.
    let engine: String

    init(_ text: String, script: TextScript, language: String?, features: [FontFeatureSetting], face: ResolvedFace, engine: String) {
        self.face = FaceKey(face)
        self.text = Array(text.utf8)
        self.script = script.rawValue
        self.language = language
        self.features = features.sorted { $0.tag < $1.tag }
        self.engine = engine
    }
}
