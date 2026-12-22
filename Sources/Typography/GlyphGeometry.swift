// SPDX-License-Identifier: Apache-2.0
// CT-T01I: public glyph geometry for downstream renderers (Swift-Typography-Graphics
// native provider, galleries). Exact-face glyph lookup, shaped positions and detached
// contours in font units. Candidate API: names may change before a qualified release.
// No backend handle, file path, URL or mutable font data leaves this file.
import Foundation
import TypographyOpenTypeCore
import Fonts

/// Font design units, baseline y-up.
public struct GlyphPoint: Hashable, Sendable {
    public let x: Double
    public let y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

/// One element of a glyph contour, in font units, y-up. Each contour starts with
/// `move` and ends with `close`. Quadratic segments stay quadratic (TrueType),
/// cubic segments stay cubic (CFF); nothing is converted or flattened.
public enum GlyphPathElement: Hashable, Sendable {
    case move(GlyphPoint)
    case line(GlyphPoint)
    case quadratic(control: GlyphPoint, end: GlyphPoint)
    case cubic(control1: GlyphPoint, control2: GlyphPoint, end: GlyphPoint)
    case close
}

/// Tight ink bounds of the outline including curve extrema, in font units.
public struct GlyphBounds: Hashable, Sendable {
    public let minX: Double
    public let minY: Double
    public let maxX: Double
    public let maxY: Double
    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX; self.minY = minY; self.maxX = maxX; self.maxY = maxY
    }
}

/// The outline of one glyph of the exact face. An empty `path` with `bounds == nil`
/// is a zero-ink glyph (for example a space), not a missing glyph.
public struct GlyphOutline: Hashable, Sendable {
    public let glyphID: UInt16
    /// Horizontal advance in font units: `hmtx`, or for a named instance the backend's HVAR-applied value.
    public let advance: Double
    public let bounds: GlyphBounds?
    /// The box around every point of `path`, on-curve and control points alike, in
    /// font units: the control box of FreeType's `FT_Outline_Get_CBox`, which CoreText
    /// reports as ink for CFF faces. Nil for a zero-ink glyph.
    public let controlBounds: GlyphBounds?
    public let path: [GlyphPathElement]
}

/// Raw face metrics in font units: `hhea` ascender/descender/line gap, `OS/2`
/// x-height and cap height (nil when absent or not positive). Not a line-height policy.
public struct FontUnitMetrics: Hashable, Sendable {
    public let unitsPerEm: Int
    public let ascender: Double
    public let descender: Double
    public let lineGap: Double
    public let xHeight: Double?
    public let capHeight: Double?
}

/// One shaped glyph, font units, relative to the pen position (HarfBuzz convention).
public struct ShapedGlyph: Hashable, Sendable {
    public let glyphID: UInt16
    /// UTF-8 byte offset of the cluster start in the run text, always at a scalar boundary.
    public let cluster: Int
    /// UTF-16 range of the cluster in the run text.
    public let utf16Range: Range<Int>
    public let xAdvance: Double
    public let yAdvance: Double
    public let xOffset: Double
    public let yOffset: Double
}

/// A single left-to-right run shaped by the platform backend in the exact face.
public struct ShapedGlyphRun: Hashable, Sendable {
    public let text: String
    public let script: TextScript
    public let backend: TextShapingBackendName
    public let glyphs: [ShapedGlyph]
    /// Sum of advances, font units.
    public let advance: Double
}

/// Typed geometry outcomes. None falls back to another face, glyph or platform font.
public enum GlyphGeometryError: Error, Hashable, Sendable {
    case selection(FaceSelectionError)
    /// Not a lowercase 64-digit hex SHA-256.
    case invalidIdentity(String)
    /// The family resolved, but none of its static runtime faces has this exact SHA-256 and face index.
    case identityNotInFamily(familyID: String, sha256: String, faceIndex: UInt32)
    /// The face's cmap does not map this scalar (nominal lookup; no fallback, no normalization).
    case unmappedScalar(UInt32)
    /// Zero (`.notdef`) or beyond the face's glyph count.
    case invalidGlyphID(UInt16)
    /// Colour, bitmap or SVG artwork, or an outline the backend cannot express as contours.
    case unsupportedOutline(UInt16)
    case shaping(TextMeasurementError)
    /// The backend answered inconsistently with the verified face.
    case backendFailure
}

