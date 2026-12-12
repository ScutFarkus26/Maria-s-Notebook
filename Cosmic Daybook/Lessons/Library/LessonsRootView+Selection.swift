// LessonsRootView+Selection.swift
// Choosing a source and a lesson, and loading what they show: the sidebar
// from the lessons in memory, a strand's list once when it is chosen, the
// open lesson's standing once when it opens, and Up next when the screen
// appears or what it reads changes.

import CoreData
import SwiftUI

extension LessonsRootView {

    /// The open lesson.
    var selectedLesson: CDLesson? {
        guard let id = model.selectedLessonID else { return nil }
        if let lesson = dependencies.lessonCatalog.lesson(id: id), !lesson.isDeleted { return lesson }
        return viewContext.object(CDLesson.self, id: id)
    }

    // MARK: - Loading

    func handleInitialLoad() async {
        let savedSearch = searchTextRaw
        model.selectedLessonID = UUID(uuidString: selectedLessonRaw)
        reloadAll()
        if model.source == nil {
            select(LibrarySource(storageValue: sourceRaw) ?? .upNext)
        }
        // After the source, which clears a search when it is chosen.
        if filterState.searchText.isEmpty && !savedSearch.isEmpty {
            filterState.searchText = savedSearch
        }
        openPendingLesson()
        openAlbumPageRequest()
        openNewLessonRequest()
    }

    /// Everything again: after an edit here or a change from another device.
    func reloadAll() {
        let all = dependencies.lessonCatalog.all
        model.reloadOutline(from: all)
        if isSampleClassroom {
            // No Up next there, but the counts still read the class.
            model.reloadRoster(in: viewContext)
            model.upNext = []
            model.nextByLesson = [:]
        } else {
            model.reloadUpNext(lessons: all, in: viewContext)
        }
        if let source = model.source {
            model.loadContent(for: source, lessons: all, in: viewContext)
        }
        reloadStanding()
    }

    func reloadStanding() {
        guard let lesson = selectedLesson else {
            standing = nil
            return
        }
        standing = model.standing(of: lesson, lessons: dependencies.lessonCatalog.all, in: viewContext)
    }

    // MARK: - Choosing

    /// Shows `source` in the middle column; a search gives way to it.
    func select(_ source: LibrarySource) {
        if !filterState.searchText.isEmpty { filterState.searchText = "" }
        searchResults = nil
        model.loadContent(for: source, lessons: dependencies.lessonCatalog.all, in: viewContext)
        sourceRaw = source.storageValue
        if let area = source.area { expandedAreas.insert(area) }
    }

    func selectLesson(_ id: UUID?) {
        if id != nil { lonePage = nil }
        if albumOpening?.lessonID != id { albumOpening = nil }
        guard model.selectedLessonID != id else { return }
        model.selectedLessonID = id
        selectedLessonRaw = id?.uuidString ?? ""
        // A search result opens in its strand, so ‹ › and the list agree.
        if searchResults != nil, let lesson = selectedLesson {
            reveal(lesson)
            return
        }
        reloadStanding()
    }

    /// Opens `lesson` in its strand (or its album's notes) with it selected.
    func reveal(_ lesson: CDLesson) {
        lonePage = nil
        let area = lesson.area.trimmed()
        guard !area.isEmpty else {
            model.selectedLessonID = lesson.id
            reloadStanding()
            return
        }
        let strand = lesson.sequence.trimmed()
        let opensAlbum = lesson.isTeacherNote
            && (strand.isEmpty || LibraryModel.isIntroductionStrand(strand))
        let source: LibrarySource = opensAlbum ? .areaNotes(area: area) : .strand(area: area, name: strand)
        if model.source != source || searchResults != nil { select(source) }
        model.selectedLessonID = lesson.id
        selectedLessonRaw = lesson.id?.uuidString ?? ""
        reloadStanding()
        #if os(iOS)
        if enclosingPush != nil {
            pushedSource = source
            pushedLessonID = lesson.id
        }
        #endif
    }

    /// ‹ ›, Before this and Read first: the lesson or note, in its strand.
    func open(_ lesson: CDLesson) {
        if let id = lesson.id, model.content?.lessonRows.contains(where: { $0.lessonID == id }) == true
            || model.content?.notes.contains(where: { $0.lessonID == id }) == true {
            selectLesson(id)
        } else {
            reveal(lesson)
        }
    }

    // MARK: - Search

    func runSearch(_ text: String) {
        let query = text.trimmed()
        guard !query.isEmpty else {
            searchResults = nil
            return
        }
        let found = LessonsViewModel().filteredLessons(
            viewContext: viewContext, sourceFilter: nil, personalKindFilter: nil,
            searchText: query, selectedArea: nil, selectedSequence: nil, allLessons: lessons
        ).uniqueByID
        searchResults = LibraryAlbumSearch.lessons(found, scope: searchScope, source: model.source)
    }

    /// What the album search depends on: a new one cancels the last.
    var albumSearchKey: String {
        let state = AlbumLibrary.shared.state == .ready ? "ready" : "not"
        return "\(filterState.debouncedSearchText)|\(searchScope.rawValue)|\(state)"
    }

    /// "In the albums": album pages matching the search, after a short settle.
    func runAlbumSearch() async {
        let query = filterState.debouncedSearchText
        guard query.trimmed().count >= 2 else {
            albumHits = []
            return
        }
        let hits = await LibraryAlbumSearch.search(
            query, scope: searchScope, source: model.source, lessons: lessons, library: AlbumLibrary.shared
        )
        guard !Task.isCancelled else { return }
        albumHits = hits
    }

    /// An album search result: its lesson on the Original album tab, or the
    /// page alone when no lesson is linked to it.
    func openAlbumHit(_ hit: LibraryAlbumHit) {
        openAlbumPage(albumID: hit.hit.albumID, pageIndex: hit.hit.pageIndex, lessonID: hit.lessonID)
    }

    // MARK: - Space

    /// Quick Look of the open lesson's pages; its Original album tab when it
    /// has none.
    func previewSelectedPages() {
        guard let lesson = selectedLesson else { return }
        if let url = LessonPlanDocument.fileURL(for: lesson) {
            Task { previewURL = await UbiquitousFile.localURL(for: url) }
        } else if let page = AlbumPanelPage(lesson: lesson), let id = lesson.id {
            albumOpening = AlbumOpening(lessonID: id, page: page)
        } else {
            ToastService.shared.show("This lesson has no pages yet.", type: .info, duration: 3)
        }
    }
}
