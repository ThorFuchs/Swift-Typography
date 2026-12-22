// Temporary probe: how CoreText scales font units to points (not for merge).
#if canImport(CoreText)
import CoreText
import Foundation
import Testing
@testable import Typography

struct CoreTextScaleProbe {
    @Test func probe() throws {
        for family in ["ibm-plex-sans", "source-sans-3"] {
            let face = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID(family), weight: 400, size: 12))
            let bytes = face.selected.face.bytes
            let descriptors = CTFontManagerCreateFontDescriptorsFromData(bytes as CFData) as! [CTFontDescriptor]
            let upem = Double(face.face.unitsPerEm)
            var tally: [String: Int] = [:]
            func vote(_ name: String, _ ct: Double, _ cands: [(String, Double)]) {
                let hits = cands.filter { $0.1 == ct }.map(\.0)
                for h in hits { tally["\(name):\(h)", default: 0] += 1 }
                tally["\(name):total", default: 0] += 1
                if hits.isEmpty { print("PROBE miss \(family) \(name) ct=\(ct) cands=\(cands)") }
            }
            for size in [8.0, 10.0, 12.0, 14.4, 16.0, 17.28, 20.0, 24.0, 7.0, 5.0] {
                let font = CTFontCreateWithFontDescriptor(descriptors[0], size, nil)
                let m = face.metrics
                for (name, u, ct) in [("asc", m.ascender, Double(CTFontGetAscent(font))),
                                      ("desc", -m.descender, Double(CTFontGetDescent(font))),
                                      ("xh", m.xHeight ?? 0, Double(CTFontGetXHeight(font)))] {
                    vote(name, ct, [("u*(s/e)", u * (size / upem)), ("u/e*s", u / upem * size), ("u*s/e", u * size / upem),
                                    ("s*(u/e)", size * (u / upem))])
                }
                for text in ["n terms", "emf", "charge", "Ab+12 xyz", "office WAVE"] {
                    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text,
                        attributes: [kCTFontAttributeName as NSAttributedString.Key: font]))
                    let run = (CTLineGetGlyphRuns(line) as! [CTRun])[0]
                    let n = CTRunGetGlyphCount(run)
                    var pos = [CGPoint](repeating: .zero, count: n), adv = [CGSize](repeating: .zero, count: n)
                    CTRunGetPositions(run, CFRange(), &pos); CTRunGetAdvances(run, CFRange(), &adv)
                    let shaped = try face.shape(text, script: .automatic)
                    let sc = size / upem
                    var penU = 0.0, penP = 0.0, penP2 = 0.0
                    for i in 0..<n {
                        let g = shaped.glyphs[i]
                        vote("x", Double(pos[i].x), [("sumU*sc", (penU + g.xOffset) * sc), ("sum(u*sc)", penP + g.xOffset * sc),
                                                      ("sum(u/e*s)", penP2 + g.xOffset / upem * size)])
                        vote("adv", Double(adv[i].width), [("u*sc", g.xAdvance * sc), ("u/e*s", g.xAdvance / upem * size), ("u*s/e", g.xAdvance * size / upem)])
                        penU += g.xAdvance; penP += g.xAdvance * sc; penP2 += g.xAdvance / upem * size
                    }
                    vote("width", CTLineGetTypographicBounds(line, nil, nil, nil),
                         [("sumU*sc", penU * sc), ("sum(u*sc)", penP), ("sum(u/e*s)", penP2), ("runAdv*sc", shaped.advance * sc)])
                }
            }
            for (k, v) in tally.sorted(by: { $0.key < $1.key }) { print("PROBE \(family) \(k) \(v)") }
        }
    }
}
#endif