/// A verified exact face that answers glyph lookups, outlines and shaping in
/// font units. Value type; holds verified immutable bytes, no backend handles.
public struct OutlineFace: Sendable {
    /// Identity and catalogue provenance. `sizePoints` is the internal shaping em
    /// (normally `unitsPerEm`); geometry below is always in font units.
    public let face: ResolvedFace
    /// Best family / style names from the face's own `name` table.
    public let familyName: String?
    public let styleName: String?
    public let metrics: FontUnitMetrics

    let selected: SelectedStaticFace

    init(_ selected: SelectedStaticFace) {
        self.selected = selected
        face = ResolvedFace(selected, query: selected.publicQuery)
        let raw = selected.face.raw
        familyName = raw.familyName
        styleName = raw.styleName
        metrics = FontUnitMetrics(unitsPerEm: selected.identity.unitsPerEm, ascender: Double(raw.ascender),
                                  descender: Double(raw.descender), lineGap: Double(raw.lineGap),
                                  xHeight: selected.face.unvariedXHeight.flatMap { $0 > 0 ? Double($0) : nil },
                                  capHeight: selected.face.unvariedCapHeight.flatMap { $0 > 0 ? Double($0) : nil })
    }

    /// Nominal cmap lookup in this exact face; nil when the scalar is unmapped.
    public func glyphID(for scalar: Unicode.Scalar) -> UInt16? {
        guard let id = try? selected.face.raw.glyph(for: scalar.value), id > 0 else { return nil }
        return id
    }

    /// Outline of the nominal glyph for `scalar`.
    public func outline(for scalar: Unicode.Scalar) throws(GlyphGeometryError) -> GlyphOutline {
        guard let id = glyphID(for: scalar) else { throw .unmappedScalar(scalar.value) }
        return try outline(glyph: id)
    }

    /// Outline of one glyph ID, font units, y-up.
    public func outline(glyph id: UInt16) throws(GlyphGeometryError) -> GlyphOutline {
        try outlines(glyphs: [id])[0]
    }

    /// The box the face stores for a TrueType glyph (its `glyf` header), in font units,
    /// which CoreText reports as the glyph's ink. Nil for CFF faces, named instances of a
    /// variable face, glyphs without contours, invalid glyph IDs and damaged data.
    public func storedBounds(glyph id: UInt16) -> GlyphBounds? {
        guard selected.face.instance == nil, let box = selected.face.raw.sfnt.storedGlyphBox(glyph: id) else { return nil }
        return GlyphBounds(minX: Double(box.xMin), minY: Double(box.yMin), maxX: Double(box.xMax), maxY: Double(box.yMax))
    }

    /// Outlines for several glyph IDs from one backend face (order kept, duplicates allowed).
    public func outlines(glyphs ids: [UInt16]) throws(GlyphGeometryError) -> [GlyphOutline] {
        let face = selected.face
        guard ids.count <= 1024 else { throw .backendFailure }
        for id in ids where id == 0 || Int(id) >= face.identity.glyphCount { throw .invalidGlyphID(id) }
        let excluded = Set(["COLR", "CBDT", "CBLC", "sbix", "SVG ", "EBDT", "EBLC"])
        if let first = ids.first, face.raw.sfnt.tables.contains(where: { excluded.contains($0.tag) }) {
            throw .unsupportedOutline(first)
        }
        return try contours(glyphs: ids, limit: 100_000, exact: face.instance?.isExplicit ?? false)
    }

