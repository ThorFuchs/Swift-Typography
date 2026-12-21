// SPDX-License-Identifier: Apache-2.0
// A TrueType contour that begins between two off-curve points starts at their exact
// midpoint, which may lie on a half font unit. CoreText reports that start truncated
// (547.5 → 547); Typography restores it from the glyf point flags. Values from FontTools
// (glyf coordinates and flags of the Swift-Fonts custody files).
import Foundation
import Testing
@testable import Typography
import TypographyOpenTypeCore

struct ImpliedContourStartTests {
    /// family, weight, scalar, FontTools start point of every contour (font units).
    static let cases: [(String, Int, String, [GlyphPoint])] = [
        ("kalam", 700, "!", [GlyphPoint(x: 106, y: 101.5), GlyphPoint(x: 209, y: 794)]),
        ("abril-fatface", 400, "!", [GlyphPoint(x: 178, y: 178), GlyphPoint(x: 185.5, y: -10)]),
        ("delius", 400, "!", [GlyphPoint(x: 124.5, y: 100), GlyphPoint(x: 154, y: 468)]),
        ("cinzel-decorative", 400, "0", [GlyphPoint(x: 128.5, y: 527.5), GlyphPoint(x: 491, y: 506)]),
    ]

    @Test(arguments: 0..<4)
    func contoursStartAtTheExactImpliedPoint(_ index: Int) throws {
        let (family, weight, scalar, expected) = Self.cases[index]
        let face = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID(family), weight: weight, size: 12))
        let outline = try face.outline(for: scalar.unicodeScalars.first!)
        var starts: [GlyphPoint] = [], points: [GlyphPoint] = []
        for element in outline.path {
            switch element {
            case .move(let p): starts.append(p); points.append(p)
            case .line(let p): points.append(p)
            case .quadratic(let c, let p): points += [c, p]
            case .cubic(let a, let b, let p): points += [a, b, p]
            case .close: break
            }
        }
        #expect(starts == expected, "\(family) \(scalar)")
        // The truncated start (CoreText's report) appears nowhere, also not as the end of the closing segment.
        for start in expected where start.x != start.x.rounded() || start.y != start.y.rounded() {
            let truncated = GlyphPoint(x: start.x.rounded(.towardZero), y: start.y.rounded(.towardZero))
            #expect(!points.contains(truncated), "\(family) \(scalar): \(truncated)")
        }
    }

    @Test func glyfFlagsMarkImpliedStartsOnly() throws {
        let face = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID("kalam"), weight: 700, size: 12))
        let id = try #require(face.glyphID(for: "!"))
        let starts = try #require(face.selected.face.raw.sfnt.impliedContourStarts(glyph: id))
        #expect(starts.count == 2)
        #expect(starts[0].map { [$0.x, $0.y] } == [106, 101.5])
        #expect(starts[1] == nil)
    }

    @Test func truncatedStartsAreRestored() {
        // As CoreText reports Kalam Bold "!" at 1 pt per unit: start and closing end truncated.
        let commands: [GlyphContourCommand] = [
            .move(OutlinePoint(x: 106, y: 101)), .quad(control: OutlinePoint(x: 106, y: 128), end: OutlinePoint(x: 120, y: 130)),
            .quad(control: OutlinePoint(x: 106, y: 75), end: OutlinePoint(x: 106, y: 101)), .close,
            .move(OutlinePoint(x: 209, y: 794)), .line(OutlinePoint(x: 210, y: 700)), .close,
        ]
        let restored = StaticGlyphOutliner.restoringImpliedStarts(commands, starts: [(106, 101.5), nil], scale: 1)
        #expect(restored[0] == .move(OutlinePoint(x: 106, y: 101.5)))
        #expect(restored[2] == .quad(control: OutlinePoint(x: 106, y: 75), end: OutlinePoint(x: 106, y: 101.5)))
        #expect(Array(restored[3...]) == Array(commands[3...]))
        // Twice the size: the tolerance scales with it.
        let doubled = commands.map { c -> GlyphContourCommand in
            func d(_ p: OutlinePoint) -> OutlinePoint { OutlinePoint(x: p.x * 2, y: p.y * 2) }
            switch c {
            case .move(let p): return .move(d(p))
            case .line(let p): return .line(d(p))
            case .quad(let a, let p): return .quad(control: d(a), end: d(p))
            case .cubic(let a, let b, let p): return .cubic(control1: d(a), control2: d(b), end: d(p))
            case .close: return .close
            }
        }
        #expect(StaticGlyphOutliner.restoringImpliedStarts(doubled, starts: [(106, 101.5), nil], scale: 2)[0]
                == .move(OutlinePoint(x: 212, y: 203)))
        // More than half a unit away, or a contour count that does not match: unchanged.
        #expect(StaticGlyphOutliner.restoringImpliedStarts(commands, starts: [(106, 102.5), nil], scale: 1) == commands)
        #expect(StaticGlyphOutliner.restoringImpliedStarts(commands, starts: [(106, 101.5)], scale: 1) == commands)
    }
}
