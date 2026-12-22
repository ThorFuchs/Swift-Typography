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

    /// With `mark` off CoreText may place several marks on one letter by its own estimate
    /// (Source Sans 3 `q` with acute and breve). Nothing but `mark` moves the first mark off
    /// the pen, so a letter whose first mark is moved had such an estimate: its marks return
    /// to the pen. `stacked` gives the distance from the mark before for a mark that the
    /// face's `mkmk` attaches to it, nil for any other.
    static func withoutEstimatedMarks(_ glyphs: [Glyph], isMark: (UInt16) -> Bool,
                                      stacked: (Int) throws -> (x: Double, y: Double)?) rethrows -> [Glyph] {
        var out = glyphs, base: Int?, estimated = false
        for i in glyphs.indices {
            guard let b = base, isMark(glyphs[i].id) else { base = i; continue }
            let pen = glyphs[b].x + glyphs[b].advanceX
            if i == b + 1 { estimated = abs(glyphs[i].x - pen) > 1e-3 || abs(glyphs[i].y) > 1e-3 }
            guard estimated else { continue }
            if i > b + 1, let step = try stacked(i) { out[i] = glyphs[i].moved(x: out[i - 1].x + step.x, y: out[i - 1].y + step.y) }
            else { out[i] = glyphs[i].moved(x: pen, y: 0) }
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

    /// The whole units of a layout adjustment at a variable location. OpenType rounds the
    /// variation on its own, halves away from zero, and adds it to the default value: −5 and
    /// +1.5 give −3, where rounding the sum −3.5 gives −4. `atDefault` is asked only when the
    /// adjustment is half a unit, the one case in which the two differ.
    static func adjustment(_ value: Double, atDefault: () throws -> Double?) rethrows -> Double {
        let half = (value * 2).rounded() / 2
        guard abs(value - half) <= 1.0 / 64, half != half.rounded(), let base = try atDefault() else { return value.rounded() }
        return base + (half - base).rounded()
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