    /// Outlines of checked glyph IDs, whatever colour tables the face has besides.
    /// `limit` bounds the path elements of all distinct glyphs together. `exact` reads
    /// TrueType contours from the font tables (`TrueTypeOutlineReader`), unrounded and the
    /// same on every platform, instead of asking the backend.
    func contours(glyphs ids: [UInt16], limit: Int, exact: Bool) throws(GlyphGeometryError) -> [GlyphOutline] {
        let face = selected.face
        let unitsPerEm = Double(face.identity.unitsPerEm)
        var current: UInt16 = ids.first ?? 0
        do {
            // hmtx holds the default instance; a named instance takes its advances from the backend.
            var instanceAdvances = face.instance == nil ? [:] : try GlyphGeometryBackend.instanceAdvances(face, glyphs: ids)
            // Whole units, as in shaped runs; CoreText reports the unrounded variation.
            if face.instance?.isExplicit == true { instanceAdvances = instanceAdvances.mapValues { $0.rounded() } }
            let advances = instanceAdvances
            return try GlyphGeometryBackend.withContourLoader(face, size: unitsPerEm, exact: exact) { load in
                var cache: [UInt16: GlyphOutline] = [:], total = 0
                return try ids.map { id in
                    current = id
                    if let hit = cache[id] { return hit }
                    let contour = try load(id)
                    total += contour.commands.count
                    guard total <= limit else { throw StaticOutlineError.limitExceeded }
                    let path = GlyphGeometryBackend.canonical(contour, exact: exact && face.raw.sfnt.outlineFormat == "glyf")
                    let outline = GlyphOutline(glyphID: id, advance: try advances[id] ?? Double(face.raw.advance(for: id)),
                                               bounds: GlyphGeometryBackend.inkBounds(path),
                                               controlBounds: GlyphGeometryBackend.controlBounds(path), path: path)
                    cache[id] = outline
                    return outline
                }
            }
        } catch StaticOutlineError.unsupportedOutline {
            throw .unsupportedOutline(current)
        } catch {
            throw .backendFailure
        }
    }

    /// Shape one run of `text` in this face with the platform backend
    /// (CoreText on Apple, HarfBuzz on Linux) and report positions in font units.
    public func shape(_ text: String, script: TextScript) throws(GlyphGeometryError) -> ShapedGlyphRun {
        let run: StaticShapedRun
        do { run = try selected.shape(text, script: script.internalScript) }
        catch let error as StaticTextError {
            switch error {
            case .unsupportedScalar(let s): throw .shaping(.unsupportedScalar(s))
            case .missingGlyph(let s): throw .shaping(.missingGlyph(s))
            case .unsupportedParameters: throw .shaping(.unsupportedRequest)
            default: throw .shaping(.backendFailure)
            }
        } catch { throw .shaping(.backendFailure) }
        return try fontUnitRun(run, script: script)
    }

    /// A backend run in font units, with UTF-8 clusters and offsets relative to the pen.
    func fontUnitRun(_ run: StaticShapedRun, script: TextScript) throws(GlyphGeometryError) -> ShapedGlyphRun {
        let text = run.text
        let toUnits = Double(run.face.unitsPerEm) / run.sizePoints
        var utf8At: [Int: Int] = [:], u16 = 0, u8 = 0
        for scalar in text.unicodeScalars {
            utf8At[u16] = u8
            u16 += scalar.utf16.count
            u8 += scalar.utf8.count
        }
        var pen = 0.0, penY = 0.0
        var glyphs: [ShapedGlyph] = []
        for g in run.glyphs {
            guard let cluster = utf8At[g.utf16Range.lowerBound] else { throw .backendFailure }
            glyphs.append(ShapedGlyph(glyphID: g.id, cluster: cluster, utf16Range: g.utf16Range,
                                      xAdvance: g.advanceX * toUnits, yAdvance: g.advanceY * toUnits,
                                      xOffset: (g.x - pen) * toUnits, yOffset: (g.y - penY) * toUnits))
            pen += g.advanceX
            penY += g.advanceY
        }
        return ShapedGlyphRun(text: text, script: script,
                              backend: run.backend == .coreText ? .coreText : .harfBuzzFreeType,
                              glyphs: glyphs, advance: run.width * toUnits)
    }
}

