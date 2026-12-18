// SPDX-License-Identifier: Apache-2.0
import Foundation
import Fonts

/// A face of a vendored font family, as design tokens name it.
public struct FontReference: Hashable, Sendable, Codable {
    /// The family id in Swift-Fonts' manifest.
    public var family: String
    /// The CSS weight, 1–1000.
    public var weight: Int
    public var italic: Bool

    public init(family: String, weight: Int = 400, italic: Bool = false) {
        self.family = family
        self.weight = weight
        self.italic = italic
    }
}

public enum TypographyError: Error, Equatable, Sendable {
    case unknownFamily(String)
}

extension FontReference {
    /// The vendored family this reference names.
    public func asset() throws -> FontFamilyAsset {
        guard let family = try FontLibrary.family(id: family) else { throw TypographyError.unknownFamily(family) }
        return family
    }
}
