//
//  UpNextSettingsView.swift
//  Cosmic Daybook
//
//  Settings › Up next: how each subject is planned (In order, When ready),
//  each strand's Small groups or Whole class for now (schema 26), and, per
//  lesson, Not a lesson (a note for the guide, which nothing gives, plans or
//  counts). The planner's numbers are in How Up next plans a day.
//

import CoreData
import SwiftUI

/// Settings › Up next › Subjects and strands: how each subject is planned
/// and each strand's Whole class for now. (The numbers that were here are in
/// How Up next plans a day, `UpNextHowItPlansView`; pairs are Exceptions.)
struct UpNextSubjectsSettingsView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            UpNextModesSettings()
            Divider()
            UpNextStrandSwitches()
        }
    }
}

/// Settings › Up next › Not a lesson: lessons that are notes for the guide.
struct UpNextNotALessonView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @State private var search = ""
    @State private var marks = UpNextLessonMarks()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Not a lesson marks a note for you, such as an introduction: it stays to read, and nothing "
                + "gives, plans or counts it.")
                .font(.scaled(.caption2, mac: 12)).foregroundStyle(.secondary)
            TextField("Find a lesson", text: $search)
                .textFieldStyle(.bordered)
                .textInputBorderShape(.roundedRectangle)
            let shown = marks.lessons.filter {
                search.isEmpty ? marks.isMarked($0.id) : $0.name.localizedCaseInsensitiveContains(search)
            }
            ForEach(shown.prefix(12)) { lesson in
                HStack {
                    VStack(alignment: .leading) {
                        Text(lesson.name).font(.callout)
                        Text(lesson.place).font(.scaled(.caption2, mac: 12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Not a lesson", isOn: marks.binding(lesson.id))
                        .toggleStyle(.button).controlSize(.small)
                }
            }
        }
        .onAppear {
            marks.load(in: viewContext) { saveCoordinator.save($0, reason: "Mark a note for you") }
        }
    }
}

/// Which lessons are notes for the guide (`CDLesson.isTeacherNote`), marked
/// through `TeacherNoteMark`, which keeps the Up next ledger's older mark in
/// step once the lesson is saved.
@Observable
@MainActor
final class UpNextLessonMarks {
    struct Lesson: Identifiable {
        let id: String
        let name: String
        let place: String
    }

    private(set) var lessons: [Lesson] = []
    private var notes: Set<String> = []
    /// My Class's ledger, or the Sample Class's own when Settings is opened there.
    @ObservationIgnored private var ledger: UpNextLedger = .synced
    @ObservationIgnored private var context: NSManagedObjectContext?
    @ObservationIgnored private var objectIDs: [String: NSManagedObjectID] = [:]
    @ObservationIgnored private var save: (NSManagedObjectContext) -> Bool = { $0.safeSave() }

    func load(in context: NSManagedObjectContext, save: @escaping (NSManagedObjectContext) -> Bool) {
        self.context = context
        self.save = save
        ledger = UpNextLedger.synced.forClass(of: context)
        let areas = Set(UpNextSubject.allCases.flatMap(\.areas).map { $0.lowercased() })
        let fetched = DataQueryService(context: context).fetchAllLessons()
            .filter { areas.contains($0.area.lowercased()) }
        // A mark made before the launch pass turned the marks into the flag counts too.
        let marked = ledger.notALessons
        var lessons: [Lesson] = []
        objectIDs = [:]
        notes = []
        for lesson in fetched {
            guard let id = lesson.id?.uuidString else { continue }
            lessons.append(Lesson(id: id, name: lesson.name, place: "\(lesson.area) · \(lesson.sequence)"))
            objectIDs[id] = lesson.objectID
            if lesson.isTeacherNote || marked.contains(id) { notes.insert(id) }
        }
        self.lessons = lessons.sorted { ($0.place, $0.name) < ($1.place, $1.name) }
    }

    func isMarked(_ id: String) -> Bool { notes.contains(id) }

    func binding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { self.notes.contains(id) },
            set: { on in self.mark(id, on) }
        )
    }

    /// Marks the lesson, saves it, and only then brings the ledger's mark in
    /// step; a failed save leaves the lesson as it was.
    private func mark(_ id: String, _ isNote: Bool) {
        guard let context, let objectID = objectIDs[id],
              let lesson = try? context.existingObject(with: objectID) as? CDLesson
        else { return }
        // Takes back only this mark on a failed save, leaving other unsaved edits.
        let transaction = ContextMutationTransaction(context: context)
        guard TeacherNoteMark.set(isNote, on: lesson, ledger: ledger) else {
            transaction.commit()
            return
        }
        guard save(context) else {
            transaction.rollback()
            return
        }
        transaction.commit()
        TeacherNoteMark.keepLedgerInStep(isNote, lessonID: lesson.id, ledger: ledger)
        if isNote { notes.insert(id) } else { notes.remove(id) }
    }
}