extension FaceResolver {
    /// The exact face for a style request, for geometry. Features in the request
    /// apply to `shape`; outlines are those of the face's default glyphs.
    public func outlineFace(_ request: FaceRequest) throws(FaceSelectionError) -> OutlineFace {
        let selected = try selectFace(request)
        let em = Double(min(selected.identity.unitsPerEm, 4096))
        guard let parameters = try? TextRunParameters(weight: selected.parameters.weight, slope: selected.parameters.slope,
                                                      size: em, unit: .point, features: selected.parameters.features)
        else { throw .invalidProvider("face metrics out of range for \(selected.faceID)") }
        return OutlineFace(selected.with(parameters))
    }

    /// The face of the family named by `query` whose bytes hash to exactly `sha256`
    /// at `faceIndex`. This is how a pinned specimen or snapshot identity is honoured:
    /// a different cut, style or file is an error, never a substitute.
    ///
    /// A variable face is served at a named instance: at `weight` when given, otherwise at
    /// the face's own OS/2 weight (its default instance). A weight without a named
    /// instance is refused. For a static face, `weight` must be the face's own weight.
    /// `resourceKind` nil accepts the family's own kind (the bytes are pinned already);
    /// a given kind must match it.
    public func outlineFace(_ query: FontQuery, sha256: String, faceIndex: UInt32 = 0, weight: Int? = nil,
                            resourceKind: FontResourceKind? = nil) throws(GlyphGeometryError) -> OutlineFace {
        guard sha256.utf8.count == 64,
              sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw .invalidIdentity(sha256)
        }
        let found: SelectedStaticFace?
        do {
            found = try StaticFaceSelector.selectExact(query.internalQuery, resourceKind: resourceKind, sha256: sha256,
                                                       faceIndex: faceIndex, weight: weight, from: catalogProvider)
        } catch {
            throw .selection(FaceSelectionError(error, query: query))
        }
        guard let found else {
            let family: String
            switch catalogProvider.lookup(query.internalQuery) {
            case .runtime(let f): family = f.familyID
            default: family = ""
            }
            throw .identityNotInFamily(familyID: family, sha256: sha256, faceIndex: faceIndex)
        }
        return OutlineFace(found)
    }
}

extension SelectedStaticFace {
    var publicQuery: FontQuery {
        switch query {
        case .selector(let s): .selector(s)
        case .familyID(let id): .familyID(id)
        }
    }
    func with(_ parameters: TextRunParameters, face: VerifiedStaticFace? = nil) -> SelectedStaticFace {
        SelectedStaticFace(query: query, familyID: familyID, canonicalSelector: canonicalSelector,
                           familyVersion: familyVersion, faceID: faceID, resourcePath: resourcePath,
                           face: face ?? self.face, parameters: parameters)
    }
}

extension GlyphContour {
    /// TrueType points as segments, started and closed as FreeType's `FT_Outline_Decompose`
    /// does: at the first point, else at an on-curve last point, else at their midpoint.
    init(tracing contours: [TrueTypeOutlineReader.Contour], scale: Double) throws {
        var commands: [GlyphContourCommand] = []
        for contour in contours {
            guard let first = contour.first, let last = contour.last else { continue }
            func at(_ p: TrueTypeOutlineReader.Point) -> OutlinePoint { .init(x: p.x * scale, y: p.y * scale) }
            func middle(_ a: TrueTypeOutlineReader.Point, _ b: TrueTypeOutlineReader.Point) -> OutlinePoint {
                .init(x: (a.x + b.x) / 2 * scale, y: (a.y + b.y) / 2 * scale)
            }
            var points = contour[...]
            let start: OutlinePoint
            if first.onCurve { start = at(first); points = points.dropFirst() }
            else if last.onCurve { start = at(last); points = points.dropLast() }
            else { start = middle(first, last) }
            commands.append(.move(start))
            var control: TrueTypeOutlineReader.Point?
            for p in points {
                switch (control, p.onCurve) {
                case (nil, true): commands.append(.line(at(p)))
                case (nil, false): control = p
                case (let c?, true): commands.append(.quad(control: at(c), end: at(p))); control = nil
                case (let c?, false): commands.append(.quad(control: at(c), end: middle(c, p))); control = p
                }
            }
            commands.append(control.map { .quad(control: at($0), end: start) } ?? .line(start))
            commands.append(.close)
        }
        try self.init(commands)
    }
}

