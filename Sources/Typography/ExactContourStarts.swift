// SPDX-License-Identifier: Apache-2.0
// CT-T01K: CoreText reports the start of a TrueType contour that begins between two
// off-curve points truncated toward zero (547.5 → 547), and only that point. The
// exact value comes from the `glyf` point flags (OpenTypeSFNT.impliedContourStarts).

extension StaticGlyphOutliner {
    /// Puts the exact implied start back on each contour that `starts` marks: the `move`
    /// point and the end of the contour's last segment when it returns to that point.
    /// A contour is changed only when the reported start lies within half a font unit of
    /// the exact one; when the contour count differs from `starts`, nothing is changed.
    /// `scale` is points per font unit of the reported commands.
    static func restoringImpliedStarts(_ commands: [GlyphContourCommand], starts: [(x: Double, y: Double)?],
                                       scale: Double) -> [GlyphContourCommand] {
        var moves: [Int] = []
        for (i, command) in commands.enumerated() { if case .move = command { moves.append(i) } }
        guard moves.count == starts.count, starts.contains(where: { $0 != nil }), scale > 0 else { return commands }
        var out = commands
        let tolerance = 0.5 * scale + 1e-9 * max(1, scale)
        for (k, index) in moves.enumerated() {
            guard let exact = starts[k], case .move(let reported) = commands[index] else { continue }
            let e = OutlinePoint(x: exact.x * scale, y: exact.y * scale)
            guard e != reported, abs(e.x - reported.x) <= tolerance, abs(e.y - reported.y) <= tolerance else { continue }
            out[index] = .move(e)
            // The contour's last segment: the command before its close (or before the next move).
            var segment = index
            for next in commands.indices.dropFirst(index + 1) {
                if case .move = commands[next] { break }
                if commands[next] == .close { break }
                segment = next
            }
            guard segment > index else { continue }
            switch commands[segment] {
            case .line(let p) where p == reported: out[segment] = .line(e)
            case .quad(let c, let p) where p == reported: out[segment] = .quad(control: c, end: e)
            case .cubic(let a, let b, let p) where p == reported: out[segment] = .cubic(control1: a, control2: b, end: e)
            default: break
            }
        }
        return out
    }
}
