// GiveLessonSheet.swift
// Give a lesson from a child's page (slim sidebar, 2026-12-12): a search field
// on top, then her next lessons, one per strand she is on in Up next's running
// list. A lesson unfolds to With / When / Notes; the footer plans it (the
// Inbox with no day, else that day) or records it as given on that day,
// through `LessonRecorder` as Today's Presented does.

import CoreData
import SwiftUI

/// One lesson the sheet offers.
struct GiveLessonChoice: Identifiable, Hashable {
    let id: UUID
    let name: String
    /// "Math · Golden Beads", or the area alone.
    let place: String
}

/// Her next lesson in each strand she is on, read as Up next reads them.
@MainActor
enum GiveLessonNextLessons {
    static func load(
        for studentID: UUID, in context: NSManagedObjectContext, today: Date = Date()
    ) -> [GiveLessonChoice] {
        let child = studentID.uuidString
        let loader = UpNextLoader(context: context, ledger: .synced)
        let library = loader.lineLibrary()
        let index = PresentationRecordIndex(students: [child], in: context)
        var given: [String: [Date]] = [:]
        for (lessonID, detail) in index.givenByStudent[child] ?? [:] where library.lessons[lessonID] != nil {
            given[lessonID] = detail.days.map { AppCalendar.startOfDay($0) }
        }
        let current = loader.currentStrands(
            children: [child], library: library, given: [child: given], today: AppCalendar.startOfDay(today)
        )[child] ?? [:]
        var seen = Set<UpNextStrand>()
        var result: [GiveLessonChoice] = []
        for subject in UpNextSubject.allCases {
            for strand in current[subject] ?? [] where seen.insert(strand).inserted {
                guard let next = (library.strandLessons[strand] ?? []).first(where: { given[$0] == nil }),
                      let id = UUID(uuidString: next),
                      let lesson = library.lessons[next] else { continue }
                result.append(GiveLessonChoice(id: id, name: lesson.name, place: "\(strand.area) · \(strand.sequence)"))
            }
        }
        return result
    }
}

struct GiveLessonSheet: View {
    let student: CDStudent
    var onClose: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(SaveCoordinator.self) private var saveCoordinator
    @Environment(\.dependencies) private var dependencies

    @State private var search = ""
    @State private var nextLessons: [GiveLessonChoice] = []
    @State private var library: [CDLesson] = []
    @State private var chosen: GiveLessonChoice?
    @State private var with: Set<UUID> = []
    @State private var hasDay = false
    @State private var day = AppCalendar.startOfDay(Date())
    @State private var notes = ""

    private var firstName: String { student.firstName.isEmpty ? "Her" : "\(student.firstName)'s" }

    private var searchResults: [GiveLessonChoice] {
        let text = search.trimmed()
        guard !text.isEmpty else { return [] }
        return library
            .filter { $0.name.localizedCaseInsensitiveContains(text) }
            .prefix(40)
            .compactMap { lesson in
                guard let id = lesson.id else { return nil }
                let place = [lesson.area, lesson.section].filter { !$0.isEmpty }.joined(separator: " · ")
                return GiveLessonChoice(id: id, name: lesson.name, place: place)
            }
    }

