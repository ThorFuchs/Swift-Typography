// SPDX-License-Identifier: Apache-2.0
import SwiftUI
import SwiftTypographyGallery

@main
struct TypographyGalleryApp: App {
    var body: some Scene {
        WindowGroup("Typography Gallery") {
            GalleryView().frame(minWidth: 720, minHeight: 440)
        }
    }
}
