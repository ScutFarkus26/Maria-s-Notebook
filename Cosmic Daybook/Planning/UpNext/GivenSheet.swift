//
//  GivenSheet.swift
//  Cosmic Daybook
//
//  "How did it go?": the one sheet every way of recording a lesson opens
//  (plan "Giving a lesson", step 4). A group note at the top. Each child:
//  Took part (the default), Not ready (with why not) or Away (pre-filled
//  from that day's attendance); when she took part, Got it or Shaky, then
//  Practice, Follow-up and Mastered, each piece of work with its own "What
//  to do" line and Needed first, a follow-up She chose (the default) or You
//  set it, and a note about her. Earlier open practice on the strand, unless
//  Start already asked. "+ Someone joined" adds an enrolled child, "Follow-up
//  together" makes the follow-ups one piece of work, and the Everyone row
//  sets them all, with one follow-up line that fills every child's. The Day chip is the day it is recorded on, or the plan's
//  own day when that differs. Done records it through `LessonRecorder`. The
//  rows are in `GivenSheetRows.swift`.
//
//  A big group (more than `bigGroup` children) shows one line, "Everyone
//  took part · 17 here, 1 away", lists only the exceptions, and "Show all"
//  opens every row.
//

import CoreData
import SwiftUI

struct GivenSheet: View {
    let model: UpNextTodayModel
    let given: UpNextGiven
    /// Called with the line to show after Done, or nil after Cancel.
    let onClose: (String?) -> Void