enum GlyphGeometryBackend {
    static func instanceAdvances(_ face: VerifiedStaticFace, glyphs: [UInt16]) throws -> [UInt16: Double] {
        #if canImport(CoreText) && canImport(CoreGraphics)
        try StaticGlyphOutliner.coreTextInstanceAdvances(face, glyphs: glyphs)
        #elseif os(Linux)
        try StaticGlyphOutliner.freeTypeInstanceAdvances(face, glyphs: glyphs)
        #else
        throw StaticTextError.backendUnavailable
        #endif
    }

    static func withContourLoader<T>(_ face: VerifiedStaticFace, size: Double, exact: Bool = false,
                                     _ body: ((UInt16) throws -> GlyphContour) throws -> T) throws -> T {
        if exact, face.raw.sfnt.outlineFormat == "glyf" {
            let location = try face.instance.map {
                try OpenTypeNormalizedLocation($0.coordinates.map(\.value), axes: face.raw.variations?.axes ?? [], sfnt: face.raw.sfnt)
            }
            let reader = try TrueTypeOutlineReader(face.raw.sfnt, location: location)
            let scale = size / Double(face.identity.unitsPerEm)
            return try body { try GlyphContour(tracing: reader.contours(of: $0), scale: scale) }
        }
        #if canImport(CoreText) && canImport(CoreGraphics)
        return try StaticGlyphOutliner.withCoreTextContourLoader(face, size: size, body)
        #elseif os(Linux)
        return try StaticGlyphOutliner.withFreeTypeContourLoader(face, size: size, body)
        #else
        throw StaticTextError.backendUnavailable
        #endif
    }

    /// One canonical contour form for every backend: a final straight segment that
    /// only returns to the contour's start is implied by `close` and dropped, as
    /// FontTools pens report it. Everything else is kept as the backend reports it;
    /// `exact` contours come from the font tables and need no restored coordinates.
    static func canonical(_ contour: GlyphContour, exact: Bool = false) -> [GlyphPathElement] {
        #if canImport(CoreText) && canImport(CoreGraphics)
        let restore = !exact
        #else
        let restore = false
        #endif
        func p(_ o: OutlinePoint) -> GlyphPoint {
            let x = restore ? fontUnitGrid(o.x) : o.x, y = restore ? fontUnitGrid(o.y) : o.y
            return GlyphPoint(x: x == 0 ? 0 : x, y: y == 0 ? 0 : y)
        }
        var out: [GlyphPathElement] = []
        var start: GlyphPoint?
        for command in contour.commands {
            switch command {
            case .move(let a): start = p(a); out.append(.move(p(a)))
            case .line(let a): out.append(.line(p(a)))
            case .quad(let c, let e): out.append(.quadratic(control: p(c), end: p(e)))
            case .cubic(let a, let b, let e): out.append(.cubic(control1: p(a), control2: p(b), end: p(e)))
            case .close:
                if case .line(let last)? = out.last, last == start, out.count >= 2 {
                    if case .move = out[out.count - 2] {} else { out.removeLast() }
                }
                out.append(.close)
            }
        }
        return out
    }