/// Each subject's strands, Small groups or Whole class for now (plan "Library
/// essentials", decision 2), with Set all strands for a subject. Whole class
/// for now gives a strand's next lesson to every child who hasn't had it as
/// one card. Saved on the strand (`CDStrand.wholeClassForNow`) through
/// `StrandService`.
private struct UpNextStrandSwitches: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @State private var rows: [UpNextSubject: [Row]] = [:]

    struct Row: Identifiable {
        let id: NSManagedObjectID
        let name: String
        let area: String
        let isWholeClass: Bool
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Strands").font(.scaled(.subheadline, mac: 14, weight: .semibold))
            Text("Whole class for now gives a strand's next lesson to every child who hasn't had it, as one "
                + "big group that is each child's lesson for that half day. Small groups is the usual way.")
                .font(.scaled(.caption2, mac: 12)).foregroundStyle(.secondary)
            ForEach(UpNextSubject.allCases, id: \.self) { subject in
                if let strands = rows[subject], !strands.isEmpty {
                    DisclosureGroup {
                        ForEach(strands) { row in
                            Toggle(isOn: Binding(
                                get: { row.isWholeClass },
                                set: { set($0, [row.id]) }
                            )) {
                                VStack(alignment: .leading) {
                                    Text(row.name).font(.callout)
                                    if row.area.caseInsensitiveCompare(subject.title) != .orderedSame {
                                        Text(row.area).font(.scaled(.caption2, mac: 12)).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Text(subject.title)
                            Text(summary(strands)).font(.scaled(.caption, mac: 12)).foregroundStyle(.secondary)
                            Spacer()
                            Menu("Set all strands") {
                                Button("Small groups") { set(false, strands.map(\.id)) }
                                Button("Whole class for now") { set(true, strands.map(\.id)) }
                            }
                            .fixedSize()
                        }
                    }
                }
            }
        }
        .onAppear(perform: load)
    }

    private func summary(_ strands: [Row]) -> String {
        let whole = strands.filter(\.isWholeClass).count
        return whole == 0 ? "all small groups" : "\(whole) of \(strands.count) whole class for now"
    }

    private func load() {
        var grouped: [UpNextSubject: [Row]] = [:]
        let strands = StrandService.fetchAll(in: viewContext).sorted {
            ($0.area.lowercased(), $0.orderIndex, $0.name) < ($1.area.lowercased(), $1.orderIndex, $1.name)
        }
        // One row per strand: twins (one name in one area under two ids,
        // before the duplicate cleanup folds them) read as on while either is,
        // as the planner reads them, and switch together.
        let onKeys = Set(strands.filter(\.wholeClassForNow).compactMap(StrandService.key(of:)))
        var listed = Set<String>()
        // The strand merged-away lessons are kept in is never planned (`LessonRetirement`).
        for strand in strands where !LessonRetirement.isRetiredSequence(strand.name) {
            guard let subject = UpNextSubject.strandSubject(forArea: strand.area),
                  let key = StrandService.key(of: strand), listed.insert(key).inserted else { continue }
            grouped[subject, default: []].append(
                Row(id: strand.objectID, name: strand.name, area: strand.area, isWholeClass: onKeys.contains(key))
            )
        }
        rows = grouped
    }

    /// Switches the strands and saves; a failed save puts back only this switch.
    private func set(_ isWholeClass: Bool, _ ids: [NSManagedObjectID]) {
        let strands = ids.compactMap { try? viewContext.existingObject(with: $0) as? CDStrand }
        let transaction = ContextMutationTransaction(context: viewContext)
        let changed = StrandService.setWholeClassForNow(isWholeClass, for: strands)
        if !changed.isEmpty, !saveCoordinator.save(viewContext, reason: "Whole class for now") {
            transaction.rollback()
        } else {
            transaction.commit()
        }
        load()
    }
}

/// How each subject is planned: In order or When ready.
private struct UpNextModesSettings: View {
    @Environment(\.isSampleClassroom) private var isSampleClassroom
    @State private var modes: [UpNextSubject: UpNextMode] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Subjects").font(.scaled(.subheadline, mac: 14, weight: .semibold))
            ForEach(UpNextSubject.allCases, id: \.self) { subject in
                let saved = modes[subject] ?? .standard(for: subject)
                let mode = saved == .wholeClass ? UpNextMode.inOrder : saved
                VStack(alignment: .leading, spacing: 2) {
                    Picker(subject.title, selection: Binding(
                        get: { mode },
                        set: { new in
                            guard !isSampleClassroom else { return }
                            modes[subject] = new
                            UpNextSettingsStore.setMode(new, for: subject)
                        }
                    )) {
                        ForEach(UpNextMode.choices, id: \.self) { Text($0.title).tag($0) }
                    }
                    // My Class's setting: the Sample Class shows it, never changes it.
                    .disabled(isSampleClassroom)
                    Text(mode.explanation).font(.scaled(.caption2, mac: 12)).foregroundStyle(.secondary)
                }
            }
            Text("A lesson for the whole class is one big group: Biology, Geography and History groups aren't split.")
                .font(.scaled(.caption2, mac: 12)).foregroundStyle(.secondary)
            if isSampleClassroom {
                Text("These are My Class's settings. Change them in My Class.")
                    .font(.scaled(.caption2, mac: 12)).foregroundStyle(.secondary)
            }
        }
        .onAppear { modes = UpNextSettingsStore.current.modes }
    }
}
