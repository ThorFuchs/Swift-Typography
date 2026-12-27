// SPDX-License-Identifier: Apache-2.0
// Paint operations of the packed colour faces. Expected values come from FontTools 4.69
// (COLR, CPAL) and HarfBuzz; Integration/ProfileClient compares far more glyphs.
import Foundation
import Testing
@testable import Typography

private func emoji(_ id: String) throws -> OutlineFace {
    try FaceResolver.bundled().outlineFace(FaceRequest(.familyID(id), size: 12, resourceKind: .emoji))
}
private func refusal(_ body: () throws(ColorGlyphError) -> GlyphPainting) -> ColorGlyphError? {
    do { _ = try body(); return nil } catch { return error }
}
private func color(_ r: UInt8, _ g: UInt8, _ b: UInt8, alpha: Double = 1) -> GlyphPaintColor {
    .init(paint: .color(GlyphColor(red: r, green: g, blue: b)), alpha: alpha)
}
private func fills(_ node: GlyphPaintNode) -> [GlyphFill] {
    switch node {
    case .layers(let children): children.flatMap(fills)
    case .fill(let fill): [fill]
    case .clip(_, let child), .clipBox(_, let child), .transform(_, let child): fills(child)
    case .composite(let source, _, let backdrop): fills(source) + fills(backdrop)
    }
}

struct GlyphPaintingTests {
    @Test func versionOneLayersWithTransforms() throws {
        let g = try emoji("fluent-flat").painting(for: "😀")
        #expect(g.glyphID == 1851 && g.advance == 1275 && g.hasColorRecord)
        #expect(g.clipBox == GlyphBounds(minX: 100, minY: -180, maxX: 1180, maxY: 880))
        guard case .layers(let layers) = g.root, layers.count == 7,
              case .clip(let face, .fill(.solid(let yellow))) = layers[0],
              case .transform(let move, .clip(let eye, _)) = layers[2] else { Issue.record("other operations"); return }
        #expect(face.glyphID == 8215 && !face.path.isEmpty && yellow == color(255, 176, 46))
        #expect(eye.glyphID == 8216 && move == GlyphTransform(xx: 1, yx: 0, xy: 0, yy: 1, dx: 412.5, dy: 0))
    }

    /// A flag: its stripes under a wave of light and shade.
    @Test func gradientsAndBlendModes() throws {
        let face = try emoji("blobmoji-2")
        let run = try face.shape("🇩🇪", script: .emoji, language: nil)
        #expect(run.glyphs.map(\.glyphID) == [4101])
        let g = try face.painting(glyph: 4101)
        guard case .composite(.composite(.fill(.linear(let start, _, let stops, .pad)), .sourceIn, _), .softLight, .layers(let stripes)) = g.root else {
            Issue.record("other operations"); return
        }
        #expect(start == GlyphPoint(x: 47, y: 790) && stripes.count == 4)
        #expect(stops == [.init(offset: 0, color: color(255, 255, 255, alpha: 0.5)), .init(offset: 0.5, color: color(128, 128, 128, alpha: 0.5)),
                          .init(offset: 1, color: color(0, 0, 0, alpha: 0.5))])
    }

    /// Glyph 3457 stores a gradient with one stop.
    @Test func everyGradientHasTwoStops() throws {
        let face = try emoji("blobmoji-2")
        for g in try face.paintings(glyphs: Array(3000...4000)) {
            for fill in g.root.map(fills) ?? [] {
                switch fill {
                case .solid: break
                case .linear(_, _, let stops, _), .radial(_, _, _, _, let stops, _), .sweep(_, _, _, let stops, _): #expect(stops.count > 1)
                }
            }
        }
    }

    /// The emblem of the Afghan flag is one outline with 13,667 points.
    @Test func theLargestOutlineIsRead() throws {
        #expect(try emoji("blobmoji-2").painting(glyph: 4045).root != nil)
    }

    @Test func versionZeroGivesTheSameLayersAsColorGlyph() throws {
        let face = try ColorLayerFixture.face(), old = try face.colorGlyph(for: "😀"), new = try face.painting(for: "😀")
        #expect(new.advance == old.advance && new.clipBox == nil && new.hasColorRecord)
        #expect(new.root == .layers(old.layers.map { .clip($0.outline, .fill(.solid(GlyphPaintColor(paint: $0.paint, alpha: 1)))) }))
        let space = try face.painting(for: " ")
        #expect(space.root == nil && !space.hasColorRecord && space.advance > 0)
    }

    @Test func refusalsAreTyped() throws {
        let face = try emoji("blobmoji-2"), bitmaps = try emoji("noto-3d-emoji")
        #expect(refusal { () throws(ColorGlyphError) in try face.painting(for: "\u{4E00}") } == .geometry(.unmappedScalar(0x4E00)))
        #expect(refusal { () throws(ColorGlyphError) in try face.painting(glyph: 0) } == .geometry(.invalidGlyphID(0)))
        #expect(refusal { () throws(ColorGlyphError) in try bitmaps.painting(for: "😀") } == .unsupportedFormat(formats: ["sbix"]))
    }
}
