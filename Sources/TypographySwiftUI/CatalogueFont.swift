// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI) && canImport(CoreText)
import SwiftUI
import Typography

extension Font {
    /// A face of Swift-Fonts for `Text`, without installing or registering it.
    ///
    /// ```swift
    /// let face = try FaceResolver.bundled().outlineFace(FaceRequest(.selector("sans.source"), size: 17))
    /// Text("Diagram").font(try Font(face, size: 17))
    /// ```
    ///
    /// The size is fixed: it doesn't follow Dynamic Type. Loading checks the font file, so make
    /// the font once and not in every `body`.
    public init(_ face: OutlineFace, size: Double) throws {
        self.init(try face.coreTextFont(size: size))
    }
}
#endif
