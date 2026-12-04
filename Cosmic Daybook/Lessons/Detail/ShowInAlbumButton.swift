// ShowInAlbumButton.swift
// "Show in Album" as a context-menu item: one jump from a lesson pill to the
// album page that lesson is written up on, shown in a side panel beside the
// Lessons screen (`albumPagePanel`; plan "Library essentials", Step 1). The
// panel's "Open in Albums" still goes to the Albums screen.
//
// The link is read off the lesson itself and the panel is asked for through
// `AppRouter.shared` rather than `@Environment`, for the reason
// `ShowInChecklistButton` gives: menu content is built outside the presenting
// view's own tree, so the environment it would read is not there.
//
// Stays in the menu, disabled, when the lesson has no link — a missing item
// reads as "this app can't do that", a greyed one as "this lesson isn't
// matched yet", and only the second is true. The card's Album row is where
// the guide links it.

import SwiftUI

struct ShowInAlbumButton: View {
    let lesson: CDLesson
    var title = "Show in Album"

    var body: some View {
        Button(title, systemImage: "books.vertical") {
            guard let page = AlbumPanelPage(lesson: lesson) else { return }
            AppRouter.shared.albumPanelPage = page
        }
        .disabled(lesson.albumLink == nil)
    }
}
