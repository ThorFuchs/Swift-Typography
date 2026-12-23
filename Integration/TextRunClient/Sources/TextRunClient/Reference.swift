// SPDX-License-Identifier: Apache-2.0
// Reference/office-av-0123.json, written by Tools/reference.py from HarfBuzz and FontTools.
import Foundation
import Typography

struct Reference: Decodable {
    struct Run: Decodable {
        let script: String
        let language: String?
        let features: [FontFeatureSetting]
        let glyphs: [[Double]]
        let advance: Double
        let inkBounds: [Double]

        private enum Key: String, CodingKey { case script, language, features, glyphs, advance, inkBounds }
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            script = try c.decode(String.self, forKey: .script)
            language = try c.decodeIfPresent(String.self, forKey: .language)
            features = try c.decode([Pair].self, forKey: .features).map { FontFeatureSetting($0.tag, Int($0.value)) }
            glyphs = try c.decode([[Double]].self, forKey: .glyphs)
            advance = try c.decode(Double.self, forKey: .advance)
            inkBounds = try c.decode([Double].self, forKey: .inkBounds)
        }
    }
    struct Outline: Decodable {
        let glyph: UInt16
        let name: String
        let advance: Double
        let elements: Int
        let bounds: [Double]?
    }
    struct Face: Decodable {
        let name, query: String
        let weight: Int
        let slope: FontSlope
        let cssPixels, points: Double
        let sha256: String
        let faceIndex: UInt32
        let postScriptName: String
        let unitsPerEm: Int
        let ascender, descender, lineGap: Double
        let variation: [Pair]
        let runs: [Run]
        let outlines: [Outline]
        var location: [FontAxisValue] { variation.map { FontAxisValue($0.tag, $0.value) } }
    }
    /// `["wght", 400]`
    struct Pair: Decodable {
        let tag: String
        let value: Double
        init(from decoder: any Decoder) throws {
            var c = try decoder.unkeyedContainer()
            tag = try c.decode(String.self)
            value = try c.decode(Double.self)
        }
    }
    let text: String
    let faces: [Face]
}
