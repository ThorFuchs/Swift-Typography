// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 Thorsten Fuchs
import Foundation

/// CoreText and HarfBuzz can draw the same run and still divide it differently between
/// advances and offsets, or compose accents differently. These steps bring a CoreText run
/// to HarfBuzz's form. They use no platform call, so they are tested everywhere.
enum CommonRunForm {
    typealias Glyph = RawPositionedTextGlyph

    /// Composes a letter with the accents after it as far as the face has a glyph, as
    /// HarfBuzz does: `o`, U+0308, U+0304 becomes `ö`, U+0304 in a face without `ȫ`, where
    /// CoreText would keep all three. Offsets stay those of the letter.
    static func composing(_ scalars: [(scalar: Unicode.Scalar, offset: Int)],
                          isMapped: (Unicode.Scalar) -> Bool) -> [(scalar: Unicode.Scalar, offset: Int)] {
        var out: [(scalar: Unicode.Scalar, offset: Int)] = [], starter: Int?, last: UInt8 = 0
        for item in scalars {
            let order = item.scalar.properties.canonicalCombiningClass.rawValue
            guard order > 0 else { starter = out.count; last = 0; out.append(item); continue }
            if let s = starter, last < order {
                var pair = String(out[s].scalar)
                pair.unicodeScalars.append(item.scalar)
                let composed = pair.precomposedStringWithCanonicalMapping.unicodeScalars
                if composed.count == 1, let one = composed.first, isMapped(one) { out[s].scalar = one; continue }
            }
            last = order
            out.append(item)
        }
        return out
    }

    /// CoreText places an attached mark by splitting the advance of its base: `f` with an
    /// acute reports 218 and 74 units where HarfBuzz reports 292, 0 and an offset of −74.
    /// This gives the base the whole advance and the mark none. Every glyph keeps its
    /// absolute position and the run its width.
    static func attachingMarks(_ glyphs: [Glyph], isMark: (UInt16) -> Bool) -> [Glyph] {
        var out = glyphs, base: Int?
        for i in glyphs.indices {
            guard let b = base, isMark(glyphs[i].id) else { base = i; continue }
            out[b] = out[b].advancing(by: glyphs[i].advanceX, glyphs[i].advanceY)
            out[i] = glyphs[i].advancing(by: -glyphs[i].advanceX, -glyphs[i].advanceY)
        }
        return out
    }

    /// CoreText places a mark that the face attaches to nothing by its own estimate (Source
    /// Sans 3 `ö` with macron, or `q` with acute and breve while `mark` is off); HarfBuzz leaves
    /// it at the pen. `isAttached` says whether the face's `mark` places a mark that is off the
    /// pen, `stacked` gives the distance from the mark before for a mark that its `mkmk`
    /// attaches to that one, nil for any other.
    static func withoutEstimatedMarks(_ glyphs: [Glyph], isMark: (UInt16) -> Bool, isAttached: (Int) throws -> Bool,
                                      stacked: (Int) throws -> (x: Double, y: Double)?) rethrows -> [Glyph] {
        var out = glyphs, base: Int?
        for i in glyphs.indices {
            guard let b = base, isMark(glyphs[i].id) else { base = i; continue }
            let pen = glyphs[b].x + glyphs[b].advanceX
            guard abs(glyphs[i].x - pen) > 1e-3 || abs(glyphs[i].y) > 1e-3 else { continue }
            if i > b + 1, let step = try stacked(i) { out[i] = glyphs[i].moved(x: out[i - 1].x + step.x, y: out[i - 1].y + step.y) }
            else if try !isAttached(i) { out[i] = glyphs[i].moved(x: pen, y: 0) }
        }
        return out
    }

    /// A legacy `kern` value moves half to each glyph of its pair in HarfBuzz (rounded down
    /// for the first), and wholly to the first in CoreText. Positions stay the same.
    /// `nominal` is the unkerned advance; `unit` is one font unit in run coordinates.
    static func sharingLegacyKerning(_ glyphs: [Glyph], unit: Double, isMark: (UInt16) -> Bool,
                                     nominal: (UInt16) -> Double?) -> [Glyph] {
        var out = glyphs
        let letters = glyphs.indices.filter { !isMark(glyphs[$0].id) }
        for (i, next) in zip(letters, letters.dropFirst()) {
            guard let own = nominal(glyphs[i].id) else { continue }
            let kern = Int(((glyphs[i].advanceX / unit) - own).rounded())
            let second = Double(kern - (kern >> 1)) * unit
            out[i] = out[i].advancing(by: -second, 0)
            out[next] = out[next].advancing(by: second, 0)
        }
        return out
    }

    /// A layout adjustment in whole units, halves upwards as HarfBuzz rounds a variation:
    /// −3.5 is −3. A value within 2⁻¹⁰ of a half is that half; CoreText adds in 16.16 numbers.
    static func adjustment(_ value: Double) -> Double {
        let half = (value * 2).rounded() / 2
        return ((abs(value - half) <= 0x1p-10 ? half : value) + 0.5).rounded(.down)
    }

    /// The shortest decimal with the same 16.16 value, the precision of `fvar`. CoreText
    /// refuses to apply 538.5999999999999 and accepts 538.6.
    static func coordinate(_ value: Double) -> Double {
        let fixed = (value * 65_536).rounded()
        for power in [1.0, 10, 100, 1_000, 10_000, 100_000, 1_000_000] {
            let short = (value * power).rounded() / power
            if (short * 65_536).rounded() == fixed { return short }
        }
        return value
    }
}

extension RawPositionedTextGlyph {
    func advancing(by dx: Double, _ dy: Double) -> Self {
        .init(id: id, cluster: cluster, x: x, y: y, advanceX: advanceX + dx, advanceY: advanceY + dy)
    }
    func moved(x: Double, y: Double) -> Self {
        .init(id: id, cluster: cluster, x: x, y: y, advanceX: advanceX, advanceY: advanceY)
    }
}