    var body: some View {
        NavigationStack {
            List {
                if search.trimmed().isEmpty {
                    Section("\(firstName) next lessons") {
                        if nextLessons.isEmpty {
                            Text("No strand in Up next for her yet. Search for a lesson above.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(nextLessons) { row($0) }
                    }
                } else {
                    Section("Lessons") {
                        if searchResults.isEmpty {
                            Text("No lesson matches \u{201C}\(search.trimmed())\u{201D}.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(searchResults) { row($0) }
                    }
                }
            }
            .searchable(text: $search, prompt: "Search lessons")
            .navigationTitle("Give a lesson")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .safeAreaInset(edge: .bottom) { footer }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
        .onAppear(perform: load)
    }

    // MARK: - Rows

    @ViewBuilder
    private func row(_ choice: GiveLessonChoice) -> some View {
        let isOpen = chosen == choice
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.snappy) { chosen = isOpen ? nil : choice }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(choice.name).font(.body.weight(.medium))
                        if !choice.place.isEmpty {
                            Text(choice.place).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Folds the lesson" : "Shows who, when and notes")

            if isOpen { details }
        }
        .padding(.vertical, 2)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("With") {
                Menu {
                    ForEach(classmates, id: \.objectID) { child in
                        if let id = child.id {
                            Toggle(child.shortName, isOn: Binding(
                                get: { with.contains(id) },
                                set: { isOn in if isOn { with.insert(id) } else { with.remove(id) } }
                            ))
                        }
                    }
                } label: {
                    Text(withLine).lineLimit(1)
                }
                .fixedSize()
            }
            LabeledContent("When") {
                HStack {
                    Toggle("On a day", isOn: $hasDay).labelsHidden()
                    if hasDay {
                        DatePicker("Day", selection: $day, displayedComponents: .date).labelsHidden()
                    } else {
                        Text("Today, or no day yet").foregroundStyle(.secondary)
                    }
                }
            }
            TextField("Notes", text: $notes, axis: .vertical)
                .lineLimit(1...4)
        }
        .padding(.leading, 4)
    }

    private var classmates: [CDStudent] {
        dependencies.roster.enrolled.filter { $0.id != student.id }
    }

    private var withLine: String {
        let names = classmates.filter { $0.id.map(with.contains) == true }.map(\.shortName)
        return names.isEmpty ? "Just her" : names.joined(separator: ", ")
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                Button("Cancel", action: onClose)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Plan it", action: plan)
                    .disabled(chosen == nil)
                    .help(hasDay ? "Plan the lesson on that day" : "Put the lesson in the Inbox with no day yet")
                Button(action: recordGiven) {
                    Text("Record as given").bold()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(chosen == nil || recordDay > AppCalendar.startOfDay(Date()))
                .help("Record the lesson as given today, or on the day picked")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(.bar)
    }

    // MARK: - Actions

    private func load() {
        guard let id = student.id else { return }
        nextLessons = GiveLessonNextLessons.load(for: id, in: viewContext)
        library = SharedRecordReads.lessons(in: viewContext)
            .filter { !$0.isTeacherNote }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var studentIDs: [UUID] {
        [student.id].compactMap { $0 } + with.sorted { $0.uuidString < $1.uuidString }
    }

    private var recordDay: Date { hasDay ? AppCalendar.startOfDay(day) : AppCalendar.startOfDay(Date()) }

    private func lesson(for choice: GiveLessonChoice) -> CDLesson? {
        library.first { $0.id == choice.id }
            ?? DataQueryService(context: viewContext).fetchLessons(ids: [choice.id])[choice.id]
    }

    private func plan() {
        guard let choice = chosen, let lesson = lesson(for: choice) else { return }
        let students = studentIDs.compactMap { id in dependencies.roster.enrolled.first { $0.id == id } }
        let plan = hasDay
            ? PresentationFactory.makeScheduled(
                lesson: lesson, students: students, scheduledFor: AppCalendar.startOfDay(day), context: viewContext
            )
            : PresentationFactory.makeDraft(lesson: lesson, students: students, context: viewContext)
        plan.notes = notes.trimmed()
        guard saveCoordinator.save(viewContext, reason: "Plan a lesson from the child's page") else { return }
        PresentationDetailUtilities.notifyInboxRefresh()
        ToastService.shared.showSuccess(hasDay ? "\(lesson.name) planned." : "\(lesson.name) is in the Inbox.")
        onClose()
    }

    private func recordGiven() {
        guard let choice = chosen, let lesson = lesson(for: choice) else { return }
        let students = studentIDs.compactMap { id in dependencies.roster.enrolled.first { $0.id == id } }
        let draft = PresentationFactory.makeScheduled(
            lesson: lesson, students: students, scheduledFor: recordDay, context: viewContext
        )
        var choices = LessonRecorder.Choices()
        choices.note = notes.trimmed()
        do {
            _ = try LessonRecorder.give(
                draft, on: recordDay, choices: choices, lessons: [lesson],
                context: viewContext, saveCoordinator: saveCoordinator
            )
            PresentationDetailUtilities.notifyInboxRefresh()
            ToastService.shared.showSuccess("\(lesson.name) recorded.")
            onClose()
        } catch {
            viewContext.delete(draft)
            ToastService.shared.showError("Couldn't record the lesson. Try again.")
        }
    }
}
