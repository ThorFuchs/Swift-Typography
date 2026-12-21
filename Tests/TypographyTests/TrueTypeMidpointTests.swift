// SPDX-License-Identifier: Apache-2.0
// TrueType contours imply an on-curve point halfway between two off-curve points. It can
// lie on the half-unit grid and must be exact on every backend. FreeType's unscaled
// decomposition truncated it (95.5 → 95); CoreText kept it exact. Expected points are
// FontTools' (`RecordingPen` over IBM Plex Sans Condensed Bold, qCurveTo off-curve pairs).
import Foundation
import Testing
import Typography

@Test(arguments: [
    ("a", 297.0, 43.0, 227.0, -12.0, 262.0, 15.5),
    ("e", 160.0, -12.0, 31.0, 125.0, 95.5, 56.5),
    ("g", 479.0, -146.0, 420.0, -190.0, 449.5, -168.0),
    ("s", 296.0, 171.0, 275.0, 194.0, 285.5, 182.5),
    ("0", 207.0, -12.0, 117.0, 29.0, 162.0, 8.5),
])
func impliedOnCurvePointIsTheExactMidpoint(_ c: String, ax: Double, ay: Double, bx: Double, by: Double, mx: Double, my: Double) throws {
    let face = try FaceResolver.bundled().outlineFace(FaceRequest(.familyID("ibm-plex-sans-condensed"), weight: 700, size: 12))
    let path = try face.outline(for: c.unicodeScalars.first!).path
    var found = false
    for (first, second) in zip(path, path.dropFirst()) {
        guard case .quadratic(let c1, let end) = first, case .quadratic(let c2, _) = second,
              c1 == GlyphPoint(x: ax, y: ay), c2 == GlyphPoint(x: bx, y: by) else { continue }
        #expect(end == GlyphPoint(x: mx, y: my))
        found = true
    }
    #expect(found, "off-curve pair of \(c) not found")
}
