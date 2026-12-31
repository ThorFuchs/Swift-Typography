// SPDX-License-Identifier: Apache-2.0
import Foundation
import Fonts

extension FaceResolver {
    /// The catalogue family that a style sheet means with `name`, such as `Source Sans 3`: its
    /// display name, selector or family ID, whatever the case. `Source Han Sans` finds the entry
    /// `Adobe Source Han Sans`, because the font file has the name without Adobe. Nil for an unknown name.
    ///
    /// A family whose pack the app doesn't link is found too; resolving it reports the pack.
    public func query(familyNamed name: String) -> FontQuery? {
        let wanted = name.lowercased()
        let entries = catalogProvider.catalog.entries
        let entry = entries.first {
            $0.displayName.lowercased() == wanted || $0.selector.rawValue == wanted || $0.familyID.rawValue == wanted
        } ?? entries.first { $0.displayName.lowercased() == "adobe " + wanted }
        return entry.map { .familyID($0.familyID.rawValue) }
    }
}

extension OutlineFace {
    /// The verified bytes of the font file, for renderers that take fonts as data, such as Swift-VectorKit.
    public var fontData: Data { selected.face.bytes }
}
