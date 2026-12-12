// LessonsRootView+Requests.swift
// Lessons asked for from elsewhere: a lesson to reveal, an album page (the
// Albums section folded in here), and New Lesson (this window's own request
// first, else the router's).

import SwiftUI

extension LessonsRootView {
    /// Reveals a lesson requested from elsewhere in the app: a
    /// `cosmicdaybook://lesson/<id>` link, Handoff, the album reader's
    /// "Notebook Lesson" jump. It opens in its strand with its pages. A lesson
    /// merged into another opens the one it was merged into.
    func openPendingLesson() {
        guard let id = appRouter.pendingLessonID else { return }
        _ = appRouter.consumePendingLessonID()
        guard let found = dependencies.lessonCatalog.lesson(id: id) ?? viewContext.object(CDLesson.self, id: id),
              let lesson = LessonRetirement.destination(of: found) else { return }
        reveal(lesson)
    }

    /// Opens an album page asked for from elsewhere (Show in Album, a
    /// lesson's Album row, Handoff): the lesson linked to it on its Original
    /// album tab, or the page alone.
    func openAlbumPageRequest() {
        guard let request = appRouter.albumPageRequest else { return }
        _ = appRouter.consumeAlbumPageRequest()
        openAlbumPage(albumID: request.albumID, pageIndex: request.pageIndex, lessonID: request.lessonID)
    }

    /// The lesson (`lessonID`, else the one linked to the page) on its
    /// Original album tab at the page; with none, the page alone, labelled
    /// "Not a lesson in your library".
    func openAlbumPage(albumID: String, pageIndex: Int, lessonID: UUID? = nil) {
        let page = AlbumPanelPage(albumID: albumID, pageIndex: pageIndex)
        let asked = lessonID.flatMap { dependencies.lessonCatalog.lesson(id: $0) ?? viewContext.object(CDLesson.self, id: $0) }
        let found = asked ?? LibraryAlbumSearch.linkedLesson(
            albumID: albumID, page: pageIndex, lessons: lessons, album: AlbumLibrary.shared.album(id: albumID)
        )
        guard let found, let lesson = LessonRetirement.destination(of: found), let id = lesson.id else {
            lonePage = page
            selectLesson(nil)
            return
        }
        lonePage = nil
        albumOpening = AlbumOpening(lessonID: id, page: page)
        reveal(lesson)
    }

    /// Opens the New Lesson sheet asked for in this window (File › New
    /// Lesson…, the sidebar) or, with no window to ask, through the router
    /// (Siri, a request made while the app was opening). Either one also
    /// brought this section up.
    func openNewLessonRequest() {
        guard let request = windowCreateRequests?.consumeNewLesson() ?? appRouter.consumeNewLessonRequest()
        else { return }
        addLessonContext = AddLessonContext(
            source: nil, defaultArea: request.defaultArea, defaultSequence: request.defaultSequence
        )
    }
}
