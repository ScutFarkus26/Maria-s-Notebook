//
//  GivenSheet.swift
//  Cosmic Daybook
//
//  The one Given sheet (plan "Lessons essentials", step 2, board 2): opened
//  from a Today row, the end-of-day sweep and ⌘↩. Each child: Had it (the
//  default), Not ready or Absent (pre-filled from that day's attendance); a
//  Practising chip, off by default and the only way a work item is made; a
//  Mastered chip; any earlier open practice on the strand with Still going /
//  Done / Mastered. An Everyone row sets them all. The Day chip is the day
//  it is recorded on, or the plan's own day when that differs. An optional
//  note. Done records it through `LessonRecorder`.
//
//  A big group (more than `bigGroup` children, board 7) shows one line,
//  "Everyone had it · 17 here, 1 absent", lists only the exceptions, and
//  "Show all" opens every row.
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
                        ForEach(given.children) { child in childRow(child) }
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
                    Text(failure).foregroundStyle(.red).font(.caption)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Given")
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
                    Text(line).font(.caption).foregroundStyle(.secondary)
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
            HStack(spacing: 8) {
                Text("Everyone").font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                ForEach([LessonOutcome.hadIt, .notReady]) { outcome in
                    Button(outcome.title) { answers.setEveryone(outcome, given.children) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .frame(minHeight: 44)
                }
                Toggle("Practising", isOn: Binding(
                    get: { answers.everyonePractising(given.children) },
                    set: { answers.setEveryonePractising($0, given.children) }
                ))
                .toggleStyle(.button)
                .controlSize(.small)
                .frame(minHeight: 44)
            }
        }
    }

    private var bigGroupSection: some View {
        let exceptions = given.children.filter { answers.outcome(of: $0) != .hadIt || answers.isMarked($0) }
        return Section {
            Text(answers.bigGroupLine(given.children))
                .font(.subheadline.weight(.semibold))
            ForEach(exceptions) { child in childRow(child) }
            Button("Show all \(given.children.count) children") { showAll = true }
                .frame(minHeight: 44)
        } header: {
            Text("Only mark the exceptions")
        }
    }

    // MARK: - A child

    private func childRow(_ child: UpNextRecordChild) -> some View {
        let outcome = answers.outcome(of: child)
        return VStack(alignment: .leading, spacing: 8) {
            Text(child.name).font(.subheadline.weight(.semibold))
            Picker(child.name, selection: Binding(
                get: { answers.outcome(of: child) },
                set: { answers.outcomes[child.id] = $0 }
            )) {
                ForEach([LessonOutcome.hadIt, .notReady, .absent]) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(minHeight: 44)
            if outcome.isRecorded {
                HStack(spacing: 8) {
                    chip("Practising", isOn: answers.practising.contains(child.id)) {
                        answers.practising.formSymmetricDifference([child.id])
                    }
                    chip("Mastered", isOn: answers.mastered.contains(child.id)) {
                        answers.mastered.formSymmetricDifference([child.id])
                    }
                }
            } else {
                Text(outcome == .absent
                     ? "Absent: stays planned, first in line for it."
                     : "Not ready: stays planned, undated.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(child.earlierPractice) { practice in
                earlierPracticeRow(practice)
            }
        }
        .padding(.vertical, 4)
    }

    private func earlierPracticeRow(_ practice: UpNextEarlierPractice) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Earlier practice: \(practice.title)")
                .font(.caption)
                .foregroundStyle(.orange)
            Picker(practice.title, selection: Binding(
                get: { answers.earlierPractice[practice.id] },
                set: { answers.earlierPractice[practice.id] = $0 }
            )) {
                Text("Not now").tag(PracticeAnswer?.none)
                ForEach(PracticeAnswer.allCases) { Text($0.title).tag(PracticeAnswer?.some($0)) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(minHeight: 44)
        }
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: isOn ? "checkmark.circle.fill" : "circle")
                .font(.caption.weight(isOn ? .semibold : .regular))
                .frame(minHeight: 44)
                .padding(.horizontal, 6)
        }
        .buttonStyle(.bordered)
        .tint(isOn ? .accentColor : .secondary)
        .accessibilityAddTraits(isOn ? .isSelected : [])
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
