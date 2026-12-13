//
//  GivenSheet.swift
//  Cosmic Daybook
//
//  The one Given sheet (plan "Lessons essentials", step 2, board 2): opened
//  from a Today row, the end-of-day sweep and ⌘↩. Each child: Had it (the
//  default), Not ready or Absent (pre-filled from that day's attendance) on
//  one line, and when she had it, Practice or Follow-up (at most one of the
//  two, both off by default and the only ways a work item is made) and
//  Mastered on a second, as the old Up next record sheet read; any earlier
//  open practice on the strand with Keep practicing / Done / Mastered. An
//  Everyone row sets them all. When anyone has Follow-up, a "Follow-up
//  work" section asks what to do (one line for all of them). The Day chip
//  is the day it is recorded on, or the plan's own day when that differs.
//  An optional note. Done records it through `LessonRecorder`. The rows are
//  in `GivenSheetRows.swift`.
//
//  A big group (more than `bigGroup` children, board 7) shows one line,
//  "Everyone had it · 17 here, 1 absent", lists only the exceptions (a
//  child not Had it, or with Practice, Follow-up, Mastered or an earlier
//  practice answer), and "Show all" opens every row.
//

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
    @State private var showAll = false
    @State private var onOtherDay = false
    @State private var failure: String?

    private var isBig: Bool { given.children.count > Self.bigGroup }

    var body: some View {
        NavigationStack {
            Form {
                header
                if isBig && !showAll {
                    bigGroupSection
                } else {
                    everyoneSection
                    Section {
                        ForEach(given.children) { child in GivenChildRow(child: child, answers: $answers) }
                    }
                }
                if answers.anyoneFollowUp(given.children) {
                    Section {
                        GivenFollowUpField(title: $answers.followUpTitle)
                    } header: {
                        Text("Follow-up work")
                    } footer: {
                        Text("One follow-up work item for each child with Follow-up, with no due date. "
                             + "Left blank, it's called \u{201C}Follow up: \(given.lessonName)\u{201D}.")
                    }
                }
                Section {
                    TextField("How it went", text: $answers.note, axis: .vertical)
                        .lineLimit(2...5)
                } header: {
                    Text("Note (optional)")
                } footer: {
                    Text(footerLine)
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
                        .disabled(!answers.anyoneHadIt(given.children))
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
        .onAppear { answers = GivenAnswers(given.children) }
        .onChange(of: onOtherDay) { _, other in answers.switchDay(toOther: other, given.children) }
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
            GivenEveryoneRow(children: given.children, answers: $answers)
        }
    }

    private var bigGroupSection: some View {
        let exceptions = given.children.filter { answers.outcome(of: $0) != .hadIt || answers.isMarked($0) }
        return Section {
            Text(answers.bigGroupLine(given.children))
                .font(.scaled(.subheadline, mac: 14, weight: .semibold))
            ForEach(exceptions) { child in GivenChildRow(child: child, answers: $answers) }
            Button("Show all \(given.children.count) children") { showAll = true }
                .frame(minHeight: 44)
        } header: {
            Text("Only mark the exceptions")
        }
    }

    private var footerLine: String {
        var line = "Saved as a quick note, so the end-of-day check asks you for the rest."
        if let next = given.nextInStrand {
            line = "Next in the strand, \(next), joins each child's line. " + line
        }
        return line
    }

    // MARK: - Done

    private func record() {
        do {
            let line = try model.record(
                given, answers.recording(given.children, on: onOtherDay ? given.otherDay : given.day),
                context: viewContext, saveCoordinator: dependencies.saveCoordinator
            )
            onClose(line)
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? "Couldn't record the lesson. Try again."
        }
    }
}