    /// More children than this is a big group: only the exceptions are listed.
    static let bigGroup = 8

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dependencies) private var dependencies
    @State private var answers = GivenAnswers()
    /// The answers the sheet opened with, to tell when any were given.
    @State private var startingAnswers = GivenAnswers()
    @State private var showAll = false
    @State private var onOtherDay = false
    @State private var failure: String?
    /// The children on the sheet: the plan's, then anyone who joined.
    @State private var children: [UpNextRecordChild] = []
    @State private var roster: [UpNextRecordChild] = []
    /// What comes next, once Done has recorded it, and the line to show after.
    @State private var whatsNext: [WhatsNextChild]?
    @State private var recordedLine: String?

    private var isBig: Bool { children.count > Self.bigGroup }

    var body: some View {
        NavigationStack {
            if let whatsNext {
                LessonWhatsNextView(lines: whatsNext) { onClose(recordedLine) }
            } else {
                answersForm
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
        // Recorded by then, or answers given: a swipe must not read as Cancel
        // or lose them. Cancel is still there.
        .interactiveDismissDisabled(whatsNext != nil || answers != startingAnswers)
        .onAppear {
            children = given.children
            var start = GivenAnswers(given.children)
            if let plan = viewContext.existing(CDLessonAssignment.self, given.planObjectID) {
                start.understanding = GivenAnswers.shakyAlready(
                    on: plan, children: given.children, ledger: model.ledger, in: viewContext
                )
            }
            answers = start
            startingAnswers = start
            roster = Self.roster(in: viewContext)
        }
        .onChange(of: onOtherDay) { _, other in answers.switchDay(toOther: other, children) }
    }

    private var answersForm: some View {
        Form {
            header
            Section {
                TextField("How it went for the group", text: $answers.note, axis: .vertical)
                    .lineLimit(2...5)
            } header: {
                Text("Group note (optional)")
            }
            if isBig && !showAll {
                bigGroupSection
            } else {
                everyoneSection
                Section {
                    ForEach(children) { child in GivenChildRow(child: child, answers: $answers) }
                    joinedMenu
                } footer: {
                    Text(footerLine)
                }
            }
            if answers.canFollowUpTogether(children) {
                Section {
                    Toggle("Follow-up together", isOn: togetherBinding)
                        .frame(minHeight: 44)
                } footer: {
                    Text("Everyone with a follow-up shares one piece of work.")
                }
            }
            if let failure {
                Text(failure).foregroundStyle(.red).font(.scaled(.caption, mac: 12))
            }
        }
        .formStyle(.grouped)
        .navigationTitle("How did it go?")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { onClose(nil) } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: record)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!answers.anyoneHadIt(children))
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(given.lessonName).font(.headline)
                if let line = given.strandLine {
                    Text(line).font(.scaled(.caption, mac: 12)).foregroundStyle(.secondary)
                }
            }
            if let otherDay = given.otherDay {
                Picker("Day", selection: $onOtherDay) {
                    Text(Self.dayTitle(given.day)).tag(false)
                    Text(Self.dayTitle(otherDay)).tag(true)
                }
                .pickerStyle(.segmented)
            } else {
                LabeledContent("Day", value: Self.dayTitle(given.day))
            }
        }
    }

    /// "Today", "Yesterday", else "Tuesday, December 2".
    private static func dayTitle(_ day: Date) -> String {
        let calendar = AppCalendar.shared
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month().day())
    }

    // MARK: - Everyone

    private var everyoneSection: some View {
        Section {
            GivenEveryoneRow(children: children, answers: $answers)
        }
    }

    private var bigGroupSection: some View {
        let exceptions = children.filter { answers.outcome(of: $0) != .hadIt || answers.isMarked($0) }
        return Section {
            Text(answers.bigGroupLine(children))
                .font(.scaled(.subheadline, mac: 14, weight: .semibold))
            if answers.anyoneFollowUp(children) {
                GivenEveryoneFollowUpLine(children: children, answers: $answers)
            }
            ForEach(exceptions) { child in GivenChildRow(child: child, answers: $answers) }
            Button("Show all \(children.count) children") { showAll = true }
                .frame(minHeight: 44)
        } header: {
            Text("Only mark the exceptions")
        }
    }

    private var footerLine: String {
        var line = "Notes are saved as quick notes, so the end-of-day check asks you for the rest."
        if let next = given.nextInStrand {
            line = "Next in the strand, \(next), joins each child's line. " + line
        }
        return line
    }

    /// Each child's next lesson, once it is recorded; nil when the lesson is gone.
    private func loadWhatsNext() -> [WhatsNextChild]? {
        guard let id = UUID(uuidString: given.lessonID),
              let lesson = viewContext.object(CDLesson.self, id: id) else { return nil }
        let here = children.filter { answers.outcome(of: $0) != .absent }
        let notReady = Dictionary(
            here.filter { answers.outcome(of: $0) == .notReady }
                .compactMap { child in UUID(uuidString: child.id).map { ($0, answers.notReadyWhy[child.id]) } },
            uniquingKeysWith: { first, _ in first }
        )
        return LessonWhatsNext.load(
            lesson: lesson, children: here.compactMap { child in UUID(uuidString: child.id).map { ($0, child.name) } },
            notReady: notReady, context: viewContext
        )
    }

    // MARK: - Someone joined, together

    /// "+ Someone joined": any enrolled child not on the lesson yet.
    @ViewBuilder private var joinedMenu: some View {
        let here = Set(children.map { $0.id.uppercased() })
        let others = roster.filter { !here.contains($0.id.uppercased()) }
        if !others.isEmpty {
            Menu {
                ForEach(others) { child in
                    Button(child.name) { join(child) }
                }
            } label: {
                Label("Someone joined", systemImage: "plus")
                    .frame(minHeight: 44)
            }
        }
    }

    private func join(_ child: UpNextRecordChild) {
        children.append(child)
        answers.outcomes[child.id] = .hadIt
        answers.joined.insert(child.id)
    }

    private var togetherBinding: Binding<Bool> {
        Binding(
            get: { children.filter(answers.hasFollowUp).allSatisfy { answers.together.contains($0.id) } },
            set: { on in
                answers.together = on ? Set(children.filter(answers.hasFollowUp).map(\.id)) : []
            }
        )
    }

    /// Every enrolled child, by short name, for "Someone joined".
    private static func roster(in context: NSManagedObjectContext) -> [UpNextRecordChild] {
        DataQueryService(context: context).fetchAllStudents()
            .filter { $0.enrollmentStatus == .enrolled }
            .compactMap { student in
                student.id.map {
                    UpNextRecordChild(
                        id: $0.uuidString, name: student.shortName, checkFirst: nil, isAbsent: false
                    )
                }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Done

    private func record() {
        do {
            var given = given
            given.children = children
            let line = try model.record(
                given, answers.recording(children, on: onOtherDay ? given.otherDay : given.day),
                context: viewContext, saveCoordinator: dependencies.saveCoordinator
            )
            recordedLine = line
            whatsNext = loadWhatsNext()
            if whatsNext?.isEmpty ?? true { onClose(line) }
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't record the lesson. Try again."
        }
    }
}
