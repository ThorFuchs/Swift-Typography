// SPDX-License-Identifier: Apache-2.0
// CT-T01A: backend-independent request validation. Internal until the
// Swift-Fonts provider boundary is agreed. No catalog, font files, or defaults.

/// OpenType tags consist of exactly four printable ASCII bytes (case-sensitive).
struct OpenTypeRequestTag: Hashable, Sendable {
    let rawValue: String

    init(_ rawValue: String) throws {
        guard rawValue.utf8.count == 4,
              rawValue.utf8.allSatisfy({ (0x20...0x7E).contains($0) }) else {
            throw TextRequestValidationError.invalidTag(rawValue)
        }
        self.rawValue = rawValue
    }
}

enum TextRequestValidationError: Error, Equatable, Sendable {
    case invalidTag(String)
    case invalidWeight(Int)
    case invalidSize
    case invalidLetterSpacing
    case invalidAxisValue(OpenTypeRequestTag)
    case duplicateAxis(OpenTypeRequestTag)
    case duplicateFeature(OpenTypeRequestTag)
    case conflictingWeightAxis
}

enum RequestedFontSlope: Hashable, Sendable {
    case upright
    case italic
    case oblique
}

enum RequestSizeUnit: Sendable {
    case point
    case cssPixel
}

struct RequestedAxis: Hashable, Sendable {
    let tag: OpenTypeRequestTag
    let value: Double
}

struct RequestedFeature: Hashable, Sendable {
    let tag: OpenTypeRequestTag
    /// OpenType feature setting: zero disables, one enables, larger values
    /// may select alternates when supported by the selected face/backend.
    let value: UInt32
}

/// Syntactic request validation only; valid parameters can still be unsupported
/// by an exact face. Provider admission, axis ranges, feature support, glyph
/// coverage, fallback, shaping, and layout are deliberately separate gates.
struct TextRunParameters: Hashable, Sendable {
    let weight: Int
    let slope: RequestedFontSlope
    /// Physical points. CSS pixels convert using 72pt = 96 CSS px.
    let sizePoints: Double
    /// Additional spacing in points; negative tracking is allowed.
    let letterSpacingPoints: Double
    /// Canonical order by case-sensitive tag. Duplicates are errors, never last-wins.
    let axes: [RequestedAxis]
    let features: [RequestedFeature]

    init(
        weight: Int,
        slope: RequestedFontSlope,
        size: Double,
        unit: RequestSizeUnit,
        letterSpacingPoints: Double = 0,
        axes: [RequestedAxis] = [],
        features: [RequestedFeature] = []
    ) throws {
        guard (1...1000).contains(weight) else {
            throw TextRequestValidationError.invalidWeight(weight)
        }
        let points: Double
        switch unit {
        case .point:
            points = size
        case .cssPixel:
            points = size * 0.75
        }
        guard size.isFinite, size > 0, points.isFinite, points > 0 else {
            throw TextRequestValidationError.invalidSize
        }
        guard letterSpacingPoints.isFinite else {
            throw TextRequestValidationError.invalidLetterSpacing
        }
        var axisTags = Set<OpenTypeRequestTag>()
        for axis in axes {
            guard axis.value.isFinite else {
                throw TextRequestValidationError.invalidAxisValue(axis.tag)
            }
            guard axisTags.insert(axis.tag).inserted else {
                throw TextRequestValidationError.duplicateAxis(axis.tag)
            }
            if axis.tag.rawValue == "wght", axis.value != Double(weight) {
                throw TextRequestValidationError.conflictingWeightAxis
            }
        }
        var featureTags = Set<OpenTypeRequestTag>()
        for feature in features {
            guard featureTags.insert(feature.tag).inserted else {
                throw TextRequestValidationError.duplicateFeature(feature.tag)
            }
        }
        self.weight = weight
        self.slope = slope
        self.sizePoints = points
        self.letterSpacingPoints = letterSpacingPoints
        self.axes = axes.sorted { $0.tag.rawValue < $1.tag.rawValue }
        self.features = features.sorted { $0.tag.rawValue < $1.tag.rawValue }
    }
}
