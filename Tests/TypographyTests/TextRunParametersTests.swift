// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import Typography

@Test func openTypeRequestTagsPreserveExactFourASCIIBytes() throws {
    #expect(try OpenTypeRequestTag("tnum").rawValue == "tnum")
    #expect(try OpenTypeRequestTag("A B ").rawValue == "A B ")
    #expect(try OpenTypeRequestTag("wght") != OpenTypeRequestTag("WGHT"))
    for value in ["abc", "abcde", "éabc", "a\tbcd", "a\0bc", "😀"] {
        #expect(throws: TextRequestValidationError.invalidTag(value)) {
            try OpenTypeRequestTag(value)
        }
    }
}

@Test func textRequestNormalizesPhysicalPointSizes() throws {
    for (px, pt) in [(16.0, 12.0), (32.0, 24.0), (48.0, 36.0)] {
        let css = try TextRunParameters(weight: 400, slope: .upright, size: px, unit: .cssPixel)
        let physical = try TextRunParameters(weight: 400, slope: .upright, size: pt, unit: .point)
        #expect(css == physical)
        #expect(css.sizePoints == pt)
    }
}

@Test func textRequestRejectsInvalidSizesAndSpacing() throws {
    for size in [0.0, -1.0, Double.nan, Double.infinity, -Double.infinity] {
        #expect(throws: TextRequestValidationError.invalidSize) {
            try TextRunParameters(weight: 400, slope: .upright, size: size, unit: .point)
        }
        #expect(throws: TextRequestValidationError.invalidSize) {
            try TextRunParameters(weight: 400, slope: .upright, size: size, unit: .cssPixel)
        }
    }
    #expect(throws: TextRequestValidationError.invalidLetterSpacing) {
        try TextRunParameters(weight: 400, slope: .upright, size: 12, unit: .point,
                              letterSpacingPoints: .infinity)
    }
    let negativeTracking = try TextRunParameters(weight: 400, slope: .upright, size: 12, unit: .point,
                                                  letterSpacingPoints: -0.5)
    #expect(negativeTracking.letterSpacingPoints == -0.5)
}

@Test func textRequestValidatesWeightWithoutRounding() throws {
    for valid in [1, 400, 450, 1000] {
        let request = try TextRunParameters(weight: valid, slope: .oblique, size: 12, unit: .point)
        #expect(request.weight == valid)
        #expect(request.slope == .oblique)
    }
    for invalid in [Int.min, 0, 1001, Int.max] {
        #expect(throws: TextRequestValidationError.invalidWeight(invalid)) {
            try TextRunParameters(weight: invalid, slope: .upright, size: 12, unit: .point)
        }
    }
}

@Test func textRequestCanonicalizesAxesAndFeaturesWithoutInventingSupport() throws {
    let weight = RequestedAxis(tag: try OpenTypeRequestTag("wght"), value: 500)
    let width = RequestedAxis(tag: try OpenTypeRequestTag("wdth"), value: 90)
    let tnum = RequestedFeature(tag: try OpenTypeRequestTag("tnum"), value: 1)
    let liga = RequestedFeature(tag: try OpenTypeRequestTag("liga"), value: 0)
    let a = try TextRunParameters(weight: 500, slope: .italic, size: 12, unit: .point,
                                  axes: [weight, width], features: [tnum, liga])
    let b = try TextRunParameters(weight: 500, slope: .italic, size: 12, unit: .point,
                                  axes: [width, weight], features: [liga, tnum])
    #expect(a == b)
    #expect(a.axes == [width, weight])
    #expect(a.features == [liga, tnum])
    #expect(a.slope == .italic)
}

@Test func textRequestRejectsAmbiguousAndNonFiniteAxes() throws {
    let tag = try OpenTypeRequestTag("wdth")
    let width = RequestedAxis(tag: tag, value: 90)
    #expect(throws: TextRequestValidationError.duplicateAxis(tag)) {
        try TextRunParameters(weight: 400, slope: .upright, size: 12, unit: .point,
                              axes: [width, width])
    }
    for value in [Double.nan, Double.infinity, -Double.infinity] {
        #expect(throws: TextRequestValidationError.invalidAxisValue(tag)) {
            try TextRunParameters(weight: 400, slope: .upright, size: 12, unit: .point,
                                  axes: [RequestedAxis(tag: tag, value: value)])
        }
    }
    let weightAxis = RequestedAxis(tag: try OpenTypeRequestTag("wght"), value: 600)
    #expect(throws: TextRequestValidationError.conflictingWeightAxis) {
        try TextRunParameters(weight: 500, slope: .upright, size: 12, unit: .point,
                              axes: [weightAxis])
    }
}

@Test func textRequestRejectsDuplicateFeatureInsteadOfLastWins() throws {
    let tag = try OpenTypeRequestTag("tnum")
    #expect(throws: TextRequestValidationError.duplicateFeature(tag)) {
        try TextRunParameters(weight: 400, slope: .upright, size: 12, unit: .point,
                              features: [.init(tag: tag, value: 0), .init(tag: tag, value: 1)])
    }
}
