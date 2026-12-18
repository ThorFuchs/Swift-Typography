// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import Typography

@Test func unknownFamilyThrows() {
    #expect(throws: TypographyError.unknownFamily("no-such-font")) {
        try FontReference(family: "no-such-font").asset()
    }
}
