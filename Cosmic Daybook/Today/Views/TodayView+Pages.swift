// TodayView+Pages.swift
// A lesson's pages from Today (plan "Lesson pages beside Today"): a row's
// Open pages shows the pages beside the day (`LessonPagesPanel`, in the side
// panel the album page also uses), or straight in the teaching view on an
// iPhone (`LessonTeachingView`); pages that aren't a PDF open the old way.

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
        case .teaching: teachingID = id
        }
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

    /// Today's lesson with this presentation id, as the pages views show it;
    /// nil when it has left today.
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

    private func agendaLesson(withID id: UUID) -> CDLessonAssignment? {
        for item in viewModel.agendaItems {
            if case .lesson(let sl) = item, sl.id == id { return sl }
        }
        return nil
    }

    // MARK: - The side panel

    /// The side panel's album page or lesson pages.
    @ViewBuilder
    func todayPanelContent(_ shown: TodayPanel.Shown) -> some View {
        switch shown {
        case .albumPage(let page):
            AlbumPagePanel(page: page) { todayPanel = nil }
                .inspectorColumnWidth(min: 320, ideal: 420, max: 640)
        case .lessonPages(let id):
            LessonPagesPanel(
                item: pagesItem(for: id),
                onFullScreen: { teachingID = id },
                onClose: { todayPanel = nil }
            )
            .inspectorColumnWidth(min: 360, ideal: 520, max: 900)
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
            let nextID = LessonPagesNext.next(after: id, in: pagesStops)
            LessonTeachingView(
                item: pagesItem(for: id),
                next: nextID.flatMap { pagesItem(for: $0) },
                upNext: viewModel.upNext,
                makeGiven: { presentationID in
                    agendaLesson(withID: presentationID).map { givenModel(for: $0) }
                },
                onGivenClosed: { line in
                    viewModel.reload()
                    if let line { toast(line) }
                },
                onNext: { teachingID = $0 },
                onClose: { closeTeaching() }
            )
        }
    }

    /// Back to Today. Pages open beside the day follow the lesson the
    /// teaching view ended on.
    private func closeTeaching() {
        if let id = teachingID, todayPanel?.lessonPagesID != nil {
            todayPanel = .lessonPages(presentationID: id)
        }
        teachingID = nil
    }
}
