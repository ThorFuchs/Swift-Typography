// SPDX-License-Identifier: Apache-2.0
// Resolves the faces of the four shared gallery requests by exact identity and prints,
// per request, the face, glyph IDs, advances and ink bounds in font units, and an SVG
// path for the anatomy glyph. Exits non-zero on any mismatch or failure.
import Typography

struct GalleryRequest {
    let name: String
    let query: FontQuery
    let sha256: String
    let scalars: [Unicode.Scalar]
}

let grid: [Unicode.Scalar] = ["A", "g", "\u{E4}", "\u{3B1}", "0", "O", "1", "l"]
let requests = [
    GalleryRequest(name: "source-sans-3-anatomy", query: .selector("sans.source"),
                   sha256: "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6", scalars: ["g"]),
    GalleryRequest(name: "source-sans-3-grid", query: .selector("sans.source"),
                   sha256: "08df266400933d3178d081a45f94a08814c3e55b4b7dd2e0ff69cb1329f13ab6", scalars: grid),
    GalleryRequest(name: "cascadia-mono-anatomy", query: .selector("mono.default"),
                   sha256: "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1", scalars: ["g"]),
    GalleryRequest(name: "cascadia-mono-grid", query: .selector("mono.default"),
                   sha256: "7498d9174e5d41203ed3025415ee5a19069f4bb87b06828596991e4c8ced67d1", scalars: grid),
]

func n(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
func svg(_ path: [GlyphPathElement]) -> String {
    path.map {
        switch $0 {
        case .move(let p): "M\(n(p.x)) \(n(p.y))"
        case .line(let p): "L\(n(p.x)) \(n(p.y))"
        case .quadratic(let c, let e): "Q\(n(c.x)) \(n(c.y)) \(n(e.x)) \(n(e.y))"
        case .cubic(let a, let b, let e): "C\(n(a.x)) \(n(a.y)) \(n(b.x)) \(n(b.y)) \(n(e.x)) \(n(e.y))"
        case .close: "Z"
        }
    }.joined(separator: " ")
}

var failed = false
do {
    let resolver = try FaceResolver.bundled()
    for request in requests {
        let face = try resolver.outlineFace(request.query, sha256: request.sha256)
        print("\(request.name): \(face.face.faceID) \(face.face.sha256)#\(face.face.faceIndex) upm=\(face.metrics.unitsPerEm)")
        for scalar in request.scalars {
            let o = try face.outline(for: scalar)
            let b = o.bounds.map { "[\(n($0.minX)) \(n($0.minY)) \(n($0.maxX)) \(n($0.maxY))]" } ?? "none"
            print("  U+\(String(scalar.value, radix: 16, uppercase: true)) gid=\(o.glyphID) advance=\(n(o.advance)) bounds=\(b) commands=\(o.path.count)")
        }
        if request.scalars == ["g"] { print("  path: \(svg(try face.outline(for: "g").path).prefix(120))…") }
    }
    // A wrong identity must fail, never resolve to another face.
    do {
        _ = try resolver.outlineFace(.selector("sans.source"), sha256: requests[2].sha256)
        print("FAIL: wrong identity resolved"); failed = true
    } catch GlyphGeometryError.identityNotInFamily {
        print("wrong identity: identityNotInFamily (expected)")
    }
} catch {
    print("FAIL: \(error)"); failed = true
}
if failed { fatalError("public geometry client failed") }
