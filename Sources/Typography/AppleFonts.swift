// SPDX-License-Identifier: Apache-2.0
// The verified face as a font of the system's text APIs.
#if canImport(CoreText)
import CoreText

extension OutlineFace {
    /// This exact face as a Core Text font at `size` points, loaded from the face's own bytes.
    ///
    /// Nothing is registered with the system, so an app needs neither an installed font nor a
    /// `UIAppFonts` entry. A variable face keeps its coordinates at every size; automatic
    /// optical sizing is off. The font is checked against the face, and a different one is an
    /// error. Core Text still takes glyphs that the face lacks from the system's fonts when it
    /// lays out a line; `glyphID(for:)` tells whether the face has one.
    ///
    /// The font file stays in memory from the first call on. Each call checks the font again. Keep the result where it is needed often.
    public func coreTextFont(size: Double) throws(GlyphGeometryError) -> CTFont {
        guard size.isFinite, size > 0 else { throw .backendFailure }
        do { return try verifiedCoreTextFont(selected.face, size: size) } catch { throw .backendFailure }
    }
}
#endif
