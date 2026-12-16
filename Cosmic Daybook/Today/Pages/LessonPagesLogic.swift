// LessonPagesLogic.swift
// The decisions behind a lesson's pages on Today (plan "Lesson pages beside
// Today"), kept apart from the views so the tests can pin them: where a row's
// Open pages goes, which lesson Next lesson moves to, what Today's side panel
// shows, and the words of the pages' header lines.

import Foundation

/// Where a Today row's Open pages goes.
enum LessonPagesRoute: Equatable {
    /// Today's side panel, beside the day (iPad regular width, the Mac).
    case panel
    /// The teaching view, straight away (iPhone, or any compact width).
    case teaching
    /// The old way: Quick Look or the share sheet on iPhone and iPad, the
    /// file's own app on the Mac (pages that aren't a PDF).
    case openOutside

    /// A PDF shows in the app: in the panel where there is room for one,
    /// else in the teaching view. Anything else opens the old way.
    static func decide(isPDF: Bool, isCompactWidth: Bool) -> LessonPagesRoute {
        guard isPDF else { return .openOutside }
        return isCompactWidth ? .teaching : .panel
    }
}

/// One lesson in Today's order, for Next lesson.
struct LessonPagesStop: Equatable {
    /// The presentation's id.
    let id: UUID
    /// Whether it has been recorded (given, or answered) already.
    let isRecorded: Bool
}

enum LessonPagesNext {
    /// The lesson Next lesson moves to: the first one after `current` in
    /// Today's order that isn't recorded yet. Nil when nothing after it is
    /// left (it doesn't wrap round to ones skipped earlier). When `current`
    /// is no longer in the order (bumped to another day), the first lesson
    /// not yet recorded.
    static func next(after current: UUID, in order: [LessonPagesStop]) -> UUID? {
        guard let index = order.firstIndex(where: { $0.id == current }) else {
            return order.first { !$0.isRecorded }?.id
        }
        return order[order.index(after: index)...].first { !$0.isRecorded }?.id
    }

    /// The order Next lesson reads: the lessons as they stood when the
    /// teaching view came to this one (`remembered`), each recorded or not as
    /// Today has it now, then any lesson added since. A lesson given leaves
    /// Today's list (it moves to Done Today), so without the remembered order
    /// Next lesson would lose its place the moment Given saves. One no longer
    /// on the list counts as recorded.
    static func stops(remembered: [UUID], now: [LessonPagesStop]) -> [LessonPagesStop] {
        let current = Dictionary(now.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = remembered.map { current[$0] ?? LessonPagesStop(id: $0, isRecorded: true) }
        let known = Set(remembered)
        return kept + now.filter { !known.contains($0.id) }
    }
}

/// What Today's side panel holds besides a to-do: one lesson's album page or
/// one lesson's pages, never both (one inspector, so the two never stack).
enum TodayPanel: Equatable {
    case albumPage(AlbumPanelPage)
    /// The pages of the presentation with this id.
    case lessonPages(presentationID: UUID)

    /// The presentation whose pages are open, if pages are.
    var lessonPagesID: UUID? {
        if case .lessonPages(let id) = self { return id }
        return nil
    }

    /// What the inspector shows. A to-do comes first, as it always has on
    /// the Mac; the panel waits under it and shows again when it closes.
    enum Shown: Equatable {
        case todo
        case albumPage(AlbumPanelPage)
        case lessonPages(presentationID: UUID)
    }

    /// The panel once the teaching view closes on lesson `id`: pages open
    /// beside the day follow the lesson it ended on; an album page, or no
    /// panel, stays as it was.
    static func afterTeaching(_ panel: TodayPanel?, endedOn id: UUID) -> TodayPanel? {
        guard panel?.lessonPagesID != nil else { return panel }
        return .lessonPages(presentationID: id)
    }

    /// Whether the Mac's right column (This week, Also today) shows. A
    /// lesson's pages or an album page in the side panel take its place, so
    /// the write-up covers that space; a to-do in the panel, or no panel,
    /// keeps it.
    static func showsMacRightColumn(todoOpen: Bool, panel: TodayPanel?) -> Bool {
        switch shown(todoOpen: todoOpen, panel: panel) {
        case .albumPage, .lessonPages: false
        case .todo, nil: true
        }
    }

    static func shown(todoOpen: Bool, panel: TodayPanel?) -> Shown? {
        if todoOpen { return .todo }
        switch panel {
        case .albumPage(let page): return .albumPage(page)
        case .lessonPages(let id): return .lessonPages(presentationID: id)
        case nil: return nil
        }
    }
}

enum LessonPagesText {
    /// "Remade album pages · page 2 of 3", or the file's own title for any
    /// other pages. Without a page count yet (still opening), the title alone.
    static func subtitle(fileTitle: String, page: Int?, of pageCount: Int?) -> String {
        let name = LessonPlanDocument.isRemadePages(title: fileTitle)
            ? "Remade album pages"
            : fileTitle.trimmed()
        let place = pagePlace(page: page, of: pageCount)
        guard let place else { return name.isEmpty ? "Pages" : name }
        return name.isEmpty ? place.capitalizedFirst : "\(name) · \(place)"
    }

    /// "page 2 of 3" (`page` counts from 1), or nil before the file is open.
    static func pagePlace(page: Int?, of pageCount: Int?) -> String? {
        guard let page, let pageCount, pageCount > 0 else { return nil }
        return "page \(min(max(page, 1), pageCount)) of \(pageCount)"
    }

    /// The teaching view's place line: "9:00 AM · Geometry · Lines · 3 of 7",
    /// leaving out what the lesson doesn't have. Nil when it has none.
    static func placeLine(time: String?, subject: String?, strand: String?) -> String? {
        let parts = [time, subject, strand]
            .compactMap { $0?.trimmed() }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
