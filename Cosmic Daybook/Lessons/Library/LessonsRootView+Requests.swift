// LessonsRootView+Requests.swift
// Lessons asked for from elsewhere: a lesson to reveal, and New Lesson (this
// window's own request first, else the router's).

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
