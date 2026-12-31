// SPDX-License-Identifier: Apache-2.0
import Foundation
import Synchronization
#if canImport(CoreText)
import CoreText
#endif

/// A font with others behind it for the characters that it lacks, such as Japanese in Inter.
///
/// Whoever measures, draws and exports a text uses the same list, so that all three take the same
/// font for the same character. The rest of this package never replaces a font; here the caller asks for it.
/// A fallback is loaded when a text needs it, because fonts for Chinese and Japanese are large.
public final class FontStack: Sendable {
    /// Arabic, Hebrew, signs such as `⚭`, then Chinese, Japanese and Korean in Japanese forms. The last one has 20 MB,
    /// so it is asked last. Libertinus needs the product `FontPackSans` of Swift-Fonts, the others `FontPackLanguage`.
    public static let defaultFallbacks: [FontQuery] = [
        .familyID("ibm-plex-sans-arabic"), .familyID("ibm-plex-sans-hebrew"), .familyID("libertinus-sans"), .familyID("adobe-source-han-sans"),
    ]

    /// A part of a text in one font.
    public struct Run: Sendable {
        public let text: String
        public let face: OutlineFace
    }

    public let base: OutlineFace
    private let load: [@Sendable () -> OutlineFace?]
    /// Nil for one that isn't loaded yet, `.some(nil)` for one that can't be.
    private let loaded: Mutex<[OutlineFace??]>

    fileprivate init(base: OutlineFace, fallbacks: [@Sendable () -> OutlineFace?]) {
        self.base = base
        load = fallbacks
        loaded = Mutex(Array(repeating: .none, count: fallbacks.count))
    }

    /// The font of the request and the fallbacks that these texts need, in the order of the list.
    /// A renderer such as Swift-VectorKit takes the ``OutlineFace/fontData`` of all of them.
    public func faces(for texts: some Sequence<String>) -> [OutlineFace] {
        var used = Set<Int>()
        for character in Set(texts.joined()) { used.insert(face(for: character).index) }
        used.remove(-1)
        return [base] + used.sorted().compactMap(fallback)
    }

    private func fallback(_ index: Int) -> OutlineFace? {
        loaded.withLock { faces in
            if let known = faces[index] { return known }
            let face = load[index]()
            faces[index] = .some(face)
            return face
        }
    }

    /// The first font that has the character, or the base if none has it.
    private func face(for character: Character) -> (index: Int, face: OutlineFace) {
        func has(_ face: OutlineFace) -> Bool {
            character.unicodeScalars.allSatisfy { $0.properties.isDefaultIgnorableCodePoint || $0.properties.isWhitespace || face.glyphID(for: $0) != nil }
        }
        if has(base) { return (-1, base) }
        for index in load.indices { if let face = fallback(index), has(face) { return (index, face) } }
        return (-1, base)
    }

    /// The text in parts of one font each, in its own order.
    public func runs(in text: String) -> [Run] {
        var runs: [Run] = [], last: Int?
        for character in text {
            let (index, face) = face(for: character)
            if index == last, let run = runs.popLast() {
                runs.append(.init(text: run.text + String(character), face: face))
            } else {
                runs.append(.init(text: String(character), face: face))
            }
            last = index
        }
        return runs
    }

    /// The width of one line in points, also for text from right to left. Throws for a character that no font has.
    public func width(of text: String, size: Double) throws(GlyphGeometryError) -> Double {
        var width = 0.0
        for run in runs(in: text) {
            width += try run.face.advance(of: run.text) * size / Double(run.face.metrics.unitsPerEm)
        }
        return width
    }
}

extension OutlineFace {
    /// The advance of a run in font units. Unlike `shape`, it takes a run from right to left too.
    fileprivate func advance(of text: String) throws(GlyphGeometryError) -> Double {
        // Hebrew to Arabic Extended-A, and their presentation forms.
        let isRightToLeft = text.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) || (0xFB1D...0xFDFF).contains($0.value) || (0xFE70...0xFEFE).contains($0.value) }
        guard isRightToLeft else { return try shape(text, script: .automatic).advance }
        for scalar in text.unicodeScalars where glyphID(for: scalar) == nil && !scalar.properties.isDefaultIgnorableCodePoint {
            throw .shaping(.missingGlyph(scalar.value))
        }
        do { return try StaticTextShaper.advanceInAnyDirection(text, face: selected.face) } catch { throw .shaping(.backendFailure) }
    }
}

extension StaticTextShaper {
    fileprivate static func advanceInAnyDirection(_ text: String, face: VerifiedStaticFace) throws -> Double {
        let size = Double(face.identity.unitsPerEm)
        #if canImport(CoreText)
        let font = try verifiedCoreTextFont(face, size: size)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
        // Every glyph has to come from this face, not from one that the system puts in its place.
        for case let run as CTRun in CTLineGetGlyphRuns(line) as NSArray {
            guard let used = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName], CFEqual(used as CFTypeRef, font) else { throw StaticTextError.substitutedFace }
        }
        return CTLineGetTypographicBounds(line, nil, nil, nil)
        #elseif os(Linux)
        return try shapeHarfBuzz(text, face: face, size: size, script: .automatic, anyDirection: true).1
        #else
        throw StaticTextError.backendUnavailable
        #endif
    }
}

extension FaceResolver {
    /// The face of the request with fallbacks. A fallback whose pack the app doesn't link is left out.
    public func fontStack(_ request: FaceRequest, fallbacks: [FontQuery] = FontStack.defaultFallbacks) throws(FaceSelectionError) -> FontStack {
        let weight = request.weight, slope = request.slope
        return FontStack(base: try outlineFace(request), fallbacks: fallbacks.map { query in
            { @Sendable in try? self.nearestFace(query, weight: weight, slope: slope) }
        })
    }

    /// The face of a family that comes closest to a weight, upright if it has no italic. Of several regional
    /// cuts it takes the first one of the catalogue.
    public func nearestFace(_ query: FontQuery, weight: Int, slope: FontSlope = .upright) throws(FaceSelectionError) -> OutlineFace {
        let weights = [weight] + stride(from: 100, through: 900, by: 100).filter { $0 != weight }.sorted {
            let (a, b) = (abs($0 - weight), abs($1 - weight))
            // Of two equally close ones the lighter for text, the heavier for bold, as in CSS.
            return a == b ? ($0 < $1) == (weight <= 500) : a < b
        }
        var first: FaceSelectionError?
        for slope in slope == .upright ? [slope] : [slope, .upright] {
            for weight in weights {
                do {
                    return try face(query, weight: weight, slope: slope, name: nil)
                } catch {
                    first = first ?? error
                    switch error {
                    case .unavailableStyle: continue
                    case .ambiguousStyle(_, _, _, let faces):
                        guard let name = faces.first else { throw error }
                        return try face(query, weight: weight, slope: slope, name: name)
                    default: throw error
                    }
                }
            }
        }
        throw first ?? .unknown(query)
    }

    private func face(_ query: FontQuery, weight: Int, slope: FontSlope, name: String?) throws(FaceSelectionError) -> OutlineFace {
        let request: FaceRequest
        do { request = try FaceRequest(query, weight: weight, slope: slope, size: 12, face: name) } catch { throw .invalidProvider("invalid request") }
        return try outlineFace(request)
    }
}
