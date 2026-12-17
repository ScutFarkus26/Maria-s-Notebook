// TodayView+Pages.swift
// A lesson's pages from Today (plan "Lesson pages beside Today"): a row's
// Open pages shows the pages beside the day (`LessonPagesPanel`, in the side
// panel the album page also uses), or straight in the teaching view on an
// iPhone (`LessonTeachingView`); pages that aren't a PDF open the old way.

import CoreData
import SwiftUI

extension TodayView {

    // MARK: - Opening

    /// A lesson row's Open pages.
    func openPages(for sl: CDLessonAssignment) {
        guard let id = sl.id, let lesson = lessonForPresentation(sl) else { return }
        let isPDF = LessonPlanDocument.attachment(for: lesson).map(LessonPlanDocument.isPDF) ?? false
        switch LessonPagesRoute.decide(isPDF: isPDF, isCompactWidth: isIPhoneCompact) {
        case .openOutside: LessonPlanDocument.open(for: lesson)
        case .panel: todayPanel = .lessonPages(presentationID: id)
        case .teaching: showTeaching(id)
        }
    }

    /// Shows lesson `id` in the teaching view, remembering Today's order as
    /// it stands for Next lesson (`LessonPagesNext.stops`).
    func showTeaching(_ id: UUID) {
        let now = pagesStops.map(\.id)
        if now.contains(id) || teachingOrder.isEmpty { teachingOrder = now }
        teachingID = id
    }

    /// A lesson row's Album page (a lesson with no pages).
    func openAlbumPage(_ page: AlbumPanelPage) {
        todayPanel = .albumPage(page)
    }

    /// The tint on the row whose pages are open beside the day.
    func pagesSelectionBackground(for item: AgendaItem) -> Color? {
        guard case .lesson = item, todayPanel?.lessonPagesID == item.id else { return nil }
        return Color.accentColor.opacity(0.12)
    }

    // MARK: - What the views show

    /// Today's lesson with this presentation id, as the pages views show it
    /// (given ones too: they move to Done Today); nil when it has left today.
    func pagesItem(for id: UUID) -> LessonPagesItem? {
        guard let sl = agendaLesson(withID: id) else { return nil }
        let lesson = lessonForPresentation(sl)
        let pages = lesson.flatMap(LessonPlanDocument.attachment(for:))
        let startTime = TodayAgendaBuilder.setTime(of: .lesson(sl))
        let parts = lessonRowUpNext(sl, hasSetTime: startTime != nil)
        return LessonPagesItem(
            id: id,
            lessonName: nameForLesson(sl.resolvedLessonID),
            placeLine: LessonPagesText.placeLine(
                time: startTime.map { LessonTimeText.chip($0) },
                subject: parts?.subject?.title,
                strand: parts?.strandPosition
            ),
            children: lessonChips(for: sl, absent: viewModel.absentStudentIDs),
            isRecorded: sl.isPresented,
            lesson: lesson,
            pages: pages,
            albumPage: pages == nil ? lesson.flatMap(AlbumPanelPage.init(lesson:)) : nil
        )
    }

    /// Today's lessons in their order, for Next lesson.
    var pagesStops: [LessonPagesStop] {
        viewModel.agendaItems.compactMap { item in
            guard case .lesson(let sl) = item, let id = sl.id else { return nil }
            return LessonPagesStop(id: id, isRecorded: sl.isPresented)
        }
    }

    /// Today's lesson by id: on the list, or given today (Done Today).
    private func agendaLesson(withID id: UUID) -> CDLessonAssignment? {
        for item in viewModel.agendaItems {
            if case .lesson(let sl) = item, sl.id == id { return sl }
        }
        return viewModel.todaysLessons.first { $0.id == id && !$0.isDeleted }
    }

    // MARK: - The side panel

    /// On the Mac the pages take the right column's place (it hides while
    /// they show, `TodayPanel.showsMacRightColumn`), so they open about its
    /// 340 pt wider and may grow further; the iPad keeps the old widths.
    #if os(macOS)
    static let lessonPagesIdealWidth: CGFloat = 860
    static let albumPageIdealWidth: CGFloat = 760
    static func panelMaxWidth(_ iPadMax: CGFloat) -> CGFloat { 1200 }
    #else
    static let lessonPagesIdealWidth: CGFloat = 520
    static let albumPageIdealWidth: CGFloat = 420
    static func panelMaxWidth(_ iPadMax: CGFloat) -> CGFloat { iPadMax }
    #endif

    /// The side panel's album page or lesson pages.
    @ViewBuilder
    func todayPanelContent(_ shown: TodayPanel.Shown) -> some View {
        switch shown {
        case .albumPage(let page):
            AlbumPagePanel(page: page) { todayPanel = nil }
                .inspectorColumnWidth(
                    min: 320, ideal: Self.albumPageIdealWidth, max: Self.panelMaxWidth(640)
                )
        case .lessonPages(let id):
            LessonPagesPanel(
                item: pagesItem(for: id),
                onFullScreen: { showTeaching(id) },
                onClose: { todayPanel = nil }
            )
            .inspectorColumnWidth(
                min: 360, ideal: Self.lessonPagesIdealWidth, max: Self.panelMaxWidth(900)
            )
        case .todo:
            EmptyView()
        }
    }

    #if os(iOS)
    /// The side panel at the trailing edge on the iPad: an inspector, a sheet
    /// in compact width (the inspector's own behavior). Attached at the
    /// screen's root content, as `albumPagePanel` explains.
    func todayPanelInspector(on content: some View) -> some View {
        content.inspector(isPresented: Binding(
            get: { todayPanel != nil },
            set: { if !$0 { todayPanel = nil } }
        )) {
            if let shown = TodayPanel.shown(todoOpen: false, panel: todayPanel) {
                todayPanelContent(shown)
            }
        }
    }
    #endif

    // MARK: - The teaching view

    /// The teaching view: a full-screen cover on iPhone and iPad, a large
    /// sheet on the Mac.
    func teachingPresentation(on content: some View) -> some View {
        let isPresented = Binding(
            get: { teachingID != nil },
            set: { if !$0 { closeTeaching() } }
        )
        #if os(iOS)
        return content.fullScreenCover(isPresented: isPresented) { teachingContent }
        #else
        return content.sheet(isPresented: isPresented) {
            teachingContent
                .frame(minWidth: 860, idealWidth: 1100, minHeight: 620, idealHeight: 820)
        }
        #endif
    }

    @ViewBuilder
    private var teachingContent: some View {
        if let id = teachingID {
            let order = LessonPagesNext.stops(remembered: teachingOrder, now: pagesStops)
            let nextID = LessonPagesNext.next(after: id, in: order)
            LessonTeachingView(
                item: pagesItem(for: id),
                next: nextID.flatMap { pagesItem(for: $0) },
                upNext: viewModel.upNext,
                makeGiven: { givenModel(for: $0) },
                onGivenClosed: { _ in viewModel.reload() },
                onNext: { showTeaching($0) },
                onClose: { closeTeaching() }
            )
        }
    }

    /// Back to Today. Pages open beside the day follow the lesson the
    /// teaching view ended on.
    private func closeTeaching() {
        if let id = teachingID {
            todayPanel = TodayPanel.afterTeaching(todayPanel, endedOn: id)
        }
        teachingID = nil
        teachingOrder = []
    }
}
