// GiveLessonSheet.swift
// Give a lesson from a child's page (slim sidebar, 2026-12-12): a search field
// on top, then her next lessons, one per strand she is on in Up next's running
// list. A lesson unfolds to With / When / Notes; the footer plans it (the
// Inbox with no day, else that day), starts it today, or finishes it (How
// did it go?, on that day), through the one lesson flow as Today's rows do
// (plan "Giving a lesson", step 2). Her open plan for the lesson, when she
// has one, is the one planned, started or recorded: no second plan.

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
                let place = "\(strand.area) · \(strand.sequence)"
                result.append(GiveLessonChoice(id: id, name: lesson.name, place: place))
            }
        }
        return result
    }
}

struct GiveLessonSheet: View {
    let student: CDStudent
    /// From the header's Lesson arrow: "Plan a lesson", with On a day already on.
    var plansForADay = false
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
    @State private var upNext = UpNextTodayModel()
    @State private var flow: LessonFlowRequest?
    @State private var readyCheck: LessonReadyCheck?
    /// The plan Finish made for her, taken back when How did it go? is cancelled.
    @State private var madeForFinish: NSManagedObjectID?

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
                Section {
                    TextField("Search lessons", text: $search)
                        .textFieldStyle(.roundedBorder)
                        .listRowBackground(Color.clear)
                }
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
            .navigationTitle(plansForADay ? "Plan a lesson" : "Give a lesson")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .safeAreaInset(edge: .bottom) { footer }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
        .onAppear {
            if plansForADay { hasDay = true }
            load()
        }
        .lessonFlow($flow, model: upNext, makeGiven: makeGiven, onFinishCancelled: finishCancelled) { line in
            guard let line else { return }
            madeForFinish = nil
            ToastService.shared.showSuccess(line)
            onClose()
        }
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
            if let check = readyCheck {
                LessonReadyCheckSection(check: check)
            }
        }
        .padding(.leading, 4)
        .task(id: ReadyKey(lesson: chosen?.id, with: with)) { loadReadyCheck() }
    }

    private struct ReadyKey: Hashable {
        let lesson: UUID?
        let with: Set<UUID>
    }

    /// Is she (and whoever is with her) ready for the lesson unfolded?
    private func loadReadyCheck() {
        guard let choice = chosen, let lesson = lesson(for: choice) else {
            readyCheck = nil
            return
        }
        let roster = dependencies.roster.enrolled
        readyCheck = LessonReadyCheck.load(
            lesson: lesson, childIDs: studentIDs,
            names: { id in roster.first { $0.id == id }?.shortName ?? "A child" },
            lessons: library, context: viewContext
        )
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
                Button("Start", action: start)
                    .disabled(chosen == nil)
                    .help("Puts the lesson on today and starts it")
                Button(action: finish) {
                    Text("Finish").bold()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(chosen == nil || recordDay > AppCalendar.startOfDay(Date()))
                .help("Asks how the lesson went, and records it as given today, or on the day picked")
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

    /// Her open plan for the lesson (not given yet), if any.
    private func openPlan(for lessonID: UUID) -> CDLessonAssignment? {
        guard let child = student.id?.uuidString else { return nil }
        let request = CDFetchRequest(CDLessonAssignment.self)
        request.predicate = NSPredicate(
            format: "lessonID == %@ AND stateRaw != %@",
            lessonID.uuidString, LessonAssignmentState.presented.rawValue
        )
        return viewContext.safeFetch(request)
            .filter { !$0.isDeleted && $0.studentIDs.contains(child) }
            .min { ($0.scheduledFor ?? .distantFuture) < ($1.scheduledFor ?? .distantFuture) }
    }

    /// Her open plan with the children picked added and the notes put in,
    /// else a new one.
    private func planToUse(
        for lesson: CDLesson, scheduledFor day: Date?, keepsNotes: Bool = true
    ) -> CDLessonAssignment {
        let students = studentIDs.compactMap { id in dependencies.roster.enrolled.first { $0.id == id } }
        if let lessonID = lesson.id, let existing = openPlan(for: lessonID) {
            let have = Set(existing.studentIDs)
            existing.studentIDs += studentIDs.map(\.uuidString).filter { !have.contains($0) }
            if let day { existing.schedule(onDay: day) }
            let note = keepsNotes ? notes.trimmed() : ""
            if !note.isEmpty {
                existing.notes = existing.notes.isEmpty ? note : existing.notes + "\n" + note
            }
            return existing
        }
        let plan = day.map {
            PresentationFactory.makeScheduled(
                lesson: lesson, students: students, scheduledFor: $0, context: viewContext
            )
        } ?? PresentationFactory.makeDraft(lesson: lesson, students: students, context: viewContext)
        if keepsNotes { plan.notes = notes.trimmed() }
        return plan
    }

    private func plan() {
        guard let choice = chosen, let lesson = lesson(for: choice) else { return }
        let plan = planToUse(for: lesson, scheduledFor: hasDay ? AppCalendar.startOfDay(day) : nil)
        guard saveCoordinator.save(viewContext, reason: "Plan a lesson from the child's page") else { return }
        PresentationDetailUtilities.notifyInboxRefresh()
        // Her plan may already have a day: say where it really is.
        ToastService.shared.showSuccess(
            plan.scheduledFor == nil ? "\(lesson.name) is in the Inbox." : "\(lesson.name) planned."
        )
        onClose()
    }

    /// Start: her plan goes on today and the lesson flow starts it.
    private func start() {
        guard let choice = chosen, let lesson = lesson(for: choice) else { return }
        let plan = planToUse(for: lesson, scheduledFor: AppCalendar.startOfDay(Date()))
        guard saveCoordinator.save(viewContext, reason: "Start a lesson from the child's page") else { return }
        PresentationDetailUtilities.notifyInboxRefresh()
        flow = .start(plan.objectID)
    }

    /// Finish: her plan on the day picked, then How did it go?. A plan made
    /// only for this is taken back if the sheet is cancelled.
    private func finish() {
        guard let choice = chosen, let lesson = lesson(for: choice) else { return }
        let wasNew = lesson.id.flatMap(openPlan(for:)) == nil
        let plan = planToUse(for: lesson, scheduledFor: recordDay)
        guard saveCoordinator.save(viewContext, reason: "Finish a lesson from the child's page") else { return }
        madeForFinish = wasNew ? plan.objectID : nil
        flow = .finish(plan.objectID, on: recordDay)
    }

    /// How did it go? was cancelled: a plan made only for it goes again.
    private func finishCancelled() {
        guard let objectID = madeForFinish, let plan = viewContext.existing(CDLessonAssignment.self, objectID),
              !plan.isPresented else { return }
        madeForFinish = nil
        viewContext.delete(plan)
        saveCoordinator.save(viewContext, reason: "Take back an unfinished lesson")
    }

    /// The flow's lesson: names from the roster.
    private func makeGiven(_ plan: CDLessonAssignment) -> UpNextGiven {
        let roster = dependencies.roster.enrolled
        return upNext.given(
            for: plan,
            name: { id in roster.first { $0.id == id }?.shortName ?? "A child" },
            context: viewContext
        )
    }
}
