//
//  UpNextExceptionBuilder+Ends.swift
//  Cosmic Daybook
//
//  The builder's Ends choices and what Add still waits for, and the two
//  pickers an end of its own needs: the lesson (given, mastered), found by
//  searching as Not a lesson does, and her open work (finished). Ids are
//  saved as the lesson's and the work's UUID strings.
//

import CoreData
import SwiftUI

extension UpNextExceptionBuilder {

    /// How it ends, as the Ends picker offers it.
    enum EndChoice: Hashable, CaseIterable {
        case oneDay, everyWeek, untilDate, onItsOwn

        var title: String {
            switch self {
            case .oneDay: "One day"
            case .everyWeek: "Every week, until I turn it off"
            case .untilDate: "Until a date"
            case .onItsOwn: "Ends on its own when…"
            }
        }
    }

    /// What Add still waits for, in a sentence.
    var missing: String {
        let kind = finished.kind
        if finished.children.isEmpty || (kind.isPair && finished.children.count < 2) {
            return kind.isPair ? "Choose both children to add it." : "Choose who it's for to add it."
        }
        if kind.needsSubject, finished.subject == nil { return "Choose a subject to add it." }
        if kind == .onlyIn || kind == .notOn, finished.days == nil, finished.part == .allDay {
            return "Choose the days or a part of the day to add it."
        }
        if finished.endsWhen == .lessonGiven || finished.endsWhen == .mastered, finished.lessonID == nil {
            return "Choose the lesson to add it."
        }
        if finished.endsWhen == .workFinished, finished.workID == nil { return "Choose the work to add it." }
        return "Check the dates to add it."
    }
}

/// The lesson an end of its own waits for: search, then tap one. With a
/// subject chosen, only that subject's lessons are offered.
struct UpNextLessonChooser: View {
    @Binding var selection: String?
    let subject: UpNextSubject?

    @Environment(\.managedObjectContext) private var viewContext
    @State private var search = ""
    @State private var lessons: [Lesson] = []

    struct Lesson: Identifiable {
        let id: String
        let name: String
        let place: String
        let area: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let chosen {
                Label(chosen.name, systemImage: "checkmark.circle.fill").foregroundStyle(Garden.accent)
            } else {
                Text("Choose the lesson.").foregroundStyle(.secondary)
            }
            TextField("Find a lesson", text: $search)
                .textFieldStyle(.bordered)
                .textInputBorderShape(.roundedRectangle)
            ForEach(shown.prefix(8)) { lesson in
                Button {
                    selection = lesson.id
                    search = ""
                } label: {
                    VStack(alignment: .leading) {
                        Text(lesson.name).font(.callout)
                        Text(lesson.place).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .upNextHitTarget()
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear(perform: load)
    }

    private var chosen: Lesson? {
        selection.flatMap { id in lessons.first { $0.id.caseInsensitiveCompare(id) == .orderedSame } }
    }

    private var shown: [Lesson] {
        guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        return lessons.filter { lesson in
            (subject.map { lesson.area.caseInsensitiveCompare($0.title) == .orderedSame } ?? true)
                && lesson.name.localizedCaseInsensitiveContains(search)
        }
    }

    private func load() {
        lessons = DataQueryService(context: viewContext).fetchAllLessons()
            .compactMap { lesson in
                lesson.id.map {
                    Lesson(id: $0.uuidString, name: lesson.name, place: "\(lesson.area) · \(lesson.sequence)",
                           area: lesson.area)
                }
            }
            .sorted { ($0.place, $0.name) < ($1.place, $1.name) }
    }
}

/// The work an end of its own waits for: one of the child's open work.
struct UpNextWorkChooser: View {
    @Binding var selection: String?
    let childID: String?

    @Environment(\.managedObjectContext) private var viewContext
    @State private var works: [Work] = []

    struct Work: Identifiable, Hashable {
        let id: String
        let title: String
    }

    var body: some View {
        Group {
            if childID == nil {
                Text("Choose the child first.").foregroundStyle(.secondary)
            } else if works.isEmpty {
                Text("She has no open work.").foregroundStyle(.secondary)
            } else {
                Picker("Work", selection: $selection) {
                    Text("Choose").tag(String?.none)
                    ForEach(works) { Text($0.title).tag(Optional($0.id)) }
                }
            }
        }
        .onAppear(perform: load)
        .onChange(of: childID) { _, _ in
            selection = nil
            load()
        }
    }

    private func load() {
        guard let childID else {
            works = []
            return
        }
        func isHers(_ id: String) -> Bool { id.caseInsensitiveCompare(childID) == .orderedSame }
        works = DataQueryService(context: viewContext).fetchOpenWorkModels()
            .filter { isHers($0.studentID) || $0.selectedStudentIDs.contains(where: isHers) }
            .compactMap { work in
                work.id.map { Work(id: $0.uuidString, title: work.title.isEmpty ? "Work" : work.title) }
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }
}
