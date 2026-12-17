//
//  WindowCreateRequests.swift
//  Cosmic Daybook
//
//  New Lesson and New Student asked for in one main window,
//  the end-of-day sweep (a `cosmicdaybook://sweep` link) and File › Wrap Up.
//

import SwiftUI

/// One main window's pending New Lesson / New Student
/// request, for that window's Lessons or Students screen to answer.
///
/// RootView makes one per window and passes it down by environment. File ›
/// New Lesson… and the sidebar's menus go through the window's
/// `QuickCaptureActions`, which land here; they used to set the shared
/// `AppRouter`, which every window's Lessons and Students observe, so with
/// two windows the sheet could open in the window behind the key one.
/// `AppRouter.requestNewLesson` stays for callers with no window (Siri,
/// a request made while the app is still opening).
@Observable
final class WindowCreateRequests {
    enum Request: Equatable {
        case newLesson(defaultArea: String?, defaultSequence: String?)
        case newStudent
        /// "Before you go" on Today (plan "Lessons essentials").
        case endOfDaySweep
        /// File › Wrap Up: Today's wrap-up, or "Ready for <day>" on a day off
        /// (plan "Ready for tomorrow").
        case wrapUp
        /// File › Done for the Morning / Done for the Day (plan "Done for
        /// the morning").
        case doneFor(TodayDoneFor.Kind)

        /// The section that shows the request's sheet.
        var answeringSection: RootView.NavigationItem {
            switch self {
            case .newLesson: .lessons
            case .newStudent: .students
            case .endOfDaySweep, .wrapUp, .doneFor: .today
            }
        }
    }

    private(set) var pending: Request?

    func ask(_ request: Request) {
        pending = request
    }

    /// Takes a pending New Lesson request, leaving a Students one in place.
    func consumeNewLesson() -> AppRouter.NewLessonRequest? {
        guard case .newLesson(let area, let sequence) = pending else { return nil }
        pending = nil
        return AppRouter.NewLessonRequest(defaultArea: area, defaultSequence: sequence)
    }

    /// Takes a pending end-of-day sweep request; true when there was one.
    func consumeSweep() -> Bool {
        guard pending == .endOfDaySweep else { return false }
        pending = nil
        return true
    }

    /// Takes a pending Wrap Up request; true when there was one.
    func consumeWrapUp() -> Bool {
        guard pending == .wrapUp else { return false }
        pending = nil
        return true
    }

    /// Takes a pending Done for the Morning / Day request.
    func consumeDoneFor() -> TodayDoneFor.Kind? {
        guard case .doneFor(let kind) = pending else { return nil }
        pending = nil
        return kind
    }

    /// Takes a pending New Student request, leaving a New Lesson one in place.
    func consumeStudentRequest() -> Request? {
        guard let request = pending, request.answeringSection == .students else { return nil }
        pending = nil
        return request
    }
}

extension EnvironmentValues {
    /// The enclosing main window's create requests. Nil outside a main window
    /// (a detail window, a preview), where only the router's requests apply.
    @Entry var windowCreateRequests: WindowCreateRequests?
}