    /// CoreText applies a CFF face's FontMatrix in reduced precision: Cascadia Mono
    /// (FontMatrix 0.00048828, 2048 units per em) comes back scaled by 1 − 2⁻¹⁹, so 1155
    /// reads 1154.9978. A coordinate within 2⁻¹⁸ (relative) of a whole font unit is restored
    /// to it; small coordinates also to the 1/64 grid while that tolerance stays below 1/256
    /// unit, so the grids cannot be confused. Anything else is kept as reported. FreeType
    /// reads unscaled units and needs no correction.
    static func fontUnitGrid(_ v: Double) -> Double {
        let tolerance = abs(v) * 0x1p-18 + 1e-9
        let whole = v.rounded()
        if abs(v - whole) <= tolerance { return whole }
        let fine = (v * 64).rounded() / 64
        return tolerance < 1.0 / 256 && abs(v - fine) <= tolerance ? fine : v
    }

    /// The box around every point of the path, control points included (FontTools `ControlBoundsPen`).
    static func controlBounds(_ path: [GlyphPathElement]) -> GlyphBounds? {
        var points: [GlyphPoint] = []
        for element in path {
            switch element {
            case .move(let a), .line(let a): points.append(a)
            case .quadratic(let c, let e): points += [c, e]
            case .cubic(let a, let b, let e): points += [a, b, e]
            case .close: break
            }
        }
        guard let first = points.first else { return nil }
        var box = (first.x, first.y, first.x, first.y)
        for p in points.dropFirst() {
            box = (Swift.min(box.0, p.x), Swift.min(box.1, p.y), Swift.max(box.2, p.x), Swift.max(box.3, p.y))
        }
        return GlyphBounds(minX: box.0, minY: box.1, maxX: box.2, maxY: box.3)
    }

    /// Ink bounds with exact quadratic and cubic extrema (FontTools `BoundsPen`).
    static func inkBounds(_ path: [GlyphPathElement]) -> GlyphBounds? {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        func add(_ x: Double, _ y: Double) {
            minX = Swift.min(minX, x); maxX = Swift.max(maxX, x)
            minY = Swift.min(minY, y); maxY = Swift.max(maxY, y)
        }
        func roots(_ a: Double, _ b: Double, _ c: Double) -> [Double] {
            // a t² + b t + c = 0 on (0, 1)
            var r: [Double] = []
            if abs(a) < 1e-12 { if abs(b) > 1e-12 { r.append(-c / b) } }
            else {
                let d = b * b - 4 * a * c
                if d >= 0 { let s = d.squareRoot(); r += [(-b + s) / (2 * a), (-b - s) / (2 * a)] }
            }
            return r.filter { $0 > 0 && $0 < 1 }
        }
        var cur = GlyphPoint(x: 0, y: 0)
        var any = false
        for element in path {
            switch element {
            case .move(let a), .line(let a):
                add(a.x, a.y); cur = a; any = true
            case .quadratic(let c, let e):
                add(e.x, e.y)
                for (p0, p1, p2, isX) in [(cur.x, c.x, e.x, true), (cur.y, c.y, e.y, false)] {
                    let den = p0 - 2 * p1 + p2
                    guard den != 0 else { continue }
                    let t = (p0 - p1) / den
                    guard t > 0, t < 1 else { continue }
                    let v = (1 - t) * (1 - t) * p0 + 2 * (1 - t) * t * p1 + t * t * p2
                    if isX { add(v, e.y) } else { add(e.x, v) }
                }
                cur = e
            case .cubic(let c1, let c2, let e):
                add(e.x, e.y)
                for (p0, p1, p2, p3, isX) in [(cur.x, c1.x, c2.x, e.x, true), (cur.y, c1.y, c2.y, e.y, false)] {
                    let a = 3 * (-p0 + 3 * p1 - 3 * p2 + p3), b = 6 * (p0 - 2 * p1 + p2), c = 3 * (p1 - p0)
                    for t in roots(a, b, c) {
                        let mt = 1 - t
                        let v = mt * mt * mt * p0 + 3 * mt * mt * t * p1 + 3 * mt * t * t * p2 + t * t * t * p3
                        if isX { add(v, e.y) } else { add(e.x, v) }
                    }
                }
                cur = e
            case .close:
                break
            }
        }
        return any ? GlyphBounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY) : nil
    }
}
